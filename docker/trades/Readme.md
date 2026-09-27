# Steps

- [] Build a docker image for our `trades` service.
- [] Deploy this image to our dev kubernetes cluster.
    - [] Push this image to the docker registry (for now local registry inside kind)
    - [] Write deployment.yaml file -> Kubernetes file
    - [] Trigger the deployment with `kubectl apply -f ...` (manual deployment for now)

## Commands to use

- Check running pods `kubectl get nodes -A`
- Check all running clusters `kind get clusters`
- Load the build image (use Make build first to build it) `kind load docker-image <service_docker_image_name>:<version> --name <cluster_name>`
- Once local deployment is done `kubectl get deployments -A`
- Post deployment if you would like to get in the deployment, `kubectl exec -it -n crypto-prediction <name_of_pod> -- /bin/bash`
- Debug tip: if container keeps crashing post deploying, use `CMD ["/bin/bash", "-c", "sleep 99999"]`
- Post deployment, inside k9s pods view, press `l` to see the pod logs. (you can use `:pods` to get to the pods view)

## Makefile

```
dev:
	uv run services/trades/src/trades/main.py

build:
	docker build -t trades:dev -f docker/trades/DockerFile .

push:
	kind load docker-image trades:dev --name crypto-prediction-service

deploy: build push
	kubectl apply -f deployments/dev/trades/trades.yaml
```