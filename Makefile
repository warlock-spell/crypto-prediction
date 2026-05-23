dev:
	uv run services/trades/src/trades/main.py

build:
	docker build -t trades:dev -f docker/trades/DockerFile .

push:
	kind load docker-image trades:dev --name crypto-prediction-service

deploy: build push
	kubectl delete -f deployments/dev/trades/trades.yaml --ignore-not-found
	kubectl apply -f deployments/dev/trades/trades.yaml

lint:
	ruff check . --fix