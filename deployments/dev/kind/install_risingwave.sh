#!/bin/bash
set -euo pipefail

# Pinned so a rebuild installs the chart we actually tested against, rather than
# whatever is newest that day. Verified working: 0.2.56 (RisingWave v3.0.2).
# Bump deliberately, then re-run `make rebuild-all` and `make risingwave-count`.
RISINGWAVE_CHART_VERSION="0.2.56"

helm repo add risingwavelabs https://risingwavelabs.github.io/helm-charts/ --force-update

helm repo update

helm upgrade --install --create-namespace --wait risingwave risingwavelabs/risingwave \
    --version "${RISINGWAVE_CHART_VERSION}" \
    --namespace=risingwave -f manifests/risingwave-values.yaml
