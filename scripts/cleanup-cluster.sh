#!/bin/bash

# Cleanup script for microservice-pattern-cluster
# This script removes the Kind cluster and all associated resources

set -e  # Exit on error

# Get the directory where the script is located
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
# Get the project root directory (one level up from scripts/)
PROJECT_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"

# Change to project root directory
cd "$PROJECT_ROOT"

echo "================================================"
echo "Microservice Pattern Cluster Cleanup"
echo "================================================"
echo ""

# Check if Kind cluster exists
if kind get clusters | grep -q "microservice-pattern-cluster"; then
    echo "Found Kind cluster 'microservice-pattern-cluster'."
    echo "This will delete the entire cluster and all its resources."
    echo ""
    read -p "Are you sure you want to delete the cluster? (y/n): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        echo "Deleting Kind cluster..."
        kind delete cluster --name microservice-pattern-cluster
        echo "Cluster deleted successfully!"
    else
        echo "Cluster deletion cancelled."
        exit 0
    fi
else
    echo "No Kind cluster 'microservice-pattern-cluster' found."
    echo "Nothing to clean up."
fi

echo ""
echo "================================================"
echo "Cleanup Complete!"
echo "================================================"
echo ""
echo "To recreate the cluster, run:"
echo "  ./scripts/setup-cluster.sh"
echo ""
