# Runs INSIDE RisingWave's MinIO pod (piped in by kind/install_mlflow.sh), because that
# image already ships the `mc` admin client. Gives MLflow its own MinIO user, limited to
# its own bucket, instead of handing it the root credentials that also own RisingWave's
# state store.
#
# Safe to re-run: every step either converges or is a no-op. Re-running with a different
# SECRET_KEY rotates the key; the old one stops working.
#
# Expects: ROOT_USER ROOT_PASSWORD ACCESS_KEY SECRET_KEY BUCKET POLICY
set -euo pipefail
export MC_CONFIG_DIR=/tmp/.mc-mlflow
mc alias set local http://localhost:9000 "$ROOT_USER" "$ROOT_PASSWORD" >/dev/null
mc mb --ignore-existing "local/${BUCKET}" >/dev/null
cat > /tmp/mlflow-policy.json <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    {"Effect": "Allow", "Action": ["s3:*"], "Resource": ["arn:aws:s3:::${BUCKET}", "arn:aws:s3:::${BUCKET}/*"]}
  ]
}
JSON
mc admin policy create local "${POLICY}" /tmp/mlflow-policy.json >/dev/null
mc admin user add local "${ACCESS_KEY}" "${SECRET_KEY}" >/dev/null
out="$(mc admin policy attach local "${POLICY}" --user "${ACCESS_KEY}" 2>&1)" || {
    case "${out}" in *"already attached"*|*"already mapped"*) ;; *) echo "${out}" >&2; exit 1;; esac
}
rm -f /tmp/mlflow-policy.json
echo "provisioned ${ACCESS_KEY} on ${BUCKET}"
