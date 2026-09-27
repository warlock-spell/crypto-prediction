from typing import Protocol

from trades.trade import Trade


class TradesAPI(Protocol):
    """What `main.run` needs from a trade source, live or historical.

    Pull the next batch of trades, and report when there are no more. A live source
    is never done; a historical one is done once its window is exhausted.
    """

    def get_trades(self) -> list[Trade]: ...

    def is_done(self) -> bool: ...
