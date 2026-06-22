from loguru import logger
from quixstreams import State
from talib import stream


def compute_technical_indicators(candle: dict, state: State):
    """
    Computes technical indicators from the candles in the state dictionary

    Args:
        candle: Last updated candle from the upstream task

    Returns:
        dict: Dictionary wiht the computed technical indicators
    """
    import numpy as np

    candles = state.get("candles", default=[])

    logger.debug(f"Number of candles in the state for {len(candles)}")

    # prefix unused vars with _ to avoid linting error
    _open = np.array([c["open"] for c in candles])
    _high = np.array([c["high"] for c in candles])
    _low = np.array([c["low"] for c in candles])
    close = np.array([c["close"] for c in candles])
    volume = np.array([c["volume"] for c in candles])

    indicators = {}

    # Simple Moving Average (SMA) for different periods
    indicators["sma_7"] = stream.SMA(close, timeperiod=7)
    indicators["sma_14"] = stream.SMA(close, timeperiod=14)
    indicators["sma_21"] = stream.SMA(close, timeperiod=21)
    indicators["sma_60"] = stream.SMA(close, timeperiod=60)

    # Exponential Moving Average (EMA) for different periods
    indicators["ema_7"] = stream.EMA(close, timeperiod=7)
    indicators["ema_14"] = stream.EMA(close, timeperiod=14)
    indicators["ema_21"] = stream.EMA(close, timeperiod=21)
    indicators["ema_60"] = stream.EMA(close, timeperiod=60)

    # Relative Strength index (RSI) for different periods
    indicators["rsi_7"] = stream.RSI(close, timeperiod=7)
    indicators["rsi_14"] = stream.RSI(close, timeperiod=14)
    indicators["rsi_21"] = stream.RSI(close, timeperiod=21)
    indicators["rsi_60"] = stream.RSI(close, timeperiod=60)

    # Moving Average Convergence Divergence (MACD) for different periods
    indicators["macd_7"], indicators["macdsignal_7"], indicators["macdhist_7"] = (
        stream.MACD(close, fastperiod=7, slowperiod=14, signalperiod=9)
    )

    # On-Balance Volume (OBV)
    indicators["obv"] = stream.OBV(close, volume)

    return {**candle, **indicators}
