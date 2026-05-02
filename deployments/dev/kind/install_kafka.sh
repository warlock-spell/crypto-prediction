#!/bin/bash
set -euo pipefail

# Installs Strimzi (operator + CRDs) and then creates the Kafka cluster defined
# in manifests/kafka-e11b.yaml.

NAMESPACE="kafka"
MANIFEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/manifests"
KAFKA_MANIFEST="${MANIFEST_DIR}/kafka-e11b.yaml"

echo "Ensuring namespace '${NAMESPACE}' exists..."
kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1 || kubectl create namespace "${NAMESPACE}"

echo "Installing/Updating Strimzi in namespace '${NAMESPACE}'..."
kubectl apply -f "https://strimzi.io/install/latest?namespace=${NAMESPACE}" -n "${NAMESPACE}"

echo "Waiting for Strimzi CRDs to be established..."
# These are the CRDs required by kafka-e11b.yaml
kubectl wait --for=condition=Established --timeout=300s crd/kafkas.kafka.strimzi.io
kubectl wait --for=condition=Established --timeout=300s crd/kafkanodepools.kafka.strimzi.io

echo "Waiting for Strimzi operator deployment to be ready..."
kubectl -n "${NAMESPACE}" rollout status deploy/strimzi-cluster-operator --timeout=300s

echo "Applying Kafka manifest: ${KAFKA_MANIFEST}"
kubectl apply -f "${KAFKA_MANIFEST}"
