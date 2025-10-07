#!/bin/bash

# Port-forward observability dashboards (Helm edition)
# This script creates port forwards to access Grafana, Jaeger, Kiali, and Chaos Mesh dashboards

echo "================================================"
echo "Setting up port forwards for dashboards"
echo "================================================"
echo ""
echo "This script will create port forwards for:"
echo "  - Grafana:    http://localhost:3000"
echo "  - Jaeger:     http://localhost:16686"
echo "  - Kiali:      http://localhost:20001"
echo "  - Prometheus: http://localhost:9090"
echo "  - Chaos Mesh: http://localhost:2333"
echo ""
echo "Press Ctrl+C to stop all port forwards"
echo ""

# Function to cleanup on exit
cleanup() {
    echo ""
    echo "Stopping all port forwards..."
    kill $(jobs -p) 2>/dev/null
    exit 0
}

trap cleanup SIGINT SIGTERM

# Port forward Grafana (from observability namespace)
echo "Starting Grafana port forward..."
kubectl port-forward -n observability svc/grafana 3000:80 > /dev/null 2>&1 &

# Port forward Jaeger (from observability namespace)
echo "Starting Jaeger port forward..."
kubectl port-forward -n observability svc/jaeger-query 16686:16686 > /dev/null 2>&1 &

# Port forward Kiali (from istio-system namespace)
echo "Starting Kiali port forward..."
kubectl port-forward -n istio-system svc/kiali 20001:20001 > /dev/null 2>&1 &

# Port forward Prometheus (from observability namespace)
echo "Starting Prometheus port forward..."
kubectl port-forward -n observability svc/prometheus-server 9090:80 > /dev/null 2>&1 &

# Port forward Chaos Mesh dashboard
echo "Starting Chaos Mesh Dashboard port forward..."
kubectl port-forward -n chaos-mesh svc/chaos-dashboard 2333:2333 > /dev/null 2>&1 &

# Give port forwards time to establish
sleep 3

echo ""
echo "================================================"
echo "Port forwards active!"
echo "================================================"
echo ""
echo "Access dashboards at:"
echo "  - Grafana:    http://localhost:3000 (admin/admin)"
echo "  - Jaeger:     http://localhost:16686"
echo "  - Kiali:      http://localhost:20001"
echo "  - Prometheus: http://localhost:9090"
echo "  - Chaos Mesh: http://localhost:2333"
echo ""
echo "Grafana Datasources (pre-configured):"
echo "  - Prometheus: http://prometheus-server.observability:80"
echo ""
echo "Import Istio dashboards in Grafana:"
echo "  - Dashboard ID 7639 (Istio Mesh)"
echo "  - Dashboard ID 7636 (Istio Service)"
echo "  - Dashboard ID 7630 (Istio Workload)"
echo ""
echo "Press Ctrl+C to stop"
echo ""

# Wait indefinitely
wait
