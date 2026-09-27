#!/bin/bash
set -euo pipefail

# Deploys one service to the given environment's Kubernetes cluster.
#
# Usage: scripts/deploy.sh <service> <env>
#   service   directory name under deployments/<env>/, e.g. technical_indicators
#   env       dev | prod

service="${1:-}"
env="${2:-}"

if [ -z "${service}" ] || [ -z "${env}" ]; then
    echo "Usage: $0 <service> <env>" >&2
    exit 1
fi

if [ "${env}" != "dev" ] && [ "${env}" != "prod" ]; then
    echo "env must be either dev or prod" >&2
    exit 1
fi

# Resolved from this script's own location, so it works from any working directory.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "${REPO_ROOT}/deployments/${env}"

# Pick up KUBECONFIG from deployments/<env>/.env.local, so a deploy cannot land on
# whatever cluster kubectl happens to be pointing at. The Makefile already exports it,
# so this only matters when running the script directly.
if command -v direnv >/dev/null 2>&1; then
    eval "$(direnv export bash)"
fi
echo "KUBECONFIG=${KUBECONFIG:-<unset>}"

# The manifests pin themselves to this namespace, and kubectl refuses to apply into one
# that does not exist. Creating it here keeps the services out of `default`, where they
# would otherwise sit alongside anything else that was left unlabelled.
NAMESPACE="crypto-prediction"
kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1 || kubectl create namespace "${NAMESPACE}"

if [ -f "${service}/kustomization.yaml" ]; then
    echo "Deploying ${service} with kustomize"
    # Delete then apply, so changes to immutable fields do not fail the apply.
    kustomize build "${service}" | kubectl delete --ignore-not-found=true -f -
    kustomize build "${service}" | kubectl apply -f -
else
    manifest="${service}/${service}.yaml"
    if [ ! -f "${manifest}" ]; then
        echo "No manifest at deployments/${env}/${manifest}" >&2
        exit 1
    fi
    echo "Deploying ${service} from ${manifest}"
    kubectl delete -f "${manifest}" --ignore-not-found=true
    kubectl apply -f "${manifest}"
fi
