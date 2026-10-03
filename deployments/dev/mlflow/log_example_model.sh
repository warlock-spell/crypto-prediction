#!/bin/bash
set -euo pipefail

# Runs log_example_model.py against the cluster's MLflow, with credentials read from the cluster.
#
# The Python dependencies are supplied for this run only (`uv run --no-project --with`),
# so testing MLflow does not add mlflow or scikit-learn to the project's own dependencies.
# The client is pinned to the server's version: MLflow clients and servers can disagree
# across releases.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAMESPACE="mlflow"
MLFLOW_VERSION="3.3.2"

secret_value() {
    kubectl -n "${NAMESPACE}" get secret mlflow-tracking -o "jsonpath={.data.$1}" | base64 --decode
}

MLFLOW_TRACKING_USERNAME="$(secret_value admin-user)"
MLFLOW_TRACKING_PASSWORD="$(secret_value admin-password)"
export MLFLOW_TRACKING_USERNAME MLFLOW_TRACKING_PASSWORD

uv run --no-project \
    --with "mlflow==${MLFLOW_VERSION}" \
    --with scikit-learn \
    --with pandas \
    python "${SCRIPT_DIR}/log_example_model.py"
