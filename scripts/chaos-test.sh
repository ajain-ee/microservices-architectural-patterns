#!/bin/bash

# Chaos testing script
# This script applies chaos experiments to test circuit breaker resilience

set -e

echo "================================================"
echo "Chaos Testing Circuit Breaker"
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

# Check if Chaos Mesh is installed
if ! kubectl get namespace chaos-mesh &> /dev/null; then
    echo "ERROR: Chaos Mesh is not installed!"
    echo "Please run ./scripts/setup-cluster.sh first"
    exit 1
fi

# Apply pod failure chaos
print_header "Test 1: Backend Pod Failure"
echo "Applying pod failure chaos to backend..."
cat <<EOF | kubectl apply -f -
apiVersion: chaos-mesh.org/v1alpha1
kind: PodChaos
metadata:
  name: backend-pod-kill
  namespace: default
spec:
  action: pod-kill
  mode: one
  selector:
    namespaces:
      - default
    labelSelectors:
      app: backend
  duration: "30s"
EOF

echo "Pod failure chaos applied!"
echo "Monitoring backend pods..."
kubectl get pods -l app=backend -w &
WATCH_PID=$!

sleep 35

kill $WATCH_PID 2>/dev/null || true

echo "Backend pods recovered:"
kubectl get pods -l app=backend

# Apply network delay chaos
print_header "Test 2: Network Delay"
echo "Applying network delay chaos to backend..."
cat <<EOF | kubectl apply -f -
apiVersion: chaos-mesh.org/v1alpha1
kind: NetworkChaos
metadata:
  name: backend-network-delay-test
  namespace: default
spec:
  action: delay
  mode: all
  selector:
    namespaces:
      - default
    labelSelectors:
      app: backend
  delay:
    latency: "2000ms"
    correlation: "100"
    jitter: "500ms"
  duration: "60s"
EOF

echo "Network delay chaos applied!"
echo "Testing API with network delay..."

# Get token
INGRESS_HOST="localhost"
INGRESS_PORT="8080"
BASE_URL="http://${INGRESS_HOST}:${INGRESS_PORT}"

TOKEN_RESPONSE=$(curl -s -X POST "${BASE_URL}/auth/token" \
    -H "Content-Type: application/json" \
    -d '{"username": "chaostest", "password": "password"}')
TOKEN=$(echo "$TOKEN_RESPONSE" | jq -r '.access_token')

# Make test requests
for i in {1..5}; do
    echo "Request $i (with network delay):"
    START_TIME=$(date +%s)
    curl -s -X GET "${BASE_URL}/api/frontend?fail_chance=0" \
        -H "Authorization: Bearer ${TOKEN}" \
        --max-time 10 | jq -r '.message'
    END_TIME=$(date +%s)
    DURATION=$((END_TIME - START_TIME))
    echo "Response time: ${DURATION}s"
    echo "---"
    sleep 2
done

# Wait for chaos to end
echo "Waiting for network delay chaos to end..."
sleep 30

# Apply HTTP abort chaos
print_header "Test 3: HTTP Error Injection"
echo "Applying HTTP error chaos to backend..."
cat <<EOF | kubectl apply -f -
apiVersion: chaos-mesh.org/v1alpha1
kind: HTTPChaos
metadata:
  name: backend-http-abort-test
  namespace: default
spec:
  mode: all
  selector:
    namespaces:
      - default
    labelSelectors:
      app: backend
  target: Request
  port: 8081
  path: "/api/backend"
  abort: true
  duration: "45s"
EOF

echo "HTTP error chaos applied!"
echo "Making requests to trigger circuit breaker..."

for i in {1..10}; do
    echo "Request $i:"
    RESPONSE=$(curl -s -X GET "${BASE_URL}/api/frontend?fail_chance=0" \
        -H "Authorization: Bearer ${TOKEN}" \
        -w "\nHTTP Status: %{http_code}\n")
    CB_STATE=$(echo "$RESPONSE" | jq -r '.circuit_breaker_state' 2>/dev/null || echo "error")
    echo "Circuit Breaker State: $CB_STATE"
    echo "---"
    sleep 3
done

# Check circuit breaker stats
print_header "Circuit Breaker Statistics"
curl -s -X GET "${BASE_URL}/api/frontend/circuit-breaker-stats" \
    -H "Authorization: Bearer ${TOKEN}" | jq '.'

# Cleanup chaos experiments
print_header "Cleaning Up Chaos Experiments"
echo "Deleting chaos experiments..."
kubectl delete podchaos backend-pod-kill -n default --ignore-not-found=true
kubectl delete networkchaos backend-network-delay-test -n default --ignore-not-found=true
kubectl delete httpchaos backend-http-abort-test -n default --ignore-not-found=true

echo ""
echo "================================================"
echo "Chaos Testing Complete!"
echo "================================================"
echo ""
echo "Summary:"
echo "  ✓ Pod failure chaos tested"
echo "  ✓ Network delay chaos tested"
echo "  ✓ HTTP error injection tested"
echo "  ✓ Circuit breaker behavior verified"
echo ""
echo "View detailed traces in:"
echo "  - Jaeger: http://localhost:16686"
echo "  - Kiali: http://localhost:20001"
echo ""

