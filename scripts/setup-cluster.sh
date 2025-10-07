#!/bin/bash

# Setup Kind cluster with Istio and all required components using Helm
# This script creates the Kind cluster and installs all dependencies via Helm
# 
# This script is idempotent - safe to run multiple times
# Use 'helm upgrade --install' for all installations to handle re-runs

set -e  # Exit on error (but handle errors gracefully with || true where needed)

# Get the directory where the script is located
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
# Get the project root directory (one level up from scripts/)
PROJECT_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"

# Change to project root directory
cd "$PROJECT_ROOT"

ISTIO_VERSION="1.27.1"
CHAOS_MESH_VERSION="2.6.3"

echo "================================================"
echo "Microservices Enterprise Setup"
echo "================================================"
echo ""
echo "Project root: $PROJECT_ROOT"
echo ""

# Check if Helm is installed
if ! command -v helm &> /dev/null; then
    echo "Error: Helm is not installed."
    echo "Installing Helm..."
    curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
fi

echo "Helm version: $(helm version --short)"
echo ""

# Add required Helm repositories
echo "Adding required Helm repositories..."
helm repo add istio https://istio-release.storage.googleapis.com/charts
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo add jaegertracing https://jaegertracing.github.io/helm-charts
helm repo add kiali https://kiali.org/helm-charts
helm repo add chaos-mesh https://charts.chaos-mesh.org

echo "Updating required Helm repositories..."
helm repo update istio prometheus-community grafana jaegertracing kiali chaos-mesh
echo ""

# Check if Kind cluster exists, if not create it
if ! kind get clusters | grep -q "microservice-pattern-cluster"; then
    echo "Creating Kind cluster..."
    kind create cluster --config kind-config.yaml
    echo "Cluster created successfully!"
else
    echo "Kind cluster 'microservice-pattern-cluster' already exists."
    echo "Using existing cluster."
fi

# Wait for cluster to be ready
echo "Waiting for cluster to be ready..."
kubectl wait --for=condition=Ready nodes --all --timeout=300s

echo ""
echo "================================================"
echo "Installing Istio ${ISTIO_VERSION} via Helm..."
echo "================================================"
echo ""

# Installing Istio components...

# Create istio-system namespace
echo "Creating istio-system namespace..."
kubectl create namespace istio-system --dry-run=client -o yaml | kubectl apply -f -

# Install Istio base chart (CRDs)
echo "Installing Istio base (CRDs)..."
helm upgrade --install istio-base istio/base \
  -n istio-system \
  --version ${ISTIO_VERSION} \
  --wait \
  --timeout 10m

# Install Istiod (control plane)
echo "Installing Istiod (control plane)..."
helm upgrade --install istiod istio/istiod \
  -n istio-system \
  --version ${ISTIO_VERSION} \
  --set telemetry.enabled=true \
  --set global.tracer.zipkin.address=jaeger-collector.observability:9411 \
  --wait \
  --timeout 10m

# Install Istio Ingress Gateway
echo "Installing Istio Ingress Gateway..."
helm upgrade --install istio-ingressgateway istio/gateway \
  -n istio-system \
  --version ${ISTIO_VERSION} \
  --set service.type=NodePort \
  --wait \
  --timeout 10m

# Enable automatic sidecar injection for default namespace
echo "Enabling automatic sidecar injection in default namespace..."
kubectl label namespace default istio-injection=enabled --overwrite

# Wait for Istio to be ready
echo "Waiting for Istio components to be ready..."
kubectl wait --for=condition=Ready pods -n istio-system --all --timeout=300s

echo ""
echo "================================================"
echo "Installing Observability Stack via Helm..."
echo "================================================"
echo ""

# Create observability namespace
echo "Creating observability namespace..."
kubectl create namespace observability --dry-run=client -o yaml | kubectl apply -f -

# Installing Prometheus...

# Install Prometheus
echo "Installing Prometheus..."
helm upgrade --install prometheus prometheus-community/prometheus \
  -n observability \
  --set alertmanager.enabled=false \
  --set prometheus-node-exporter.enabled=true \
  --set prometheus-pushgateway.enabled=false \
  --set server.service.type=ClusterIP \
  --set server.persistentVolume.enabled=false \
  --wait \
  --timeout 10m

# Installing Grafana...

# Install Grafana
echo "Installing Grafana..."
helm upgrade --install grafana grafana/grafana \
  -n observability \
  --set adminPassword=admin \
  --set service.type=ClusterIP \
  --set persistence.enabled=false \
  --set datasources."datasources\.yaml".apiVersion=1 \
  --set datasources."datasources\.yaml".datasources[0].name=Prometheus \
  --set datasources."datasources\.yaml".datasources[0].type=prometheus \
  --set datasources."datasources\.yaml".datasources[0].url=http://prometheus-server \
  --set datasources."datasources\.yaml".datasources[0].access=proxy \
  --set datasources."datasources\.yaml".datasources[0].isDefault=true \
  --wait \
  --timeout 10m

