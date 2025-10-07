#!/bin/bash

# Load testing script using hey
# This script performs load testing on the frontend API

set -e

INGRESS_HOST="localhost"
INGRESS_PORT="8080"
BASE_URL="http://${INGRESS_HOST}:${INGRESS_PORT}"

echo "================================================"
echo "Load Testing Circuit Breaker API"
echo "================================================"
echo ""

# Check if hey is installed
if ! command -v hey &> /dev/null; then
    echo "Error: 'hey' is not installed."
    echo ""
    echo "Install hey:"
    echo "  macOS: brew install hey"
    echo "  Go: go install github.com/rakyll/hey@latest"
    echo ""
    exit 1
fi

# Generate JWT token
echo "Generating JWT token..."
TOKEN_RESPONSE=$(curl -s -X POST "${BASE_URL}/auth/token" \
    -H "Content-Type: application/json" \
    -d '{"username": "loadtest", "password": "password"}')

TOKEN=$(echo "$TOKEN_RESPONSE" | jq -r '.access_token')

if [ "$TOKEN" == "null" ] || [ -z "$TOKEN" ]; then
    echo "ERROR: Failed to get token!"
    exit 1
fi

echo "Token obtained successfully!"
echo ""

# Test 1: Low failure rate (0%)
echo "================================================"
echo "Test 1: Low failure rate (0%)"
echo "================================================"
echo "Sending 200 requests with 10 concurrent workers..."
echo ""
hey -n 200 -c 10 -m GET \
    -H "Authorization: Bearer ${TOKEN}" \
    "${BASE_URL}/api/frontend?fail_chance=0"

sleep 5

# Test 2: Medium failure rate (30%)
echo ""
echo "================================================"
echo "Test 2: Medium failure rate (30%)"
echo "================================================"
echo "Sending 200 requests with 10 concurrent workers..."
echo ""
hey -n 200 -c 10 -m GET \
    -H "Authorization: Bearer ${TOKEN}" \
    "${BASE_URL}/api/frontend?fail_chance=30"

sleep 5

# Test 3: High failure rate (70%) - Should trigger circuit breaker
echo ""
echo "================================================"
echo "Test 3: High failure rate (70%)"
echo "================================================"
echo "Sending 200 requests with 10 concurrent workers..."
echo "This should trigger the circuit breaker..."
echo ""
hey -n 200 -c 10 -m GET \
    -H "Authorization: Bearer ${TOKEN}" \
    "${BASE_URL}/api/frontend?fail_chance=70"

sleep 5

# Test 4: Sustained load
echo ""
echo "================================================"
echo "Test 4: Sustained load (30s duration)"
echo "================================================"
echo "Running sustained load test for 30 seconds..."
echo ""
hey -z 30s -c 5 -m GET \
    -H "Authorization: Bearer ${TOKEN}" \
    "${BASE_URL}/api/frontend?fail_chance=20"

# Check circuit breaker stats after load test
echo ""
echo "================================================"
echo "Circuit Breaker Statistics After Load Test"
echo "================================================"
echo ""
curl -s -X GET "${BASE_URL}/api/frontend/circuit-breaker-stats" \
    -H "Authorization: Bearer ${TOKEN}" | jq '.'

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

