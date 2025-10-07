# Quick Start Guide

Get the circuit breaker microservices up and running in 15 minutes!

## Prerequisites Check

```bash
# Check if all tools are installed
command -v docker && echo "✓ Docker installed" || echo "✗ Docker missing"
command -v kind && echo "✓ Kind installed" || echo "✗ Kind missing"
command -v kubectl && echo "✓ kubectl installed" || echo "✗ kubectl missing"
command -v helm && echo "✓ Helm installed" || echo "✗ Helm missing"
command -v jq && echo "✓ jq installed" || echo "✗ jq missing"
```

**Install missing tools:**

```bash
# macOS
brew install kind kubectl helm jq hey

# Linux (Ubuntu/Debian)
# Install Docker first, then:
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.20.0/kind-linux-amd64
chmod +x ./kind
sudo mv ./kind /usr/local/bin/kind

curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x kubectl
sudo mv kubectl /usr/local/bin/

curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

sudo apt-get install jq
```

## Step-by-Step Setup

### Step 1: Navigate to Project Directory

```bash
cd /Users/anujjain/workspace/learning/circuit-breaker-enterprise
```

**Important:** Always run scripts from the project root directory!

### Step 2: Setup Cluster (10-15 minutes)

```bash
./scripts/setup-cluster.sh
```

**What happens:**
- ✅ Creates Kind cluster with 3 nodes
- ✅ Installs Istio 1.23.2 via Helm
- ✅ Installs Prometheus, Grafana, Jaeger, Kiali via Helm
- ✅ Installs Chaos Mesh via Helm
- ✅ Configures all integrations

**Verify installation:**
```bash
# Check cluster
kubectl get nodes

# Check Helm releases
helm list -A

# Expected output:
# NAME                  NAMESPACE       STATUS      CHART
# chaos-mesh            chaos-mesh      deployed    chaos-mesh-2.6.3
# grafana               observability   deployed    grafana-...
# istio-base            istio-system    deployed    base-1.23.2
# istio-ingressgateway  istio-system    deployed    gateway-1.23.2
# istiod                istio-system    deployed    istiod-1.23.2
# jaeger                observability   deployed    jaeger-...
# kiali-server          istio-system    deployed    kiali-server-...
# prometheus            observability   deployed    prometheus-...
```

### Step 3: Build Docker Images (3-5 minutes)

```bash
./scripts/build-images.sh
```

**What happens:**
- ✅ Builds backend:latest image
- ✅ Builds frontend:latest image
- ✅ Loads both images into Kind cluster

**Verify images:**
```bash
# Check images in Kind
docker exec -it circuit-breaker-cluster-control-plane crictl images | grep -E 'backend|frontend'
```

### Step 4: Deploy Applications (2-3 minutes)

```bash
./scripts/deploy-apps.sh
```

**What happens:**
- ✅ Deploys PostgreSQL databases
- ✅ Deploys Redis
- ✅ Deploys backend service (2 replicas)
- ✅ Deploys frontend service (2 replicas)
- ✅ Applies Istio configurations

**Verify deployment:**
```bash
# Check all pods
kubectl get pods

# Expected output (all Running):
# NAME                                    READY   STATUS    RESTARTS   AGE
# backend-deployment-xxx-xxx              2/2     Running   0          1m
# backend-deployment-xxx-xxx              2/2     Running   0          1m
# frontend-deployment-xxx-xxx             2/2     Running   0          1m
# frontend-deployment-xxx-xxx             2/2     Running   0          1m
# postgres-backend-xxx-xxx                1/1     Running   0          2m
# postgres-frontend-xxx-xxx               1/1     Running   0          2m
# redis-xxx-xxx                           1/1     Running   0          2m

# Check services
kubectl get svc

# Check Istio configuration
kubectl get gateway,virtualservice,destinationrule
```

### Step 5: Access Dashboards (Optional but Recommended)

Open a **new terminal window** and run:

```bash
cd /Users/anujjain/workspace/learning/circuit-breaker-enterprise
./scripts/port-forward.sh
```

**Dashboards available:**
- 🎨 **Grafana**: http://localhost:3000 (admin/admin)
  - Pre-loaded with 5 Istio dashboards!
- 🔍 **Jaeger**: http://localhost:16686
  - View distributed traces
- 🗺️ **Kiali**: http://localhost:20001
  - Service mesh visualization
- 📊 **Prometheus**: http://localhost:9090
  - Metrics and queries
- 💥 **Chaos Mesh**: http://localhost:2333
  - Chaos experiments

**Keep this terminal open** to maintain port forwards.

### Step 6: Test the Circuit Breaker

In your original terminal:

```bash
./scripts/test-apis.sh
```

**What happens:**
1. ✅ Generates JWT token
2. ✅ Tests API with 0% failure (success)
3. ✅ Tests API with 50% failure (mixed)
4. ✅ Tests API with 100% failure (triggers circuit breaker)
5. ✅ Shows circuit breaker statistics

