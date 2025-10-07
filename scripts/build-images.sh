#!/bin/bash

# Build and load Docker images into Kind cluster
# This script builds the frontend and backend images and loads them into Kind

set -e

# Get the directory where the script is located
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
# Get the project root directory (one level up from scripts/)
PROJECT_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"

# Change to project root directory
cd "$PROJECT_ROOT"

echo "Building Docker images..."
echo "Working directory: $PROJECT_ROOT"
echo ""

# Build backend image
echo "Building backend image..."
cd backend
docker build -t backend:latest .
cd ..

# Build frontend image
echo "Building frontend image..."
cd frontend
docker build -t frontend:latest .
cd ..

echo "Loading images into Kind cluster..."

# Workaround for Kind containerd snapshotter issue on Docker Desktop
# Manually load images into each node using ctr
echo "Saving backend image to tar..."
docker save backend:latest -o /tmp/backend.tar

echo "Saving frontend image to tar..."
docker save frontend:latest -o /tmp/frontend.tar

# Get all Kind cluster nodes
NODES=$(docker ps --filter "name=microservice-pattern-cluster" --format "{{.Names}}")

echo "Loading backend image into Kind nodes..."
for node in $NODES; do
  echo "  Loading backend:latest into $node..."
  docker exec $node mkdir -p /var/lib/images
  docker cp /tmp/backend.tar $node:/var/lib/images/backend.tar
  docker exec $node ctr -n k8s.io images import /var/lib/images/backend.tar
  docker exec $node rm /var/lib/images/backend.tar
done

echo "Loading frontend image into Kind nodes..."
for node in $NODES; do
  echo "  Loading frontend:latest into $node..."
  docker exec $node mkdir -p /var/lib/images
  docker cp /tmp/frontend.tar $node:/var/lib/images/frontend.tar
  docker exec $node ctr -n k8s.io images import /var/lib/images/frontend.tar
  docker exec $node rm /var/lib/images/frontend.tar
done

# Clean up temporary files
rm -f /tmp/backend.tar /tmp/frontend.tar

echo ""
echo "Images built and loaded successfully!"
echo ""
echo "To verify images in Kind cluster:"
echo "  docker exec -it microservice-pattern-cluster-control-plane crictl images | grep -E 'backend|frontend'"

