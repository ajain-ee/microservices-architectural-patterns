#!/bin/bash

# Load testing script using K6
# This script performs load testing on the frontend API

set -e

INGRESS_HOST="localhost"
INGRESS_PORT="8080"
BASE_URL="http://${INGRESS_HOST}:${INGRESS_PORT}"

echo "================================================"
echo "Load Testing Circuit Breaker API with K6"
echo "================================================"
echo ""

# Check if k6 is installed
if ! command -v k6 &> /dev/null; then
    echo "Error: 'k6' is not installed."
    echo ""
    echo "Install K6:"
    echo "  macOS: brew install k6"
    echo "  Linux: https://k6.io/docs/getting-started/installation/"
    echo "  Windows: https://k6.io/docs/getting-started/installation/"
    echo ""
    exit 1
fi

# Get script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
K6_SCRIPT="${SCRIPT_DIR}/load-test.js"

if [ ! -f "$K6_SCRIPT" ]; then
    echo "Error: K6 script not found at $K6_SCRIPT"
    exit 1
fi

echo "Using K6 script: $K6_SCRIPT"
echo ""

# Check if port forwarding is needed
if ! curl -s http://localhost:8080/health > /dev/null 2>&1; then
    echo "Setting up port forwarding to Istio ingress gateway..."
    kubectl port-forward -n istio-system svc/istio-ingressgateway 8080:80 &
    PORT_FORWARD_PID=$!
    sleep 3
    
    # Check if port forwarding is working
    if ! curl -s http://localhost:8080/health > /dev/null 2>&1; then
        echo "ERROR: Failed to set up port forwarding. Make sure the cluster is running."
        kill $PORT_FORWARD_PID 2>/dev/null
        exit 1
    fi
    echo "Port forwarding established (PID: $PORT_FORWARD_PID)"
    echo ""
else
    echo "API is already accessible on localhost:8080"
    echo ""
fi

# Test 1: Low failure rate (0%)
echo "================================================"
echo "Test 1: Low failure rate (0%)"
echo "================================================"
echo "Running K6 load test with 0% failure rate..."
echo ""
k6 run --env BASE_URL="${BASE_URL}" --env FAIL_CHANCE="0" \
    --stage "30s:10,5s:0" \
    "$K6_SCRIPT"

sleep 5

# Test 2: Medium failure rate (30%)
echo ""
echo "================================================"
echo "Test 2: Medium failure rate (30%)"
echo "================================================"
echo "Running K6 load test with 30% failure rate..."
echo ""
k6 run --env BASE_URL="${BASE_URL}" --env FAIL_CHANCE="30" \
    --stage "30s:10,5s:0" \
    "$K6_SCRIPT"

sleep 5

# Test 3: High failure rate (70%) - Should trigger circuit breaker
echo ""
echo "================================================"
echo "Test 3: High failure rate (70%)"
echo "================================================"
echo "Running K6 load test with 70% failure rate..."
echo "This should trigger the circuit breaker..."
echo ""
k6 run --env BASE_URL="${BASE_URL}" --env FAIL_CHANCE="70" \
    --stage "30s:10,5s:0" \
    "$K6_SCRIPT"

sleep 5

# Test 4: Sustained load
echo ""
echo "================================================"
echo "Test 4: Sustained load (30s duration)"
echo "================================================"
echo "Running sustained K6 load test for 30 seconds..."
echo ""
k6 run --env BASE_URL="${BASE_URL}" --env FAIL_CHANCE="20" \
    --stage "30s:5" \
    "$K6_SCRIPT"

# Cleanup port forwarding if we started it
if [ ! -z "$PORT_FORWARD_PID" ]; then
    echo ""
    echo "Cleaning up port forwarding (PID: $PORT_FORWARD_PID)..."
    kill $PORT_FORWARD_PID 2>/dev/null
fi

echo ""
echo "================================================"
echo "Load Testing Complete!"
echo "================================================"
echo ""
echo "Check the following for detailed metrics:"
echo "  - Grafana: http://localhost:3000"
echo "  - Prometheus: http://localhost:9090"
echo "  - Jaeger: http://localhost:16686"
echo "  - Kiali: http://localhost:20001"
echo ""

