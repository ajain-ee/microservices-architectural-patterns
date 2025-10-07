#!/bin/bash

# Cleanup script to delete all resources (Helm edition)
# This script removes the Kind cluster, Helm releases, images, and local files

set -e

echo "================================================"
echo "Circuit Breaker Enterprise Cleanup (Helm Edition)"
echo "================================================"
echo ""

read -p "This will delete the Kind cluster, Helm releases, Docker images, and local files. Continue? (y/n): " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Cleanup cancelled."
    exit 0
fi

echo ""
echo "Starting cleanup..."
echo ""

# Uninstall Helm releases (if cluster exists)
if kind get clusters | grep -q "circuit-breaker-cluster"; then
    echo "1. Uninstalling Helm releases..."
    
    # Set kubeconfig to Kind cluster
    kubectl config use-context kind-circuit-breaker-cluster 2>/dev/null || true
    
    # Uninstall Chaos Mesh
    if helm list -n chaos-mesh | grep -q "chaos-mesh"; then
        echo "   Uninstalling Chaos Mesh..."
        helm uninstall chaos-mesh -n chaos-mesh --wait 2>/dev/null || true
    fi
    
    # Uninstall observability tools
    if helm list -n observability | grep -q "grafana"; then
        echo "   Uninstalling Grafana..."
        helm uninstall grafana -n observability --wait 2>/dev/null || true
    fi
    
    if helm list -n observability | grep -q "jaeger"; then
        echo "   Uninstalling Jaeger..."
        helm uninstall jaeger -n observability --wait 2>/dev/null || true
    fi
    
    if helm list -n observability | grep -q "prometheus"; then
        echo "   Uninstalling Prometheus..."
        helm uninstall prometheus -n observability --wait 2>/dev/null || true
    fi
    
    # Uninstall Kiali
    if helm list -n istio-system | grep -q "kiali-server"; then
        echo "   Uninstalling Kiali..."
        helm uninstall kiali-server -n istio-system --wait 2>/dev/null || true
    fi
    
    # Uninstall Istio
    if helm list -n istio-system | grep -q "istio-ingressgateway"; then
        echo "   Uninstalling Istio Ingress Gateway..."
        helm uninstall istio-ingressgateway -n istio-system --wait 2>/dev/null || true
    fi
    
    if helm list -n istio-system | grep -q "istiod"; then
        echo "   Uninstalling Istiod..."
        helm uninstall istiod -n istio-system --wait 2>/dev/null || true
    fi
    
    if helm list -n istio-system | grep -q "istio-base"; then
        echo "   Uninstalling Istio base..."
        helm uninstall istio-base -n istio-system --wait 2>/dev/null || true
    fi
    
    echo "   ✓ Helm releases uninstalled"
else
    echo "1. No Kind cluster found, skipping Helm cleanup"
fi

# Delete Kind cluster
echo ""
echo "2. Deleting Kind cluster..."
if kind get clusters | grep -q "circuit-breaker-cluster"; then
    kind delete cluster --name circuit-breaker-cluster
    echo "   ✓ Kind cluster deleted"
else
    echo "   ⓘ Kind cluster not found"
fi

# Delete Docker images
echo ""
echo "3. Deleting Docker images..."
if docker images | grep -q "backend"; then
    docker rmi backend:latest 2>/dev/null || echo "   ⓘ Backend image not found"
fi
if docker images | grep -q "frontend"; then
    docker rmi frontend:latest 2>/dev/null || echo "   ⓘ Frontend image not found"
fi
echo "   ✓ Docker images cleaned up"

# Clean up log files
echo ""
echo "4. Cleaning up log files..."
rm -f backend/*.log frontend/*.log 2>/dev/null || true
echo "   ✓ Log files removed"

# Clean up Python cache
echo ""
echo "5. Cleaning up Python cache..."
find . -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
find . -type d -name "*.egg-info" -exec rm -rf {} + 2>/dev/null || true
find . -type d -name ".pytest_cache" -exec rm -rf {} + 2>/dev/null || true
find . -type f -name "*.pyc" -delete 2>/dev/null || true
echo "   ✓ Python cache cleaned up"

# Clean up Istio download (not needed with Helm)
echo ""
echo "6. Cleaning up Istio downloads..."
if [ -d "istio-"* ]; then
    read -p "Delete downloaded Istio directory? (y/n): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        rm -rf istio-* 2>/dev/null || true
        echo "   ✓ Istio directory removed"
    else
        echo "   ⓘ Istio directory kept"
    fi
else
    echo "   ⓘ No Istio directories found"
fi

# Helm repositories cleanup option
echo ""
echo "7. Helm repositories..."
read -p "Remove Helm repositories? (y/n): " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    helm repo remove istio 2>/dev/null || true
    helm repo remove prometheus-community 2>/dev/null || true
    helm repo remove grafana 2>/dev/null || true
    helm repo remove jaegertracing 2>/dev/null || true
    helm repo remove chaos-mesh 2>/dev/null || true
    echo "   ✓ Helm repositories removed"
else
    echo "   ⓘ Helm repositories kept"
fi

echo ""
echo "================================================"
echo "Cleanup Complete!"
echo "================================================"
echo ""
echo "All resources have been cleaned up:"
echo "  ✓ Helm releases uninstalled"
echo "  ✓ Kind cluster deleted"
echo "  ✓ Docker images removed"
echo "  ✓ Log files cleaned"
echo "  ✓ Python cache removed"
echo ""
echo "To set up again, run: ./scripts/setup-cluster.sh"
echo ""
