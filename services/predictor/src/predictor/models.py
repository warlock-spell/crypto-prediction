import pandas as pd


class BaselineModel:
    def __init__(self):
        pass

    def fit(self, X, y):
        pass

    def predict(self, X) -> pd.Series:
        return X["close"]


def generate_lazypredict_model_table(
    X_train: pd.DataFrame,
    X_test: pd.DataFrame,
    y_train: pd.Series,
    y_test: pd.Series,
) -> pd.DataFrame:
    """
    Generate a table of lazypredict models with their performance metrics.
    """
    # lazypredict comes with default ml flow set up
    # unset it
    import os

    existing_mlflow_tracking_uri = os.environ.pop("MLFLOW_TRACKING_URI", None)
    try:
        from lazypredict.Supervised import LazyRegressor
        from sklearn.metrics import mean_absolute_error

        # Initialize the LazyRegressor
        # We'll use the defaults - no need to pass any parameters
        # unless you want to
        regressor = LazyRegressor(
            verbose=0,
            ignore_warnings=True,
            custom_metric=mean_absolute_error,
        )

        # Fit the models on the training data
        models, _ = regressor.fit(X_train, X_test, y_train, y_test)
        return models
    finally:
        if existing_mlflow_tracking_uri is not None:
            os.environ["MLFLOW_TRACKING_URI"] = existing_mlflow_tracking_uri
