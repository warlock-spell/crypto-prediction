"""End-to-end check of the MLflow deployment: tracking, model registry and artifacts.

Trains a tiny model and logs it, which exercises every backing service at once:
params and metrics go to Postgres, the model files go to MinIO through the tracking
server, and registering the model writes to the registry. It then loads the model back,
proving the artifact round trip rather than just the upload.

Run with `make mlflow-test`, which supplies the credentials from the cluster.
"""

import os

import mlflow
from mlflow.models import infer_signature
from sklearn import datasets
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score
from sklearn.model_selection import train_test_split

TRACKING_URI = os.environ.get("MLFLOW_TRACKING_URI", "http://localhost:8889")

for var in ("MLFLOW_TRACKING_USERNAME", "MLFLOW_TRACKING_PASSWORD"):
    if not os.environ.get(var):
        raise SystemExit(f"{var} is not set. Run this through `make mlflow-test`.")

X, y = datasets.load_iris(return_X_y=True)
X_train, X_test, y_train, y_test = train_test_split(
    X, y, test_size=0.2, random_state=42
)

# `multi_class` from the original quickstart is gone: scikit-learn removed it in 1.7,
# and multinomial is now the only behaviour.
params = {"solver": "lbfgs", "max_iter": 1000, "random_state": 8888}

lr = LogisticRegression(**params)
lr.fit(X_train, y_train)
accuracy = accuracy_score(y_test, lr.predict(X_test))

mlflow.set_tracking_uri(TRACKING_URI)
mlflow.set_experiment("MLflow Quickstart")

with mlflow.start_run() as run:
    mlflow.log_params(params)
    mlflow.log_metric("accuracy", accuracy)
    mlflow.set_tag("Training Info", "Basic LR model for iris data")

    model_info = mlflow.sklearn.log_model(
        sk_model=lr,
        # `name`, not `artifact_path`: MLflow 3 deprecated the latter.
        name="iris_model",
        signature=infer_signature(X_train, lr.predict(X_train)),
        input_example=X_train,
        registered_model_name="tracking-quickstart",
    )

# Load the model back from MinIO and make sure it still predicts the same thing.
reloaded = mlflow.sklearn.load_model(model_info.model_uri)
assert (reloaded.predict(X_test) == lr.predict(X_test)).all(), (
    "reloaded model disagrees"
)

print(f"run id     : {run.info.run_id}")
print(f"accuracy   : {accuracy:.3f}")
print(f"model uri  : {model_info.model_uri}")
print("artifacts  : uploaded to MinIO and loaded back")
print(f"ok         -> {TRACKING_URI}/#/experiments/{run.info.experiment_id}")
