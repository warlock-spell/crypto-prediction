#!/bin/bash
set -euo pipefail

# Installs Strimzi (operator + CRDs) and then creates the Kafka cluster defined
# in manifests/kafka-e11b.yaml.

NAMESPACE="kafka"
MANIFEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/manifests"
KAFKA_MANIFEST="${MANIFEST_DIR}/kafka-e11b.yaml"

# Pinned so a rebuild months from now installs the operator we actually tested against.
# This one matters more than most: the operator only supports a fixed set of Kafka
# versions, so an unpinned upgrade can reject the `version: 4.2.0` in kafka-e11b.yaml
# and fail the cluster build. Bump this and that file together, deliberately.
# Verified working: 1.1.0.
STRIMZI_VERSION="1.1.0"
STRIMZI_URL="https://github.com/strimzi/strimzi-kafka-operator/releases/download/${STRIMZI_VERSION}/strimzi-cluster-operator-${STRIMZI_VERSION}.yaml"

echo "Ensuring namespace '${NAMESPACE}' exists..."
kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1 || kubectl create namespace "${NAMESPACE}"

echo "Installing/Updating Strimzi ${STRIMZI_VERSION} in namespace '${NAMESPACE}'..."
# strimzi.io/install/<version> is not a thing (only /latest), so pull the release asset
# directly. It ships with `namespace: myproject` baked in, hence the rewrite.
curl -sSL "${STRIMZI_URL}" \
    | sed "s/namespace: myproject/namespace: ${NAMESPACE}/g" \
    | kubectl apply -n "${NAMESPACE}" -f -

echo "Waiting for Strimzi CRDs to be established..."
# These are the CRDs required by kafka-e11b.yaml
kubectl wait --for=condition=Established --timeout=300s crd/kafkas.kafka.strimzi.io
kubectl wait --for=condition=Established --timeout=300s crd/kafkanodepools.kafka.strimzi.io

echo "Waiting for Strimzi operator deployment to be ready..."
kubectl -n "${NAMESPACE}" rollout status deploy/strimzi-cluster-operator --timeout=300s

echo "Applying Kafka manifest: ${KAFKA_MANIFEST}"
kubectl apply -f "${KAFKA_MANIFEST}"
