SERVICES := trades candles technical_indicators

# One-off Jobs. Deployed like services, but never built: they have no Dockerfile of their
# own and reuse a service image with different env. Each needs a manifest at
# deployments/$(ENV)/<name>/<name>.yaml, the same layout the services use.
JOBS := backfill_technical_indicators

# Default environment
ENV ?= dev

# Load environment specific configurations (ignores if file is missing)
# Note: For local development and staging environments, loading .env files like this is a standard practice.
# However, for a true Production environment, it's best practice to omit the local .env files and instead 
# inject secrets/kubeconfigs securely and dynamically via your CI/CD pipeline (e.g., GitHub Actions, Vault, Terraform).
-include deployments/$(ENV)/.env.local
export

# Note: image names, tags and the registry are defined in scripts/build-and-push-image.sh,
# the single place that builds images. They are deliberately not duplicated here.

dev-%:
	uv run services/$*/src/$*/main.py

# Image name/tagging, the kind cluster name and the registry all live in the script now,
# so `make` and a direct `./scripts/...` run cannot drift apart. ENV is passed through on
# every call; it defaults to dev at the top of this file.
build-push: $(addprefix build-push-, $(SERVICES))
build-push-%:
	chmod +x scripts/build-and-push-image.sh
	./scripts/build-and-push-image.sh $* $(ENV)

# Deploys every service. Each one is built and loaded first, so `make deploy` always
# ships the current working tree rather than whatever image the cluster already had.
deploy: $(addprefix deploy-, $(SERVICES)) $(addprefix deploy-job-, $(JOBS))
deploy-%: build-push-%
	chmod +x scripts/deploy.sh
	./scripts/deploy.sh $* $(ENV)

# Jobs have no image of their own: they reuse the service images with different env, and
# one manifest may reference several, so every service image is built first. deploy.sh
# deletes before applying, so re-running restarts a finished Job rather than failing on
# its immutable pod template.
deploy-job-%: build-push
	chmod +x scripts/deploy.sh
	./scripts/deploy.sh $* $(ENV)

create-cluster:
	cd deployments/$(ENV)/kind && chmod +x create_cluster.sh && ./create_cluster.sh

# Create the RisingWave tables declared in services/*/query.sql.
# Safe to re-run: the DDL uses IF NOT EXISTS, so existing tables keep their data.
# Must run after `deploy`, because RisingWave will not create a Kafka-backed table
# until the topic exists, and the topics are created lazily by the services.
risingwave-setup:
	chmod +x deployments/$(ENV)/risingwave/apply_sql.sh
	./deployments/$(ENV)/risingwave/apply_sql.sh

# Row count for a RisingWave table, to confirm data is landing.
# Defaults to technical_indicators; override with `make risingwave-count TABLE=candles`.
risingwave-count:
	chmod +x deployments/$(ENV)/risingwave/count_rows.sh
	./deployments/$(ENV)/risingwave/count_rows.sh $(TABLE)

# Re-apply the Grafana chart, including the RisingWave datasource provisioned in
# kind/manifests/grafana-values.yaml. create-cluster already installs Grafana, so this
# is for pushing datasource edits without rebuilding the whole cluster.
grafana-setup:
	chmod +x deployments/$(ENV)/kind/install_grafana.sh
	./deployments/$(ENV)/kind/install_grafana.sh

# Push the dashboards in kind/dashboards into Grafana. Picked up from labelled
# ConfigMaps by the sidecar, so this needs no helm upgrade and does not restart the pod.
grafana-dashboards:
	chmod +x deployments/$(ENV)/kind/install_dashboards.sh
	./deployments/$(ENV)/kind/install_dashboards.sh

# Escape hatch. Grafana is reachable at localhost:3000 without this, via the NodePort
# mapped in kind/kind-with-portmapping.yaml. Use this only when that mapping is not in
# place - an older cluster, or a port collision that made you override the nodePort.
# Runs in the foreground; Ctrl-C to stop.
grafana-forward:
	@echo "Grafana -> http://localhost:3000 (credentials in deployments/$(ENV)/kind/manifests/grafana-values.yaml)"
	kubectl -n monitoring port-forward svc/grafana 3000:80

# Re-apply MLflow: its MinIO user, its databases, and the chart. create-cluster already
# runs this, so it is for pushing changes to kind/manifests/mlflow-values.yaml.
mlflow-setup:
	chmod +x deployments/$(ENV)/kind/install_mlflow.sh
	./deployments/$(ENV)/kind/install_mlflow.sh

# The login for http://localhost:8889, read from the cluster.
mlflow-credentials:
	chmod +x deployments/$(ENV)/mlflow/credentials.sh
	./deployments/$(ENV)/mlflow/credentials.sh

# Train, log, register and reload a tiny model: checks tracking, registry and artifacts.
mlflow-test:
	chmod +x deployments/$(ENV)/mlflow/log_example_model.sh
	./deployments/$(ENV)/mlflow/log_example_model.sh

clean-services: $(addprefix clean-service-, $(SERVICES) $(JOBS))
clean-service-%:
	-kubectl delete -f deployments/$(ENV)/$*/$*.yaml --ignore-not-found

clean-cluster:
	-kind delete cluster --name crypto-prediction-service
	-docker network rm crypto-prediction-service-network

clean: clean-services clean-cluster

rebuild-all: clean create-cluster deploy risingwave-setup

lint:
	ruff check . --fix
