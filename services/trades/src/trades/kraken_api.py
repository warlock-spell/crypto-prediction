from pydantic import BaseModel
from websocket import create_connection
import json
from loguru import logger


class Trade(BaseModel):
    product_id: str
    price: float
    quantity: float
    timestamp: str

    def to_dict(self) -> dict:
        # NOTE: `BaseModel.model_dump` is a method; it must be called.
        # `mode="json"` ensures any non-JSON-native types (e.g. datetime)
        # are converted to JSON-serializable representations.
        return self.model_dump(mode="json")


class KrakenAPI:

    URL = "wss://ws.kraken.com/v2"

    def __init__(self, product_ids: list[str]):
        self.product_ids = product_ids

        self._ws_client = create_connection(self.URL)

        self._subscribe(product_ids)

    def get_trades(self) -> list[Trade]:
        """
        Fetches the trades from the kraken websockets apis

        Returns:
            List[Trade]: A list of Trade objects
        """
        data: str = self._ws_client.recv()

        if "heartbeat" in data:
            logger.info("Heartbeat received")
            return []

        # transform raw string into JSON object
        try:
            data = json.loads(data)
        except json.JSONDecodeError as e:
            logger.error(f"Error decoding JSON: {e}")
            return []

        try:
            trades_data = data["data"]
        except KeyError as e:
            logger.error(f"No `data` field with trades in the message {e}")
            return []

        trades = [
            Trade(
                product_id=trade["symbol"],
                price=trade["price"],
                quantity=trade["qty"],
                timestamp=trade["timestamp"],
            )
            for trade in trades_data
        ]
        return trades

    def _subscribe(self, product_ids: list[str]):
        """
        Subscribes to the websocket for the given `product_ids`
        and waits for the initial snapshot.
        """
        self._ws_client.send(
            json.dumps(
                {
                    "method": "subscribe",
                    "params": {
                        "channel": "trade",
                        "symbol": product_ids,
                        "snapshot": False,
                    },
                }
            )
        )

        for _ in self.product_ids:
            # to discard first two messages post subscription, confirmation msgs
            _ = self._ws_client.recv()
            _ = self._ws_client.recv()
