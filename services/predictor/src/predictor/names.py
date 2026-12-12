def get_experiment_name(
    crypto_pair: str, candle_seconds: int, prediction_horizon_seconds: int
) -> str:
    return f"{crypto_pair}_{candle_seconds}_{prediction_horizon_seconds}"
