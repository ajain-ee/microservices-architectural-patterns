#!/bin/bash

# Install observability stack using custom Helm values
# This script installs Prometheus, Grafana, Jaeger, and Kiali with custom configurations

set -e

echo "================================================"
echo "Installing Observability Stack with Custom Values"
echo "================================================"
echo ""

# Ensure we're in the right directory
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$SCRIPT_DIR/.."

# Create observability namespace
echo "Creating observability namespace..."
kubectl create namespace observability --dry-run=client -o yaml | kubectl apply -f -

# Add Helm repositories
echo "Adding Helm repositories..."
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo add jaegertracing https://jaegertracing.github.io/helm-charts
helm repo update

# Install Prometheus with custom values
echo ""
echo "Installing Prometheus with custom values..."
helm upgrade --install prometheus prometheus-community/prometheus \
  -n observability \
  -f helm/values-prometheus.yaml \
  --wait

# Install Grafana with custom values
echo ""
echo "Installing Grafana with custom values..."
helm upgrade --install grafana grafana/grafana \
  -n observability \
  -f helm/values-grafana.yaml \
  --wait

# Install Jaeger with custom values
echo ""
echo "Installing Jaeger with custom values..."
helm upgrade --install jaeger jaegertracing/jaeger \
  -n observability \
  -f helm/values-jaeger.yaml \
  --wait

# Install Kiali with custom values
echo ""
echo "Installing Kiali with custom values..."
helm upgrade --install kiali-server kiali/kiali-server \
  -n istio-system \
  --repo https://kiali.org/helm-charts \
  -f helm/values-kiali.yaml \
  --wait

echo ""
echo "================================================"
echo "Observability Stack Installed!"
echo "================================================"
echo ""
echo "Installed components:"
echo "  ✓ Prometheus (with Istio scrape configs)"
echo "  ✓ Grafana (with Istio dashboards)"
echo "  ✓ Jaeger (all-in-one)"
echo "  ✓ Kiali (with integrations)"
echo ""
echo "Access dashboards:"
echo "  Run: ./scripts/port-forward.sh"
echo ""

