#!/bin/bash
set -euo pipefail

# Prints the MLflow login. Read from the cluster rather than the values file, so it shows
# what the running server actually accepts.

NAMESPACE="mlflow"

secret_value() {
    kubectl -n "${NAMESPACE}" get secret mlflow-tracking -o "jsonpath={.data.$1}" | base64 --decode
}

if ! kubectl -n "${NAMESPACE}" get secret mlflow-tracking >/dev/null 2>&1; then
    echo "ERROR: no mlflow-tracking secret in namespace '${NAMESPACE}'. Is MLflow installed? (make mlflow-setup)" >&2
    exit 1
fi

echo "MLflow   -> http://localhost:8889"
echo "user     :  $(secret_value admin-user)"
echo "password :  $(secret_value admin-password)"
