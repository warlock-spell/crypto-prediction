#!/bin/bash
set -euo pipefail

# Installs Grafana, pre-wired to RisingWave via the datasource provisioned in
# manifests/grafana-values.yaml. Re-runnable: `helm upgrade --install` is idempotent,
# so this doubles as the way to push datasource edits without rebuilding the cluster.

NAMESPACE="monitoring"
MANIFEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/manifests"

# Grafana handed this chart over to the community repo on 2026-01-30. The old
# grafana/helm-charts copy still resolves but is flagged deprecated and frozen at
# Grafana 12.3.1, so it no longer receives fixes or security patches.
helm repo add grafana-community https://grafana-community.github.io/helm-charts --force-update
helm repo update grafana-community

# Pinned so a rebuild installs the chart we actually tested against. This repo moves
# fast: the deprecated chart we came from was 10.5.15, and an unpinned jump across two
# majors is exactly how provisioning silently stops working.
# Verified working: 12.10.1 (Grafana 13.1.1).
GRAFANA_CHART_VERSION="12.10.1"

helm upgrade --install --create-namespace --wait grafana grafana-community/grafana \
    --version "${GRAFANA_CHART_VERSION}" \
    --namespace="${NAMESPACE}" \
    --values "${MANIFEST_DIR}/grafana-values.yaml"

echo
echo "Grafana installed. It is ClusterIP-only, so reach it with:"
echo "    make grafana-forward    # http://localhost:3000"
