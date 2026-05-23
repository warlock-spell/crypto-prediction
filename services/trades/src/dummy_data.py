# Create an Application instance with Kafka configs
from quixstreams import Application


app = Application(
    # Use the external *bootstrap* listener exposed by the Kind port-mapping.
    # (31234 is a per-broker nodePort; the bootstrap nodePort is mapped to localhost:9092.)
    broker_address='127.0.0.1:9092',
    consumer_group='example'
)

# Define a topic "my_topic" with JSON serialization
topic = app.topic(name='my_topic', value_serializer='json')


# Create a Producer instance
with app.get_producer() as producer:

    while True:

        # 1. Fetch the event from the external API
        event = {"id": "1", "text": "Lorem ipsum dolor sit amet"}

        # 2. Serialize an event using the defined Topic into message binary
        message = topic.serialize(key=event["id"], value=event)

        # 3. Produce a message into the Kafka topic
        producer.produce(
            topic=topic.name, value=message.value, key=message.key
        )

        import time
        time.sleep(1)