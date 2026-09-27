#!/bin/bash
set -euo pipefail

# Builds the docker image for one service and makes it available to the target
# environment: loaded into the local kind cluster for dev, pushed to the registry for prod.
#
# Usage: scripts/build-and-push-image.sh <service> <env>
#   service   directory name under services/ and docker/, e.g. technical_indicators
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

KIND_CLUSTER_NAME="crypto-prediction-service"
REGISTRY_PREFIX="ghcr.io/warlock-spell/crypto-prediction-"
SOURCE_URL="https://github.com/warlock-spell/crypto-prediction"

# Underscores to hyphens: Kubernetes and OCI image names expect hyphens, while the
# Python module (and so the services/ and docker/ directory) needs underscores.
image_name="${service//_/-}"
dockerfile="${REPO_ROOT}/docker/${service}/DockerFile"

if [ ! -f "${dockerfile}" ]; then
    echo "No Dockerfile at ${dockerfile}" >&2
    exit 1
fi

cd "${REPO_ROOT}"

if [ "${env}" = "dev" ]; then
    echo "Building ${image_name}:dev"
    docker build -t "${image_name}:dev" -f "${dockerfile}" .

    # Nothing to push in dev: the image is handed straight to the kind nodes, which is
    # why the dev manifests can use imagePullPolicy: Never.
    echo "Loading ${image_name}:dev into kind cluster ${KIND_CLUSTER_NAME}"
    kind load docker-image "${image_name}:dev" --name "${KIND_CLUSTER_NAME}"
else
    # Same tag scheme as the Makefile: the project version plus a build timestamp, so
    # every prod build is a distinct, ordered tag.
    version="$(grep -E '^version = ' "${REPO_ROOT}/pyproject.toml" | cut -d '"' -f 2)"
    image_tag="${version}-beta.$(date +%s)"
    image="${REGISTRY_PREFIX}${image_name}:${image_tag}"

    echo "Building and pushing ${image}"
    docker buildx build --push \
        --platform linux/amd64 \
        -t "${image}" \
        --label org.opencontainers.image.revision="$(git rev-parse HEAD)" \
        --label org.opencontainers.image.created="$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        --label org.opencontainers.image.url="${SOURCE_URL}/blob/main/docker/${service}/DockerFile" \
        --label org.opencontainers.image.title="${image_name}" \
        --label org.opencontainers.image.description="${image_name} service" \
        --label org.opencontainers.image.source="${SOURCE_URL}" \
        -f "${dockerfile}" .
fi
