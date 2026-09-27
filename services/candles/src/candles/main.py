from typing import Any

from loguru import logger
from quixstreams import Application
from quixstreams.models import TimestampType


def custom_ts_extractor(
    value: Any,
    headers: list[tuple[str, bytes]] | None,
    timestamp: float,
    timestamp_type: TimestampType,
) -> int:
    """
    Specifying a custom timestamp extractor to use the timestamp from the message payload
    instead of kafka timestamp. In absence of this, msg arrival time is used as default
    timestamp, but in case of backfilling it breaks the logic.
    """
    return value["timestamp_ms"]  # must be milli seconds as per documentation


def init_candle(trade: dict) -> dict:
    """
    Initialize a candle with the first trade

    Args:
        trade (dict): A trade message

    Returns:
        dict: The initial candle state
    """
    return {
        "open": trade["price"],
        "high": trade["price"],
        "low": trade["price"],
        "close": trade["price"],
        "volume": trade["quantity"],
        "timestamp_ms": trade["timestamp"],
        "pair": trade["product_id"],
    }


def update_candle(candle: dict, trade: dict) -> dict:
    """
    Takes the current candle (aka state) and the new trade, and updates the candle state

    Args:
        candle (dict): The current candle state
        trade (dict): The new trade

    Returns:
        dict: The updated candle state
    """
    # open price does not change, so there is no need to update it
    candle["high"] = max(candle["high"], trade["price"])
    candle["low"] = min(candle["low"], trade["price"])
    candle["close"] = trade["price"]
    candle["volume"] += trade["quantity"]

    return candle


def run(
    # kafka parameters
    kafka_broker_address: str,
    kafka_input_topic: str,
    kafka_output_topic: str,
    kafka_consumer_group: str,
    # candle parameters
    candle_seconds: int,
    emit_intermediate_candles: bool,
):
    """
    Transformes a stream of input trades into a stream of output candles.

    In 3 steps:
    - Ingests trades from the kafka_input_topic
    - Aggregates trades into candles
    - Produces candles to the kafka_output_topic

    Args:
        kafka_broker_address (str): Kafka broker address
        kafka_input_topic (str): Kafka input topic name
        kafka_output_topic (str): Kafka output topic name
        kafka_consumer_group (str): Kafka consumer group name
        candle_sec (int): Candle duration in seconds

    Returns:
        None
    """
    # increase the partitions first in the input topic, and then have multiple instances/replicas of consumer service grouped under consumer group
    # to do this, visit trades topic settings in kafka ui, and increase the partition count
    # or use quixstreams TopicConfig to do it programetically
    app = Application(
        broker_address=kafka_broker_address, consumer_group=kafka_consumer_group
    )

    # input topic
    trades_topic = app.topic(
        kafka_input_topic,
        value_deserializer="json",
        timestamp_extractor=custom_ts_extractor,
    )
    # output topic
    candles_topic = app.topic(kafka_output_topic, value_serializer="json")

    # Step 1: Ingest trades from the input kafka topic
    # create a streaming dataframe connected to the input Kafka topic
    sdf = app.dataframe(topic=trades_topic)

    # Step 2: Aggregate trades into candles
    # print the input data
    # sdf = sdf.update(lambda message: logger.info(f"Input: {message}"))

    from datetime import timedelta

    sdf = (
        # Define a tumbling window of a specific duration
        sdf.tumbling_window(timedelta(seconds=candle_seconds))
        # create a reduce aggregation with reducer and initializer functions
        .reduce(reducer=update_candle, initializer=init_candle)
    )

    if emit_intermediate_candles:
        # emit all intermediate candles to make system more responsive and realtime
        sdf = sdf.current()
    else:
        # emit only final candle
        sdf = sdf.final()

    # entire data is nested in "value" key, flattening it out
    sdf["open"] = sdf["value"]["open"]
    sdf["high"] = sdf["value"]["high"]
    sdf["low"] = sdf["value"]["low"]
    sdf["close"] = sdf["value"]["close"]
    sdf["volume"] = sdf["value"]["volume"]
    sdf["timestamp_ms"] = sdf["value"]["timestamp_ms"]
    sdf["pair"] = sdf["value"]["pair"]

    # extract window start and end timestamps
    sdf["window_start_ms"] = sdf["start"]
    sdf["window_end_ms"] = sdf["end"]

    # keep only relevant columns
    sdf = sdf[
        [
            "pair",
            "timestamp_ms",
            "open",
            "high",
            "low",
            "close",
            "volume",
            "window_start_ms",
            "window_end_ms",
        ]
    ]

    sdf["candle_seconds"] = candle_seconds

    # log the results
    sdf = sdf.update(lambda value: logger.debug(f"Candle: {value}"))

    # Step 3: Produce the candles to the output kafka topic
    sdf = sdf.to_topic(candles_topic)

    # Start the streaming app
    app.run()


if __name__ == "__main__":
    from candles.config import config

    run(
        kafka_broker_address=config.kafka_broker_address,
        kafka_input_topic=config.kafka_input_topic,
        kafka_output_topic=config.kafka_output_topic,
        kafka_consumer_group=config.kafka_consumer_group,
        candle_seconds=config.candle_seconds,
        emit_intermediate_candles=True,
    )
