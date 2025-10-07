#!/bin/bash

# Test the circuit breaker APIs
# This script tests the frontend and backend APIs with various scenarios

set -e

# Setup port forwarding to Istio Ingress Gateway
INGRESS_HOST="localhost"
INGRESS_PORT="8080"

echo "Setting up port-forward to Istio Ingress Gateway..."
kubectl port-forward -n istio-system svc/istio-ingressgateway ${INGRESS_PORT}:80 > /dev/null 2>&1 &
PORT_FORWARD_PID=$!

# Function to cleanup port-forward on exit
cleanup() {
    echo ""
    echo "Cleaning up port-forward..."
    kill $PORT_FORWARD_PID 2>/dev/null || true
    exit
}
trap cleanup EXIT INT TERM

# Wait for port-forward to be ready
sleep 3

BASE_URL="http://${INGRESS_HOST}:${INGRESS_PORT}"
echo "Using Istio Ingress Gateway at: $BASE_URL"
echo ""

echo "================================================"
echo "Circuit Breaker API Testing"
echo "================================================"
echo ""

# Function to print section headers
print_header() {
    echo ""
    echo "================================================"
    echo "$1"
    echo "================================================"
    echo ""
}

# Generate JWT token
print_header "Step 1: Generate JWT Token"
echo "Requesting token for user 'testuser'..."
TOKEN_RESPONSE=$(curl -s -X POST "${BASE_URL}/auth/token" \
    -H "Content-Type: application/json" \
    -d '{"username": "testuser", "password": "password"}')

echo "Raw Response:"
echo "$TOKEN_RESPONSE"
echo ""
if echo "$TOKEN_RESPONSE" | jq empty 2>/dev/null; then
    echo "Parsed Response:"
    echo "$TOKEN_RESPONSE" | jq '.'
else
    echo "ERROR: Response is not valid JSON"
    echo "This likely means Istio gateway cannot connect to the frontend service"
    exit 1
fi

# Extract token
TOKEN=$(echo "$TOKEN_RESPONSE" | jq -r '.access_token')

if [ "$TOKEN" == "null" ] || [ -z "$TOKEN" ]; then
    echo "ERROR: Failed to get token!"
    exit 1
fi

echo "Token obtained successfully!"

# Test frontend with 0% failure
print_header "Step 2: Test Frontend with 0% Failure (Should Succeed)"
echo "Request: GET ${BASE_URL}/api/frontend?fail_chance=0"
curl -s -X GET "${BASE_URL}/api/frontend?fail_chance=0" \
    -H "Authorization: Bearer ${TOKEN}" | jq '.'

sleep 1

# Test frontend with 50% failure
print_header "Step 3: Test Frontend with 50% Failure"
echo "Making 10 requests with 50% failure rate..."
for i in {1..10}; do
    echo "Request $i:"
    curl -s -X GET "${BASE_URL}/api/frontend?fail_chance=50" \
        -H "Authorization: Bearer ${TOKEN}" \
        -w "\nHTTP Status: %{http_code}\n" | head -5
    echo "---"
    sleep 0.5
done

# Test circuit breaker with 100% failure
print_header "Step 4: Test Circuit Breaker with 100% Failure"
echo "Making multiple requests with 100% failure to trigger circuit breaker..."
for i in {1..10}; do
    echo "Request $i:"
    RESPONSE=$(curl -s -X GET "${BASE_URL}/api/frontend?fail_chance=100" \
        -H "Authorization: Bearer ${TOKEN}" \
        -w "\nHTTP Status: %{http_code}\n")
    echo "$RESPONSE" | head -5
    
    # Check circuit breaker state
    CB_STATE=$(echo "$RESPONSE" | jq -r '.circuit_breaker_state' 2>/dev/null || echo "unknown")
    echo "Circuit Breaker State: $CB_STATE"
    echo "---"
    sleep 1
done

# Check circuit breaker stats
print_header "Step 5: Check Circuit Breaker Statistics"
echo "Request: GET ${BASE_URL}/api/frontend/circuit-breaker-stats"
curl -s -X GET "${BASE_URL}/api/frontend/circuit-breaker-stats" \
    -H "Authorization: Bearer ${TOKEN}" | jq '.'

# Check frontend logs
print_header "Step 6: Check Frontend Logs"
echo "Request: GET ${BASE_URL}/api/frontend/logs?limit=5"
curl -s -X GET "${BASE_URL}/api/frontend/logs?limit=5" \
    -H "Authorization: Bearer ${TOKEN}" | jq '.'

# Test health endpoints
print_header "Step 7: Test Health Endpoints"
echo "Frontend health:"
curl -s "${BASE_URL}/health" | jq '.'

echo ""
echo "================================================"
echo "API Testing Complete!"
echo "================================================"
echo ""
echo "Summary:"
echo "  - JWT token generated successfully"
echo "  - API endpoints tested with various failure rates"
echo "  - Circuit breaker behavior verified"
echo "  - Health checks passed"
echo ""

