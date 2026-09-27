import time

import requests
from loguru import logger

from trades.trade import Trade

NS_PER_SECOND = 1_000_000_000


class KrakenRestAPISinglePair:
    """Pages through Kraken's public trade history for one pair, over a fixed window.

    Each call to `get_trades` fetches one page (up to 1000 trades) and advances the
    cursor to the `last` value Kraken returns, which is a nanosecond timestamp.
    """

    URL = "https://api.kraken.com/0/public/Trades"

    # Kraken rate-limits public endpoints per IP. Roughly one call per second is safe;
    # faster than that and it starts answering `EAPI:Rate limit exceeded`.
    MIN_SECONDS_BETWEEN_REQUESTS = 1.0
    RETRY_BACKOFF_SECONDS = 10.0
    REQUEST_TIMEOUT_SECONDS = 30.0

    # Errors worth waiting out. Anything else, such as `EQuery:Unknown asset pair` from a
    # typo in product_ids, will never succeed on retry, so it is raised instead.
    RETRYABLE_ERROR_PREFIXES = ("EAPI:Rate limit", "EService:", "EGeneral:Temporary")

    def __init__(self, product_id: str, from_ns: int, to_ns: int):
        self.product_id = product_id
        self.since_ns = from_ns
        self.to_ns = to_ns
        self._is_done = False
        self._last_request_at = 0.0
        # Kraken returns the trade sitting at the cursor again as the first row of the
        # next page, so every page boundary would otherwise emit one duplicate. Row
        # index 6 is Kraken's trade id, which increases monotonically per pair.
        self._last_trade_id = -1

    def get_trades(self) -> list[Trade]:
        """Fetch the next page of trades. Returns [] on a retryable failure."""
        result = self._fetch_page()
        if result is None:
            return []

        rows = result.get(self.product_id, [])
        next_since_ns = int(result["last"])

        # The window's end is fixed at construction, so trades after it are dropped. That
        # keeps every pair on the same time range and stops the backfill from chasing
        # trades that are happening while it runs.
        end_sec = self.to_ns / NS_PER_SECOND
        trades = [
            Trade.from_kraken_rest_api_response(
                product_id=self.product_id,
                price=float(row[0]),
                quantity=float(row[1]),
                timestamp_sec=float(row[2]),
            )
            for row in rows
            if float(row[2]) < end_sec and int(row[6]) > self._last_trade_id
        ]
        if rows:
            self._last_trade_id = max(
                self._last_trade_id, max(int(row[6]) for row in rows)
            )

        if trades:
            logger.info(
                f"{self.product_id}: {len(trades)} trades up to {trades[-1].timestamp}"
            )

        # Done once a page reaches the end of the window. The other two conditions guard
        # against looping forever: an empty page, or a cursor Kraken did not advance.
        if not rows or next_since_ns >= self.to_ns or next_since_ns <= self.since_ns:
            self._is_done = True

        self.since_ns = next_since_ns
        return trades

    def is_done(self) -> bool:
        return self._is_done

    def _fetch_page(self) -> dict | None:
        """One throttled request. Returns Kraken's `result`, or None to retry next call."""
        wait = self.MIN_SECONDS_BETWEEN_REQUESTS - (
            time.monotonic() - self._last_request_at
        )
        if wait > 0:
            time.sleep(wait)
        self._last_request_at = time.monotonic()

        try:
            response = requests.get(
                self.URL,
                params={"pair": self.product_id, "since": self.since_ns},
                headers={"Accept": "application/json"},
                timeout=self.REQUEST_TIMEOUT_SECONDS,
            )
            response.raise_for_status()
            data = response.json()
        except (requests.RequestException, ValueError) as e:
            logger.warning(
                f"{self.product_id}: request failed ({e}), retrying in {self.RETRY_BACKOFF_SECONDS}s"
            )
            time.sleep(self.RETRY_BACKOFF_SECONDS)
            return None

        errors = data.get("error") or []
        if errors:
            if all(err.startswith(self.RETRYABLE_ERROR_PREFIXES) for err in errors):
                logger.warning(
                    f"{self.product_id}: Kraken returned {errors}, retrying in {self.RETRY_BACKOFF_SECONDS}s"
                )
                time.sleep(self.RETRY_BACKOFF_SECONDS)
                return None
            raise ValueError(
                f"Kraken rejected the request for {self.product_id}: {errors}"
            )

        return data["result"]


class KrakenRestAPI:
    """Backfills every pair over the same `[now - last_n_days, now]` window.

    Pairs are fetched one after another rather than in parallel. Kraken's rate limit is
    per IP, so parallel fetching would not finish sooner. It would only add contention
    and make a failure harder to attribute to a pair.
    """

    def __init__(self, product_ids: list[str], last_n_days: int):
        to_ns = time.time_ns()
        from_ns = to_ns - last_n_days * 24 * 60 * 60 * NS_PER_SECOND

        self._pairs = [KrakenRestAPISinglePair(p, from_ns, to_ns) for p in product_ids]
        self._current = 0

        logger.info(
            f"Backfilling {len(self._pairs)} pairs over the last {last_n_days} days"
        )

    def get_trades(self) -> list[Trade]:
        if self.is_done():
            return []

        pair = self._pairs[self._current]
        trades = pair.get_trades()

        if pair.is_done():
            logger.info(
                f"Finished backfilling {pair.product_id} ({self._current + 1}/{len(self._pairs)})"
            )
            self._current += 1

        return trades

    def is_done(self) -> bool:
        return self._current >= len(self._pairs)
