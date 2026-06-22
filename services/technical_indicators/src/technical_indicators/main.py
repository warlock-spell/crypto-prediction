from loguru import logger
from quixstreams import Application

from technical_indicators.candle import update_candles_in_state
from technical_indicators.indicators import compute_technical_indicators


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
    Transformes a stream of input candles into a stream of output technical indicators.

    In 3 steps:
    - Ingests candles from the kafka_input_topic
    - Computes the technical indicators
    - Produces technical indicators to the kafka_output_topic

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
    app = Application(
        broker_address=kafka_broker_address, consumer_group=kafka_consumer_group
    )

    # input topic
    candles_topic = app.topic(kafka_input_topic, value_deserializer="json")
    # output topic
    technical_indicators_topic = app.topic(kafka_output_topic, value_serializer="json")

    # Step 1: Ingest candles from the input kafka topic for the given candle_seconds
    # create a streaming dataframe connected to the input Kafka topic
    sdf = app.dataframe(topic=candles_topic)

    # Step 2: Filter the candles for the given candle_seconds
    sdf = sdf[sdf["candle_seconds"] == candle_seconds]

    # Step 3: Add candles to the state dictionary
    sdf = sdf.apply(update_candles_in_state, stateful=True)
    # logging on the console
    # sdf = sdf.update(lambda value: logger.debug(f'Updated candle: {value}'))

    # Step 4: Compute the technical indicators from the candles in the state dictionary
    sdf = sdf.apply(compute_technical_indicators, stateful=True)

    # log the results
    sdf = sdf.update(lambda value: logger.debug(f"Final Message: {value}"))

    # Step 5: Produce the technical indicators to the output kafka topic
    sdf = sdf.to_topic(technical_indicators_topic)

    # Start the streaming app
    app.run()


if __name__ == "__main__":
    from technical_indicators.config import config

    run(
        kafka_broker_address=config.kafka_broker_address,
        kafka_input_topic=config.kafka_input_topic,
        kafka_output_topic=config.kafka_output_topic,
        kafka_consumer_group=config.kafka_consumer_group,
        candle_seconds=config.candle_seconds,
        emit_intermediate_candles=True,
    )
