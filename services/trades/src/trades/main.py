# Create an Application instance with Kafka configs
from loguru import logger
from quixstreams import Application
from quixstreams.models import TopicConfig

from trades.kraken_api import KrakenAPI, Trade


def run(kafka_broker_address: str, kafka_topic_name: str, kraken_api: KrakenAPI):
    app = Application(
        broker_address=kafka_broker_address,
    )

    # Define a topic with JSON serialization
    topic = app.topic(
        name="trades",
        value_serializer="json",
        # Note: replication_factor must be 1 because our local dev cluster only has 1 Kafka broker.
        # If set to 2, explicit topic creation fails and Kafka auto-creates it with default settings (1 partition).
        config=TopicConfig(replication_factor=1, num_partitions=2),
    )

    # We must explicitly create the topic in Kafka before producing.
    # Why? Quixstreams only auto-creates topics when you start a consumer pipeline using `app.run()`.
    # Since this service ONLY produces data (using `app.get_producer()`), the topic won't be auto-created
    # by Quixstreams. If we don't create it here, the Kafka Broker will auto-create it when the first
    # message arrives, but it will use the broker's default setting of exactly 1 partition.
    from confluent_kafka.admin import AdminClient, NewTopic

    admin = AdminClient({"bootstrap.servers": kafka_broker_address})
    try:
        futures = admin.create_topics(
            [NewTopic(topic.name, num_partitions=2, replication_factor=1)]
        )
        for _topic_name, future in futures.items():
            future.result()  # This blocks until the topic is created, preventing race conditions
    except Exception as e:
        logger.debug(f"Topic creation check: {e}")

    # Create a Producer instance
    with app.get_producer() as producer:
        while True:
            # 1. Fetch the event from the external API
            events: list[Trade] = kraken_api.get_trades()

            for event in events:
                # 2. Serialize an event using the defined Topic into message binary
                # breakpoint()
                message = topic.serialize(key=event.product_id, value=event.to_dict())

                # 3. Produce a message into the Kafka topic
                producer.produce(topic=topic.name, value=message.value, key=message.key)

                # logger.info(f'Produced message to topic {topic.name}')
                logger.info(
                    f"Trade {event.to_dict()} pushed to kafka topic: {topic.name}"
                )


if __name__ == "__main__":
    from trades.config import config

    trades_api = KrakenAPI(config.product_ids)

    run(
        kafka_broker_address=config.kafka_broker_address,  # svc_name.namespace.svc.cluster.local:9092
        kafka_topic_name=config.kafka_topic_name,
        kraken_api=trades_api,
    )
