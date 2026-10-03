-- Runs against RisingWave's Postgres (piped in by kind/install_mlflow.sh): the MLflow
-- tracking server keeps its metadata here, and its login/auth state in mlflow_auth.
--
-- Safe to re-run. Expects psql variables db_user and db_password.

-- CREATE USER and CREATE DATABASE have no IF NOT EXISTS, and CREATE DATABASE cannot run
-- inside a DO block, so each statement is generated only when missing and run by \gexec.
SELECT format('CREATE USER %I', :'db_user')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'db_user') \gexec

-- Always (re)set the password, so it converges on mlflow-values.yaml even if it changed.
SELECT format('ALTER USER %I WITH ENCRYPTED PASSWORD %L', :'db_user', :'db_password') \gexec

SELECT format('CREATE DATABASE %I WITH ENCODING ''UTF8'' OWNER %I', db, :'db_user')
FROM unnest(ARRAY['mlflow', 'mlflow_auth']) AS db
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = db) \gexec
