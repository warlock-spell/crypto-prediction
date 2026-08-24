#!/bin/bash
set -euo pipefail

# Provisions every dashboard in ./dashboards into Grafana, as one labelled ConfigMap each.
#
# The Grafana sidecar (sidecar.dashboards in manifests/grafana-values.yaml) watches all
# namespaces for ConfigMaps carrying the `grafana_dashboard` label and writes whatever it
# finds into the running pod. That means this needs no helm upgrade and does not restart
# Grafana: edit a JSON file, re-run this, and the dashboard updates in place.
#
# Dashboards are committed as JSON rather than built in the UI, for the same reason the
# datasource is - UI state does not survive `make clean` and cannot be reviewed in a diff.

NAMESPACE="monitoring"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DASHBOARD_DIR="${SCRIPT_DIR}/dashboards"
FOLDER="Crypto Prediction"

shopt -s nullglob
dashboards=("${DASHBOARD_DIR}"/*.json)

if [[ ${#dashboards[@]} -eq 0 ]]; then
    echo "No dashboards in ${DASHBOARD_DIR}, nothing to do."
    exit 0
fi

kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1 || kubectl create namespace "${NAMESPACE}"

for dashboard in "${dashboards[@]}"; do
    name="$(basename "${dashboard}" .json)"
    configmap="grafana-dashboard-${name//_/-}"

    # Fail here rather than letting Grafana silently skip a malformed dashboard.
    if ! python3 -c "import json,sys; json.load(open(sys.argv[1]))" "${dashboard}"; then
        echo "ERROR: ${dashboard} is not valid JSON." >&2
        exit 1
    fi

    echo "Applying ${configmap} from $(basename "${dashboard}")..."
    # `create --dry-run | apply` rather than plain `create`, so re-running updates the
    # ConfigMap in place instead of failing with AlreadyExists.
    kubectl -n "${NAMESPACE}" create configmap "${configmap}" \
        --from-file="${name}.json=${dashboard}" \
        --dry-run=client -o yaml \
        | kubectl -n "${NAMESPACE}" apply -f -

    # The label is what the sidecar selects on; the annotation decides which Grafana
    # folder it lands in (sidecar.dashboards.folderAnnotation).
    kubectl -n "${NAMESPACE}" label configmap "${configmap}" grafana_dashboard=1 --overwrite >/dev/null
    kubectl -n "${NAMESPACE}" annotate configmap "${configmap}" grafana_folder="${FOLDER}" --overwrite >/dev/null
done

echo
echo "Done. Grafana -> http://localhost:3000  (folder: ${FOLDER})"
