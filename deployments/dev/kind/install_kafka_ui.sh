#!/bin/bash
set -euo pipefail

NAMESPACE="kafka"
MANIFEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/manifests"

kubectl apply -f "${MANIFEST_DIR}/kafka-ui-all-in-one.yaml"

echo "Waiting for kafka-ui deployment to become ready..."
kubectl -n "${NAMESPACE}" rollout status deploy/kafka-ui --timeout=180s

echo "Port-forwarding kafka-ui service to http://localhost:8182 in the background"
kubectl -n "${NAMESPACE}" port-forward svc/kafka-ui 8182:8080 > /dev/null 2>&1 &