# Installing Jaeger...

# Install Jaeger (all-in-one for simplicity)
echo "Installing Jaeger..."
helm upgrade --install jaeger jaegertracing/jaeger \
  -n observability \
  --set provisionDataStore.cassandra=false \
  --set allInOne.enabled=true \
  --set storage.type=memory \
  --set agent.enabled=false \
  --set collector.enabled=false \
  --set query.enabled=false \
  --wait \
  --timeout 10m

# Installing Kiali...

# Install Kiali
echo "Installing Kiali..."
helm upgrade --install kiali-server kiali/kiali-server \
  -n istio-system \
  --set auth.strategy=anonymous \
  --set deployment.service_type=ClusterIP \
  --set external_services.prometheus.url=http://prometheus-server.observability:80 \
  --set external_services.tracing.enabled=true \
  --set external_services.tracing.in_cluster_url=http://jaeger-query.observability:16686 \
  --set external_services.tracing.use_grpc=false \
  --set external_services.grafana.enabled=true \
  --set external_services.grafana.in_cluster_url=http://grafana.observability:80 \
  --wait \
  --timeout 10m

# Wait for observability tools to be ready
echo "Waiting for observability tools to be ready..."
kubectl wait --for=condition=Ready pods -n observability -l app.kubernetes.io/name=prometheus --timeout=300s || true
kubectl wait --for=condition=Ready pods -n observability -l app.kubernetes.io/name=grafana --timeout=300s || true
kubectl wait --for=condition=Ready pods -n observability -l app.kubernetes.io/name=jaeger --timeout=300s || true
kubectl wait --for=condition=Ready pods -n istio-system -l app=kiali --timeout=300s || true

echo ""
echo "================================================"
echo "Installing Chaos Mesh ${CHAOS_MESH_VERSION} via Helm..."
echo "================================================"
echo ""

# Installing Chaos Mesh...

# Create chaos-mesh namespace
kubectl create namespace chaos-mesh --dry-run=client -o yaml | kubectl apply -f -

# Install Chaos Mesh
echo "Installing Chaos Mesh..."
helm upgrade --install chaos-mesh chaos-mesh/chaos-mesh \
  -n chaos-mesh \
  --version ${CHAOS_MESH_VERSION} \
  --set chaosDaemon.runtime=containerd \
  --set chaosDaemon.socketPath=/run/containerd/containerd.sock \
  --set dashboard.create=true \
  --set dashboard.securityMode=false \
  --wait \
  --timeout 10m

# Wait for Chaos Mesh to be ready
echo "Waiting for Chaos Mesh to be ready..."
kubectl wait --for=condition=Ready pods -n chaos-mesh -l app.kubernetes.io/name=chaos-mesh --timeout=300s || true

echo ""
echo "================================================"
echo "Configuring Istio to use Jaeger..."
echo "================================================"
echo ""

# Apply Istio telemetry configuration to use Jaeger
cat <<EOF | kubectl apply -f -
apiVersion: telemetry.istio.io/v1alpha1
kind: Telemetry
metadata:
  name: mesh-default
  namespace: istio-system
spec:
  tracing:
    - providers:
        - name: jaeger
      randomSamplingPercentage: 100.0
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: istio
  namespace: istio-system
data:
  mesh: |
    defaultConfig:
      tracing:
        zipkin:
          address: jaeger-collector.observability:9411
        sampling: 100.0
    extensionProviders:
    - name: jaeger
      zipkin:
        service: jaeger-collector.observability
        port: 9411
EOF

# Restart Istiod to pick up the new configuration
echo "Restarting Istiod to apply telemetry configuration..."
kubectl rollout restart deployment/istiod -n istio-system
kubectl rollout status deployment/istiod -n istio-system --timeout=300s

echo ""
echo "================================================"
echo "Cluster Setup Complete!"
echo "================================================"
echo ""
echo "Installed Components:"
echo "  ✓ Kind cluster: microservice-pattern-cluster"
echo "  ✓ Istio ${ISTIO_VERSION} (via Helm)"
echo "  ✓ Prometheus (via Helm)"
echo "  ✓ Grafana (via Helm, admin/admin)"
echo "  ✓ Jaeger (via Helm)"
echo "  ✓ Kiali (via Helm)"
echo "  ✓ Chaos Mesh ${CHAOS_MESH_VERSION} (via Helm)"
echo ""
echo "Verify installations:"
echo "  helm list -n istio-system"
echo "  helm list -n observability"
echo "  helm list -n chaos-mesh"
echo ""
echo "Next steps:"
echo "  1. Build and load Docker images: ./scripts/build-images.sh"
echo "  2. Deploy applications: ./scripts/deploy-apps.sh"
echo "  3. Access dashboards: ./scripts/port-forward.sh"
echo ""
echo "To clean up the cluster:"
echo "  ./scripts/cleanup-cluster.sh"
echo ""
