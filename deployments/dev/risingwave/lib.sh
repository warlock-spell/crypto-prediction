#!/bin/bash
# Shared connection helpers for talking to RisingWave. Meant to be sourced.
#
# Why exec into the metastore Postgres pod instead of just running psql?
# Neither the host nor the RisingWave frontend image ships a psql client, and making
# a host-side install a prerequisite would break "clone the repo and run make".
# The Bitnami postgresql pod (enabled via metaStore.postgresql.enabled in
# kind/manifests/risingwave-values.yaml) already has one and reaches the frontend
# over in-cluster DNS, so it doubles as our SQL client.

RW_NAMESPACE="${RW_NAMESPACE:-risingwave}"
RW_HOST="${RW_HOST:-risingwave}"
RW_PORT="${RW_PORT:-4567}"
RW_DB="${RW_DB:-dev}"
RW_USER="${RW_USER:-root}"

# Pod that provides the psql client binary.
rw_client_pod() {
    kubectl -n "${RW_NAMESPACE}" get pod \
        -l app.kubernetes.io/name=postgresql \
        -o jsonpath='{.items[0].metadata.name}'
}

# This project keeps its kubeconfig isolated per deployments/Readme.md, so running a
# script from a shell that never loaded it is easy to do. Check up front and say so,
# rather than letting the readiness loop spin for minutes on an unreachable cluster.
rw_preflight() {
    if ! kubectl get namespace "${RW_NAMESPACE}" >/dev/null 2>&1; then
        echo "ERROR: cannot reach namespace '${RW_NAMESPACE}' with the current kubectl context." >&2
        echo "  KUBECONFIG=${KUBECONFIG:-<unset>}" >&2
        echo "  Run these through 'make' from the repo root, or set KUBECONFIG yourself" >&2
        echo "  (see deployments/dev/Readme.md). Is the cluster up? 'make create-cluster'" >&2
        return 1
    fi
}

# Block until RisingWave actually answers queries.
# `kubectl wait` on the frontend pod is not enough: the pod reports Ready before the
# SQL layer accepts connections, which makes `make rebuild-all` race on a cold cluster.
rw_wait_ready() {
    local attempts="${1:-36}" pod i
    rw_preflight || return 1
    for ((i = 1; i <= attempts; i++)); do
        pod="$(rw_client_pod 2>/dev/null || true)"
        if [[ -n "${pod}" ]] && kubectl -n "${RW_NAMESPACE}" exec "${pod}" -- \
            psql -h "${RW_HOST}" -p "${RW_PORT}" -d "${RW_DB}" -U "${RW_USER}" \
            -tAc 'SELECT 1' >/dev/null 2>&1; then
            return 0
        fi
        [[ ${i} -eq 1 ]] && echo "Waiting for RisingWave to accept queries..."
        sleep 5
    done
    echo "ERROR: RisingWave did not become ready after $((attempts * 5))s" >&2
    return 1
}

# Run psql non-interactively against RisingWave. Args are passed straight through,
# so callers use -f - to read SQL from stdin, or -c / -tAc for one-off statements.
rw_psql() {
    kubectl -n "${RW_NAMESPACE}" exec -i "$(rw_client_pod)" -- \
        psql -h "${RW_HOST}" -p "${RW_PORT}" -d "${RW_DB}" -U "${RW_USER}" \
        -v ON_ERROR_STOP=1 "$@"
}

# True if a table exists in the public schema.
# Counts rather than matching a sentinel row: RisingWave lists a Kafka-backed table
# twice in information_schema.tables (once as BASE TABLE, once as SOURCE).
rw_table_exists() {
    local table="$1" found
    found="$(rw_psql -tAc \
        "SELECT count(*) FROM information_schema.tables
         WHERE table_schema = 'public' AND table_name = '${table}';" </dev/null)"
    [[ "${found}" != "0" ]]
}
