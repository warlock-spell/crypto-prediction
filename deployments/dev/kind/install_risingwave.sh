#!/bin/bash
set -euo pipefail

# Installs RisingWave from the chart in manifests/risingwave-values.yaml. Re-runnable:
# `helm upgrade --install` is idempotent.

NAMESPACE="risingwave"
# Resolved from this script's own location, not the caller's working directory, so it
# works whether it is run by create_cluster.sh (which cds into kind/) or from the repo root.
MANIFEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/manifests"

# Pinned so a rebuild installs the chart we actually tested against, rather than
# whatever is newest that day. Verified working: 0.2.56 (RisingWave v3.0.2).
# Bump deliberately, then re-run `make rebuild-all` and `make risingwave-count`.
RISINGWAVE_CHART_VERSION="0.2.56"

helm repo add risingwavelabs https://risingwavelabs.github.io/helm-charts/ --force-update
helm repo update risingwavelabs

helm upgrade --install --create-namespace --wait risingwave risingwavelabs/risingwave \
    --version "${RISINGWAVE_CHART_VERSION}" \
    --namespace="${NAMESPACE}" \
    --values "${MANIFEST_DIR}/risingwave-values.yaml"