**Manual testing:**

```bash
# 1. Get JWT token
TOKEN_RESPONSE=$(curl -s -X POST http://localhost:8080/auth/token \
  -H "Content-Type: application/json" \
  -d '{"username": "demo", "password": "demo"}')

echo $TOKEN_RESPONSE | jq '.'

# Extract token
TOKEN=$(echo $TOKEN_RESPONSE | jq -r '.access_token')

# 2. Test successful request
curl -X GET "http://localhost:8080/api/frontend?fail_chance=0" \
  -H "Authorization: Bearer ${TOKEN}" | jq '.'

# 3. Trigger circuit breaker (run this 10 times)
for i in {1..10}; do
  echo "Request $i:"
  curl -s -X GET "http://localhost:8080/api/frontend?fail_chance=100" \
    -H "Authorization: Bearer ${TOKEN}" | jq -r '.message, .circuit_breaker_state'
  echo "---"
  sleep 1
done

# 4. Check circuit breaker stats
curl -X GET "http://localhost:8080/api/frontend/circuit-breaker-stats" \
  -H "Authorization: Bearer ${TOKEN}" | jq '.'
```

## Common Issues & Solutions

### Issue: "kind-config.yaml: no such file or directory"

**Solution:** Make sure you're in the project root directory:
```bash
cd /Users/anujjain/workspace/learning/circuit-breaker-enterprise
ls -la kind-config.yaml  # Should exist
./scripts/setup-cluster.sh
```

### Issue: "Helm not found"

**Solution:** Install Helm:
```bash
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
```

### Issue: Pods stuck in "Pending" or "ContainerCreating"

**Solution:** Check pod status:
```bash
kubectl get pods
kubectl describe pod <pod-name>

# Common fix: Wait longer, check node resources
kubectl top nodes
```

### Issue: "Connection refused" when accessing dashboards

**Solution:** Ensure port-forward script is running:
```bash
# In a new terminal
./scripts/port-forward.sh

# Verify port forwards are active
lsof -i :3000  # Grafana
lsof -i :16686 # Jaeger
lsof -i :20001 # Kiali
```

### Issue: Images not found in Kind

**Solution:** Rebuild and reload images:
```bash
./scripts/build-images.sh

# Verify images are in Kind
docker exec -it circuit-breaker-cluster-control-plane crictl images
```

### Issue: Istio sidecar not injected

**Solution:** Check namespace label and restart pods:
```bash
# Verify namespace has injection label
kubectl get namespace default --show-labels

# If missing, add it:
kubectl label namespace default istio-injection=enabled --overwrite

# Restart deployments to inject sidecars
kubectl rollout restart deployment/frontend-deployment
kubectl rollout restart deployment/backend-deployment

# Wait for rollout
kubectl rollout status deployment/frontend-deployment
kubectl rollout status deployment/backend-deployment
```

## Next Steps

1. **Explore Grafana Dashboards**
   - Open http://localhost:3000
   - Navigate to Dashboards → Browse
   - Open "Istio Service Dashboard"
   - Generate load and watch metrics in real-time

2. **View Distributed Traces**
   - Open http://localhost:16686
   - Select service: `frontend-service`
   - Click "Find Traces"
   - Explore request flow through the system

3. **Visualize Service Mesh**
   - Open http://localhost:20001
   - Go to Graph
   - Select "Versioned app graph"
   - Enable "Traffic Animation"

4. **Run Load Tests**
   ```bash
   ./scripts/load-test.sh
   ```

5. **Run Chaos Tests**
   ```bash
   ./scripts/chaos-test.sh
   ```

6. **Check HPA Scaling**
   ```bash
   # Generate load
   kubectl run -i --tty load-generator --rm --image=busybox --restart=Never -- /bin/sh -c \
     "while sleep 0.01; do wget -q -O- http://frontend-service:8080/health; done"
   
   # Watch scaling in another terminal
   kubectl get hpa -w
   ```

## Cleanup

When you're done:

```bash
./scripts/cleanup.sh
```

This will remove:
- ✅ Kind cluster
- ✅ All Helm releases
- ✅ Docker images
- ✅ Log files

## Architecture Documentation

For detailed architecture diagrams and explanations:

```bash
# View architecture documentation
cat docs/ARCHITECTURE.md

# Or open in a markdown viewer for rendered Mermaid diagrams
```

## Help & Resources

- **Full README**: [README.md](README.md)
- **Architecture Docs**: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- **Troubleshooting**: See README.md "Troubleshooting" section

---

**You're all set!** 🎉

The system is now running with:
- ✅ Multi-layer circuit breakers
- ✅ Full observability stack
- ✅ Chaos engineering capabilities
- ✅ mTLS security
- ✅ Auto-scaling

Enjoy learning enterprise-grade microservices patterns!

