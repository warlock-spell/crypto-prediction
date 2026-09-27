import datetime

from pydantic import BaseModel


class Trade(BaseModel):
    product_id: str
    price: float
    quantity: float
    timestamp: str
    timestamp_ms: int

    def to_dict(self) -> dict:
        # NOTE: `BaseModel.model_dump` is a method; it must be called.
        # `mode="json"` ensures any non-JSON-native types (e.g. datetime)
        # are converted to JSON-serializable representations.
        return self.model_dump(mode="json")

    @staticmethod
    def unix_seconds_to_iso_format(timestamp_sec: float) -> str:
        dt = datetime.datetime.fromtimestamp(timestamp_sec, tz=datetime.UTC)
        return dt.isoformat().replace("+00:00", "Z")

    @staticmethod
    def iso_format_to_unix_ms(timestamp: str) -> int:
        # Kraken's websocket sends RFC 3339 with a trailing `Z`, which fromisoformat
        # accepts from Python 3.11.
        dt = datetime.datetime.fromisoformat(timestamp)
        return int(dt.timestamp() * 1000)

    @classmethod
    def from_kraken_websocket_api_response(
        cls, product_id: str, price: float, quantity: float, timestamp: str
    ) -> "Trade":
        """
        Create a Trade object from a Kraken websocket trade message
        """
        return cls(
            product_id=product_id,
            price=price,
            quantity=quantity,
            timestamp=timestamp,
            timestamp_ms=cls.iso_format_to_unix_ms(timestamp),
        )

    @classmethod
    def from_kraken_rest_api_response(
        cls, product_id: str, price: float, quantity: float, timestamp_sec: float
    ) -> "Trade":
        """
        Create a Trade object from Kraken REST API response
        """
        return cls(
            product_id=product_id,
            price=price,
            quantity=quantity,
            timestamp=cls.unix_seconds_to_iso_format(timestamp_sec),
            timestamp_ms=int(timestamp_sec * 1000),
        )
