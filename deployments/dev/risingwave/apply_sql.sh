#!/bin/bash
set -euo pipefail

# Applies every services/*/query.sql to RisingWave, so the DDL that turns a Kafka
# topic into a queryable table is part of `make rebuild-all` rather than something
# you have to remember to paste into psql.
#
# Safe to re-run: each file uses CREATE ... IF NOT EXISTS, so anything already
# present is left alone (RisingWave logs a "skipping" NOTICE and moves on).
# A new service only needs to drop in a query.sql to be picked up here.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

# How long to keep retrying a file whose Kafka topic has not shown up yet.
TOPIC_WAIT_ATTEMPTS="${TOPIC_WAIT_ATTEMPTS:-36}"

# Recognises only RisingWave's "the Kafka topic isn't there yet" failure. Matching a
# bare "not found" would also swallow kubectl's own NotFound errors (a restarting pod,
# say), turning a real problem into a silent multi-minute wait.
is_missing_topic_error() {
    local msg="$1"
    [[ "${msg}" == *"failed to fetch metadata from kafka"* ]] ||
        [[ "${msg}" == *"topic "*" not found"* ]]
}

# RisingWave refuses to create a Kafka-backed table until the topic exists, and the
# topics here are created lazily by the service that produces to them. On a cold
# cluster the whole trades -> candles -> technical_indicators chain has to turn over
# before the last topic appears, so wait it out instead of failing the deploy.
# Any other error is surfaced immediately.
apply_sql_file() {
    local sql_file="$1" i output
    for ((i = 1; i <= TOPIC_WAIT_ATTEMPTS; i++)); do
        if output="$(rw_psql -f - <"${sql_file}" 2>&1)"; then
            echo "${output}"
            return 0
        fi
        if ! is_missing_topic_error "${output}"; then
            echo "${output}" >&2
            return 1
        fi
        [[ ${i} -eq 1 ]] && echo "  waiting for the Kafka topic to be produced..."
        sleep 5
    done
    echo "${output}" >&2
    echo "ERROR: gave up after $((TOPIC_WAIT_ATTEMPTS * 5))s waiting for the topic." >&2
    return 1
}

shopt -s nullglob
SQL_FILES=("${REPO_ROOT}"/services/*/query.sql)
shopt -u nullglob

if [[ ${#SQL_FILES[@]} -eq 0 ]]; then
    echo "No services/*/query.sql found, nothing to apply."
    exit 0
fi

rw_wait_ready

for sql_file in "${SQL_FILES[@]}"; do
    echo "Applying ${sql_file#"${REPO_ROOT}/"}..."
    apply_sql_file "${sql_file}"
done

echo
echo "Tables in 'public':"
# DISTINCT because a Kafka-backed table shows up as both BASE TABLE and SOURCE.
rw_psql -c "SELECT DISTINCT table_name FROM information_schema.tables
            WHERE table_schema = 'public' ORDER BY table_name;" </dev/null
