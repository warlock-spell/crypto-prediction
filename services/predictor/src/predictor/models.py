import pandas as pd


class BaselineModel:
    def __init__(self):
        pass

    def fit(self, X, y):
        pass

    def predict(self, X) -> pd.Series:
        return X["close"]
