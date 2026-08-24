SERVICES := trades candles technical_indicators

# Default environment
ENV ?= dev

# Load environment specific configurations (ignores if file is missing)
# Note: For local development and staging environments, loading .env files like this is a standard practice.
# However, for a true Production environment, it's best practice to omit the local .env files and instead 
# inject secrets/kubeconfigs securely and dynamically via your CI/CD pipeline (e.g., GitHub Actions, Vault, Terraform).
-include deployments/$(ENV)/.env.local
export

# Get version from pyproject.toml
VERSION := $(shell grep -E '^version = ' pyproject.toml | cut -d '"' -f 2)

# Image tagging logic based on environment
ifeq ($(ENV),prod)
    IMAGE_REGISTRY ?= ghcr.io/warlock-spell/crypto-prediction-
    IMAGE_TAG ?= $(VERSION)-beta.$(shell date +%s)
else
    IMAGE_REGISTRY ?= 
    IMAGE_TAG ?= dev
endif

dev-%:
	uv run services/$*/src/$*/main.py

build: $(addprefix build-, $(SERVICES))
build-%:
	# Note: $(subst _,-,$*) converts underscores to hyphens in image names 
	# because Kubernetes expects hyphens, while Python modules require underscores.
	docker build -t $(IMAGE_REGISTRY)$(subst _,-,$*):$(IMAGE_TAG) -f docker/$*/DockerFile .

push: $(addprefix push-, $(SERVICES))
push-%:
ifeq ($(ENV),prod)
	docker push $(IMAGE_REGISTRY)$(subst _,-,$*):$(IMAGE_TAG)
else
	kind load docker-image $(IMAGE_REGISTRY)$(subst _,-,$*):$(IMAGE_TAG) --name crypto-prediction-service
endif

build-push: build push

deploy: $(addprefix deploy-, $(SERVICES))
deploy-%: build-% push-%
	kubectl delete -f deployments/$(ENV)/$*/$*.yaml --ignore-not-found
	kubectl apply -f deployments/$(ENV)/$*/$*.yaml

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

clean-services: $(addprefix clean-service-, $(SERVICES))
clean-service-%:
	-kubectl delete -f deployments/$(ENV)/$*/$*.yaml --ignore-not-found

clean-cluster:
	-kind delete cluster --name crypto-prediction-service
	-docker network rm crypto-prediction-service-network

clean: clean-services clean-cluster

rebuild-all: clean create-cluster deploy risingwave-setup

lint:
	ruff check . --fix
