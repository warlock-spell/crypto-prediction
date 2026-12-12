import mlflow
import pandas as pd
from loguru import logger
from risingwave import OutputFormat, RisingWave, RisingWaveConnOptions


def generate_eda_report(ts_data: pd.DataFrame, output_html_path: str):
    """
    Generates a html file with bunch of visualizations
    """
    from ydata_profiling import ProfileReport

    profile = ProfileReport(
        ts_data, tsmode=True, sortby="window_start_ms", title="Technical Indicators EDA"
    )
    profile.to_file(output_html_path)


def validate_data(ts_data: pd.DataFrame):
    """
    Runs a battery of checks on the data.

    If any of the checks fail, it raises an exception, so the training process will be aborted for that batch.

    This way we make sure no model trained on bad data is pushed to model registry.
    """
    import great_expectations as ge

    context = ge.get_context(mode="ephemeral")
    batch = context.data_sources.pandas_default.read_dataframe(ts_data)
    validation_result = batch.validate(
        ge.expectations.ExpectColumnValuesToBeBetween(
            column="close",
            min_value=0,
        )
    )

    if not validation_result.success:
        raise Exception('Column "close" has value less than 0')


def load_ts_data_from_risingwave(
    host: str,
    port: int,
    user: str,
    password: str,
    database: str,
    pair: str,
    days_in_past: int,
    candle_seconds: int,
) -> pd.DataFrame:
    """
    Fetches technical indicator data from RisingWave for the given pair and time range.
    """
    logger.info("Establishing connection to RisingWave")
    # Init to connect to RisingWave instance on localhost
    # You can also init with a connection string: RisingWave(RisingWaveConnOptions("postgresql://user:root@localhost:port/dev"))
    rw = RisingWave(
        RisingWaveConnOptions.from_connection_info(
            host=host, port=port, user=user, password=password, database=database
        )
    )
    query = f"""
    select * from public.technical_indicators
    where pair='{pair}'
    and candle_seconds='{candle_seconds}'
    and to_timestamp(window_start_ms / 1000) > now() - interval '{days_in_past} days'
    order by window_start_ms;
    """
    ts_data = rw.fetch(query, format=OutputFormat.DATAFRAME)
    logger.info(
        f"Fetched data comprising of {len(ts_data)} rows for {pair} in last {days_in_past} days from RisingWave"
    )
    return ts_data


