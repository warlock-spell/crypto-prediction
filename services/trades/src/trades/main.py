from confluent_kafka.admin import AdminClient, NewTopic
from loguru import logger
from quixstreams import Application
from quixstreams.models import TopicConfig

from trades.kraken_rest_api import KrakenRestAPI
from trades.kraken_websocket_api import KrakenWebsocketAPI
from trades.trade import Trade
from trades.trades_api import TradesAPI

# Replication must be 1: the local dev cluster has a single Kafka broker.
NUM_PARTITIONS = 2
REPLICATION_FACTOR = 1


def create_topic_if_missing(kafka_broker_address: str, topic_name: str) -> None:
    """Create the topic explicitly so it gets NUM_PARTITIONS.

    Quixstreams only auto-creates topics for a consumer pipeline (`app.run()`). This
    service only produces, so without this the broker would auto-create the topic on
    the first message, with its default of a single partition.
    """
    admin = AdminClient({"bootstrap.servers": kafka_broker_address})
    futures = admin.create_topics(
        [
            NewTopic(
                topic_name,
                num_partitions=NUM_PARTITIONS,
                replication_factor=REPLICATION_FACTOR,
            )
        ]
    )
    for _topic, future in futures.items():
        try:
            future.result()  # Block until created, so producing cannot race it.
        except Exception as e:
            logger.debug(f"Topic creation check for {topic_name}: {e}")


def run(
    kafka_broker_address: str, kafka_topic_name: str, trades_api: TradesAPI
) -> None:
    app = Application(broker_address=kafka_broker_address)

    topic = app.topic(
        name=kafka_topic_name,
        value_serializer="json",
        config=TopicConfig(
            replication_factor=REPLICATION_FACTOR, num_partitions=NUM_PARTITIONS
        ),
    )
    create_topic_if_missing(kafka_broker_address, topic.name)

    # Leaving the `with` block flushes the producer, so a finished backfill does not
    # exit with its last batch still sitting in the client buffer.
    with app.get_producer() as producer:
        while not trades_api.is_done():
            trades: list[Trade] = trades_api.get_trades()

            for trade in trades:
                # Keyed by pair, so each pair's trades stay ordered within one partition.
                message = topic.serialize(key=trade.product_id, value=trade.to_dict())
                producer.produce(topic=topic.name, value=message.value, key=message.key)

            if trades:
                logger.info(f"Pushed {len(trades)} trades to kafka topic: {topic.name}")

    logger.info(f"Trade source is done. Exiting after flushing to {topic.name}.")


if __name__ == "__main__":
    from trades.config import config

    if config.live_or_historical == "historical":
        logger.info(
            f"Historical mode: backfilling {config.product_ids} via the Kraken REST API"
        )
        trades_api: TradesAPI = KrakenRestAPI(
            product_ids=config.product_ids, last_n_days=config.last_n_days
        )
    else:
        logger.info(
            f"Live mode: streaming {config.product_ids} via the Kraken websocket API"
        )
        trades_api = KrakenWebsocketAPI(product_ids=config.product_ids)

    run(
        kafka_broker_address=config.kafka_broker_address,
        kafka_topic_name=config.kafka_topic_name,
        trades_api=trades_api,
    )
