SERVICES := trades candles

# Default environment
ENV ?= dev

# Load environment specific configurations (ignores if file is missing)
# Note: For local development and staging environments, loading .env files like this is a standard practice.
# However, for a true Production environment, it's best practice to omit the local .env files and instead 
# inject secrets/kubeconfigs securely and dynamically via your CI/CD pipeline (e.g., GitHub Actions, Vault, Terraform).
-include deployments/$(ENV)/.env.local
export

dev-%:
	uv run services/$*/src/$*/main.py

build: $(addprefix build-, $(SERVICES))
build-%:
	docker build -t $*:dev -f docker/$*/DockerFile .

push: $(addprefix push-, $(SERVICES))
push-%:
	kind load docker-image $*:dev --name crypto-prediction-service

deploy: $(addprefix deploy-, $(SERVICES))
deploy-%: build-% push-%
	kubectl delete -f deployments/$(ENV)/$*/$*.yaml --ignore-not-found
	kubectl apply -f deployments/$(ENV)/$*/$*.yaml

lint:
	ruff check . --fix