def train(
    mlflow_tracking_uri: str,
    risingwave_host: str,
    risingwave_port: str,
    risingwave_user: str,
    risingwave_password: str,
    risingwave_database: str,
    crypto_pair: str,
    days_in_past_to_train: int,
    candle_seconds: int,
    prediction_horizon_seconds: int,
    train_test_split_ratio: float,
    features: list[str],
    n_rows_for_data_profiling: int | None = None,
    eda_report_html_path: str | None = "./eda_report.html",
):
    """
    Trains a predictor for the given pair and data, and if the model is good, it pushes
    it to the model registry.
    """
    logger.info("Start tracking process")

    logger.info("Setting up MLflow tracking URI")
    mlflow.set_tracking_uri(uri=mlflow_tracking_uri)

    logger.info("Setting up MLflow experiment")
    from predictor.names import get_experiment_name

    mlflow.set_experiment(
        get_experiment_name(crypto_pair, candle_seconds, prediction_horizon_seconds)
    )

    # things we want to log to MLflow:
    # - the data we used to train the model
    # - parameters
    # - EDA report
    # - Model Performance Metrics
    # tags to specify environment - prod, staging, dev

    with mlflow.start_run():
        logger.info("Starting MLflow run...")

        mlflow.log_param("features", features)
        mlflow.log_param("crypto_pair", crypto_pair)
        mlflow.log_param("candle_seconds", candle_seconds)
        mlflow.log_param("prediction_horizon_seconds", prediction_horizon_seconds)
        mlflow.log_param("train_test_split_ratio", train_test_split_ratio)
        mlflow.log_param("days_in_past_to_train", days_in_past_to_train)

        # Step 1: Load technical indicators data from Rising Wave
        ts_data = load_ts_data_from_risingwave(
            host=risingwave_host,
            port=risingwave_port,
            user=risingwave_user,
            password=risingwave_password,
            database=risingwave_database,
            pair=crypto_pair,
            days_in_past=days_in_past_to_train,
            candle_seconds=candle_seconds,
        )

        # Step 2: Add target col
        ts_data["target"] = ts_data["close"].shift(
            -prediction_horizon_seconds // candle_seconds
        )

        # keep only the features
        ts_data = ts_data[features + ["target"]]

        # drop the rows for which target is NaN - e.g. last 5 rows for 300s prediction horizon with 60s candles
        ts_data = ts_data.dropna(subset=["target"])

        # log the data to ML flow
        from mlflow.data.pandas_dataset import from_pandas

        dataset = from_pandas(ts_data, source="RisingWave")
        mlflow.log_input(dataset, context="training")

        # log dataset size
        mlflow.log_param("ts_data_shape", ts_data.shape)

        # Step 3: Validate the data
        validate_data(ts_data)

        # Step 4: Profile the data
        ts_data_to_profile = (
            ts_data.head(n_rows_for_data_profiling)
            if n_rows_for_data_profiling
            else ts_data
        )
        generate_eda_report(ts_data_to_profile, output_html_path=eda_report_html_path)
        logger.info("Pushing EDA report to MLflow")
        mlflow.log_artifact(eda_report_html_path, artifact_path="eda_report")

        # Step 5: Split the data into train and test sets
        train_size = int(len(ts_data) * train_test_split_ratio)
        train_data = ts_data[:train_size]
        test_data = ts_data[train_size:]
        mlflow.log_param("train_data_shape", train_data.shape)
        mlflow.log_param("test_data_shape", test_data.shape)

        # Step 6: Split data into features and target
        X_train = train_data.drop(columns=["target"])
        y_train = train_data["target"]
        X_test = test_data.drop(columns=["target"])
        y_test = test_data["target"]
        mlflow.log_param("X_train_shape", X_train.shape)
        mlflow.log_param("X_test_shape", X_test.shape)
        mlflow.log_param("y_train_shape", y_train.shape)
        mlflow.log_param("y_test_shape", y_test.shape)

        # Step 7: Train a dummy baseline model
        from predictor.models import BaselineModel

        model = BaselineModel()
        y_pred = model.predict(X_test)

        from sklearn.metrics import mean_absolute_error

        test_mae_baseline = mean_absolute_error(y_test, y_pred)
        mlflow.log_metric("test_mae_baseline", test_mae_baseline)
        logger.info(f"Test MAE of baseline model: {test_mae_baseline}")

        # Step 8: Train a set of N models to get a sense of what model will work best for this use case
        # lazypredict uses default hyperparameter for each model
        from predictor.models import generate_lazypredict_model_table

        models_scores = generate_lazypredict_model_table(
            X_train, X_test, y_train, y_test
        )
        # reset the index so that the model names are logged as a column not as index
        models_scores.reset_index(inplace=True)
        mlflow.log_table(
            models_scores, "models_scores_with_default_hyperparameters.json"
        )
        logger.info("Trained N models")
        logger.info(f"Models scores:\n{models_scores.to_string()}")


if __name__ == "__main__":
    train(
        mlflow_tracking_uri="http://localhost:8889",
        risingwave_host="localhost",
        risingwave_port="4567",
        risingwave_user="root",
        risingwave_password="",
        risingwave_database="dev",
        crypto_pair="BTC/USD",
        days_in_past_to_train=30,
        candle_seconds=60,
        prediction_horizon_seconds=300,
        train_test_split_ratio=0.8,
        n_rows_for_data_profiling=1,
        eda_report_html_path="./eda_report.html",
        features=[
            "open",
            "high",
            "low",
            "close",
            "window_start_ms",
            "volume",
            "sma_7",
            "sma_14",
            "sma_21",
            "sma_60",
            "rsi_7",
            "rsi_14",
            "rsi_21",
            "rsi_60",
            "macd_7",
            "macdsignal_7",
            "macdhist_7",
            "obv",
            "ema_7",
            "ema_14",
            "ema_21",
            "ema_60",
        ],
    )
