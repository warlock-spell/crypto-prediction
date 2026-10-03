#!/bin/bash
# Steps:

# 1. Delete the cluster (if it exists, otherwise it will fail)
echo "Deleting the cluster..."
kind delete cluster --name crypto-prediction-service

# 2. Delete the docker network (if it exists, otherwise it will fail)
echo "Deleting the docker network..."
docker network rm crypto-prediction-service-network

# 3. Create the docker network
echo "Creating the docker network..."
docker network create --subnet 172.100.0.0/16 crypto-prediction-service-network

# 4. Create the cluster
echo "Creating the cluster..."
KIND_EXPERIMENTAL_DOCKER_NETWORK=crypto-prediction-service-network kind create cluster --config ./kind-with-portmapping.yaml

# 5. Install Kafka
echo "Installing kafka..."
chmod +x ./install_kafka.sh
./install_kafka.sh

# 6. Install Kafka UI
echo "Installing kafka UI..."
chmod +x ./install_kafka_ui.sh
./install_kafka_ui.sh

# 7. Install RisingWave
echo "Installing RisingWave..."
chmod 755 ./install_risingwave.sh
./install_risingwave.sh

# 8. Install Grafana
echo "Installing Grafana..."
chmod +x ./install_grafana.sh
./install_grafana.sh

# 9. Install Grafana dashboards
echo "Installing Grafana dashboards..."
chmod +x ./install_dashboards.sh
./install_dashboards.sh

# 10. Install MLflow (after RisingWave, whose Postgres and MinIO it uses)
echo "Installing MLflow..."
chmod +x ./install_mlflow.sh
./install_mlflow.sh
