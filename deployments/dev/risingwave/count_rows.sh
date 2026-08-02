#!/bin/bash
set -euo pipefail

# Reports how many rows RisingWave has ingested for a table — the quickest way to
# confirm the Kafka -> RisingWave path is actually flowing.
#
# Usage: ./count_rows.sh [table_name]    (default: technical_indicators)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

TABLE="${1:-technical_indicators}"

rw_wait_ready

if ! rw_table_exists "${TABLE}"; then
    echo "ERROR: table 'public.${TABLE}' does not exist. Run 'make risingwave-setup' first." >&2
    exit 1
fi

rw_psql -c "SELECT count(*) AS rows FROM ${TABLE};" </dev/null
