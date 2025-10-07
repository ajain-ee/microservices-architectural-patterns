#!/bin/bash

# Deploy all application components to Kubernetes
# This script deploys databases, services, and Istio configurations

set -e

# Get the directory where the script is located
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
# Get the project root directory (one level up from scripts/)
PROJECT_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"

# Change to project root directory
cd "$PROJECT_ROOT"

echo "================================================"
echo "Deploying Applications"
echo "================================================"
echo ""
echo "Working directory: $PROJECT_ROOT"
echo ""

# Deploy secrets first
echo "Deploying secrets..."
kubectl apply -f k8s/secrets.yaml

# Deploy Redis
echo "Deploying Redis..."
kubectl apply -f k8s/redis.yaml

# Deploy PostgreSQL databases
echo "Deploying PostgreSQL databases..."
kubectl apply -f k8s/postgres-backend.yaml
kubectl apply -f k8s/postgres-frontend.yaml

# Wait for databases to be ready
echo "Waiting for databases to be ready..."
kubectl wait --for=condition=Ready pods -l app=postgres-backend --timeout=300s
kubectl wait --for=condition=Ready pods -l app=postgres-frontend --timeout=300s
kubectl wait --for=condition=Ready pods -l app=redis --timeout=300s

# Give databases extra time to initialize
echo "Waiting for databases to initialize..."
sleep 10

# Deploy backend service
echo "Deploying backend service..."
kubectl apply -f k8s/backend-deployment.yaml

# Wait for backend to be ready
echo "Waiting for backend service to be ready..."
kubectl wait --for=condition=Ready pods -l app=backend --timeout=300s

# Deploy frontend service
echo "Deploying frontend service..."
kubectl apply -f k8s/frontend-deployment.yaml

# Wait for frontend to be ready
echo "Waiting for frontend service to be ready..."
kubectl wait --for=condition=Ready pods -l app=frontend --timeout=300s

# Apply Istio configurations
echo "Applying Istio configurations..."
kubectl apply -f istio/gateway.yaml
kubectl apply -f istio/circuit-breaker.yaml
kubectl apply -f istio/mtls.yaml
kubectl apply -f istio/telemetry.yaml

# Apply custom Prometheus configuration if exists
if [ -f "observability/prometheus.yaml" ]; then
    echo "Applying Prometheus configuration..."
    kubectl apply -f observability/prometheus.yaml || true
fi

echo ""
echo "================================================"
echo "Deployment Complete!"
echo "================================================"
echo ""
echo "Application Status:"
kubectl get pods -n default
echo ""
echo "Services:"
kubectl get svc -n default
echo ""
echo "Istio Gateway:"
kubectl get gateway -n default
echo ""
echo "To access the application:"
echo "  Frontend API: http://localhost:8080/api/frontend"
echo "  Auth endpoint: http://localhost:8080/auth/token"
echo ""
echo "To view logs:"
echo "  Backend: kubectl logs -l app=backend -f"
echo "  Frontend: kubectl logs -l app=frontend -f"
echo ""
echo "To access dashboards, run: ./scripts/port-forward.sh"
echo ""

