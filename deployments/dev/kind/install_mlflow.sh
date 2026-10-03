#!/bin/bash
set -euo pipefail

# Installs the MLflow tracking server, backed by the Postgres and MinIO that RisingWave
# already runs, so MLflow needs no database or object store of its own.
#
# Order matters: the MinIO user and the database must exist before the server starts,
# or its pod crash-loops on boot. Every step is safe to re-run, so this doubles as the way
# to push changes to manifests/mlflow-values.yaml.

NAMESPACE="mlflow"
RW_NAMESPACE="risingwave"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST_DIR="${SCRIPT_DIR}/manifests"
MLFLOW_DIR="${SCRIPT_DIR}/../mlflow"

# Pinned so a rebuild installs the chart we actually tested against.
# Verified working: 5.1.17 (MLflow 3.3.2).
MLFLOW_CHART_VERSION="5.1.17"

# Must match externalS3 in manifests/mlflow-values.yaml.
MINIO_BUCKET="mlflow-d971"
MINIO_SECRET_NAME="mlflow-minio-secret"
MINIO_ACCESS_KEY="mlflow"
MINIO_POLICY="mlflow-readwrite"

# Must match externalDatabase in manifests/mlflow-values.yaml.
DB_USER="mlflow"
DB_PASSWORD="mlflow"

pod_by_label() {
    kubectl -n "${RW_NAMESPACE}" get pod -l "$1" -o jsonpath='{.items[0].metadata.name}'
}

secret_value() {
    # namespace, secret, key
    kubectl -n "$1" get secret "$2" -o "jsonpath={.data.$3}" | base64 --decode
}

provision_minio_user() {
    local secret_key root_user root_password pod

    # Reuse the key from a previous run, so re-running does not rotate it out from under a
    # running MLflow. A fresh cluster has no secret yet, so one is generated, and it only
    # ever lives in the cluster: nothing is written to the repo.
    if kubectl -n "${NAMESPACE}" get secret "${MINIO_SECRET_NAME}" >/dev/null 2>&1; then
        secret_key="$(secret_value "${NAMESPACE}" "${MINIO_SECRET_NAME}" SecretKey)"
    else
        secret_key="$(openssl rand -hex 24)"
    fi

    root_user="$(secret_value "${RW_NAMESPACE}" risingwave-minio root-user)"
    root_password="$(secret_value "${RW_NAMESPACE}" risingwave-minio root-password)"
    pod="$(pod_by_label app.kubernetes.io/name=minio)"

    echo "Provisioning MinIO user '${MINIO_ACCESS_KEY}' scoped to bucket '${MINIO_BUCKET}'..."
    kubectl -n "${RW_NAMESPACE}" exec -i "${pod}" -- env \
        ROOT_USER="${root_user}" ROOT_PASSWORD="${root_password}" \
        ACCESS_KEY="${MINIO_ACCESS_KEY}" SECRET_KEY="${secret_key}" \
        BUCKET="${MINIO_BUCKET}" POLICY="${MINIO_POLICY}" \
        bash -s < "${MLFLOW_DIR}/provision_minio.sh"

    # `create --dry-run | apply` so re-running updates in place instead of failing.
    kubectl -n "${NAMESPACE}" create secret generic "${MINIO_SECRET_NAME}" \
        --from-literal=AccessKeyID="${MINIO_ACCESS_KEY}" \
        --from-literal=SecretKey="${secret_key}" \
        --dry-run=client -o yaml | kubectl apply -f -
}

provision_database() {
    local pod postgres_password
    pod="$(pod_by_label app.kubernetes.io/name=postgresql)"
    postgres_password="$(secret_value "${RW_NAMESPACE}" risingwave-postgresql postgres-password)"

    echo "Provisioning Postgres user '${DB_USER}' and databases mlflow, mlflow_auth..."
    kubectl -n "${RW_NAMESPACE}" exec -i "${pod}" -- env PGPASSWORD="${postgres_password}" \
        psql -U postgres -h 127.0.0.1 -v ON_ERROR_STOP=1 -q \
        -v db_user="${DB_USER}" -v db_password="${DB_PASSWORD}" \
        -f - < "${MLFLOW_DIR}/provision_postgres.sql"
}

kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1 || kubectl create namespace "${NAMESPACE}"

provision_minio_user
provision_database

# Generous timeout: the first install pulls the MLflow image, which is large.
helm upgrade --install --wait --timeout 15m mlflow oci://registry-1.docker.io/bitnamicharts/mlflow \
    --version "${MLFLOW_CHART_VERSION}" \
    --namespace="${NAMESPACE}" \
    --values "${MANIFEST_DIR}/mlflow-values.yaml"

echo
echo "MLflow installed -> http://localhost:8889"
echo "Login: make mlflow-credentials"
