# Circuit Breaker Enterprise - Microservices Architecture

A production-grade, local microservices architecture demonstrating the circuit breaker pattern across multiple layers using FastAPI, Kubernetes (Kind), and Istio. This project implements enterprise-level practices including zero-trust security, layered resilience, comprehensive observability, and chaos engineering - all running locally on your machine.

**✨ All components installed via Helm for production-like deployment!**

## 📚 Documentation

- **[QUICKSTART.md](QUICKSTART.md)** - Get up and running in 15 minutes!
- **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** - Detailed architecture diagrams with Mermaid
- **This README** - Comprehensive reference guide

## 🏗️ Architecture Overview

```
┌─────────────────────────────────────────────────────────────┐
│                    Istio Gateway (Helm)                      │
│                  (Circuit Breaker Layer 1)                   │
└────────────────────────┬────────────────────────────────────┘
                         │
                         ▼
┌─────────────────────────────────────────────────────────────┐
│                    Frontend Service                          │
│  - JWT Authentication                                        │
│  - PyBreaker Circuit Breaker (Layer 2)                       │
│  - Retry Logic (Tenacity)                                    │
│  - Rate Limiting (20 req/min)                                │
│  - PostgreSQL Persistence                                    │
│  - OpenTelemetry Tracing                                     │
└────────────────────────┬────────────────────────────────────┘
                         │
                         ▼
┌─────────────────────────────────────────────────────────────┐
│                    Backend Service                           │
│  - Simulated Failures                                        │
│  - Rate Limiting (10 req/min)                                │
│  - PostgreSQL Persistence                                    │
│  - OpenTelemetry Tracing                                     │
└─────────────────────────────────────────────────────────────┘
```

### Components (All via Helm!)

- **Frontend & Backend Services**: FastAPI applications with circuit breaker, JWT auth, retries
- **PostgreSQL**: Separate databases for frontend and backend with persistent storage
- **Redis**: Rate limiting and caching
- **Istio** (Helm): Service mesh with circuit breaker, mTLS, traffic management
- **Prometheus** (Helm): Metrics collection with Istio scrape configs
- **Grafana** (Helm): Dashboards with pre-imported Istio visualizations
- **Jaeger** (Helm): Distributed tracing
- **Kiali** (Helm): Service mesh visualization with full integrations
- **Chaos Mesh** (Helm): Chaos engineering for resilience testing

## 📋 Prerequisites

- **Docker Desktop**: Version 4.0+ with Kubernetes enabled
- **Kind**: Kubernetes in Docker
- **kubectl**: Kubernetes CLI
- **Helm**: Kubernetes package manager (**v3.0+**)
- **curl**: API testing
- **jq**: JSON processing
- **hey** (optional): Load testing tool

### Installation

```bash
# macOS
brew install kind kubectl helm jq hey

# Linux
# Install Docker, then:
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.20.0/kind-linux-amd64
chmod +x ./kind
sudo mv ./kind /usr/local/bin/kind

# Install kubectl, helm, jq using your package manager
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
```

## 🚀 Quick Start

> **New to this project?** Start with [QUICKSTART.md](QUICKSTART.md) for a step-by-step guide!

### 1. Setup Cluster with Helm (Automated)

This script creates a Kind cluster and installs everything via Helm:

```bash
# IMPORTANT: Run from project root directory!
cd /Users/anujjain/workspace/learning/circuit-breaker-enterprise

chmod +x scripts/*.sh
./scripts/setup-cluster.sh
```

> **Note:** Scripts now automatically navigate to the project root, so they work from anywhere!

**What it installs via Helm:**
- ✅ Istio 1.23.2 (base, istiod, ingress gateway)
- ✅ Prometheus with Istio scrape configurations
- ✅ Grafana with pre-configured Istio dashboards
- ✅ Jaeger (all-in-one) for distributed tracing
- ✅ Kiali with Prometheus, Jaeger, and Grafana integrations
- ✅ Chaos Mesh for chaos engineering

**Time:** ~10-15 minutes

**Verify Helm installations:**
```bash
helm list -n istio-system
helm list -n observability
helm list -n chaos-mesh
```

### 2. Build and Load Docker Images

```bash
./scripts/build-images.sh
```

**Time:** ~3-5 minutes

### 3. Deploy Applications

```bash
./scripts/deploy-apps.sh
```

**Time:** ~2-3 minutes

### 4. Access Dashboards

In a separate terminal:

```bash
./scripts/port-forward.sh
```

**Dashboards Available:**
- **Grafana**: http://localhost:3000 (admin/admin) - **Pre-loaded with Istio dashboards!**
- **Jaeger**: http://localhost:16686 - Distributed tracing
- **Kiali**: http://localhost:20001 - Service mesh visualization
- **Prometheus**: http://localhost:9090 - Metrics and queries
- **Chaos Mesh**: http://localhost:2333 - Chaos experiments

## 🎨 Grafana Dashboards (Pre-configured!)

Access Grafana at http://localhost:3000 with **admin/admin**.

The following Istio dashboards are **automatically imported**:

1. **Istio Mesh Dashboard** (ID: 7639)
   - Overall mesh health
   - Request rates and latencies
   - Success rates

2. **Istio Service Dashboard** (ID: 7636)
   - Service-level metrics
   - Circuit breaker stats
   - Error rates

3. **Istio Workload Dashboard** (ID: 7630)
   - Workload-specific metrics
   - Pod performance

4. **Istio Performance Dashboard** (ID: 11829)
   - Latency percentiles
   - Throughput metrics

5. **Istio Control Plane Dashboard** (ID: 7645)
   - Istiod health
   - Pilot metrics

**Prometheus datasource is pre-configured** to connect to the Prometheus server in the observability namespace.

## 🧪 Testing

### API Testing

Test the circuit breaker with various failure scenarios:

```bash
./scripts/test-apis.sh
```

### Manual API Testing

#### 1. Generate JWT Token

```bash
curl -X POST http://localhost:8080/auth/token \
  -H "Content-Type: application/json" \
  -d '{"username": "testuser", "password": "password"}'
```

#### 2. Test Frontend API

```bash
# Store token
TOKEN="your-jwt-token-here"

# Success case (0% failure)
curl -X GET "http://localhost:8080/api/frontend?fail_chance=0" \
  -H "Authorization: Bearer ${TOKEN}"

# Trigger circuit breaker (100% failure)
for i in {1..10}; do
  curl -X GET "http://localhost:8080/api/frontend?fail_chance=100" \
    -H "Authorization: Bearer ${TOKEN}"
  sleep 1
done
```

#### 3. Check Circuit Breaker Stats

```bash
curl -X GET "http://localhost:8080/api/frontend/circuit-breaker-stats" \
  -H "Authorization: Bearer ${TOKEN}"
```

### Load Testing

```bash
./scripts/load-test.sh
```

### Chaos Testing

```bash
./scripts/chaos-test.sh
```

## 📊 Observability with Helm

### Helm-managed Components

All observability tools are managed via Helm for easy upgrades and configuration:

```bash
# List all Helm releases
helm list -A

# Upgrade a component (e.g., Grafana)
helm upgrade grafana grafana/grafana -n observability -f helm/values-grafana.yaml

# Get values for a release
helm get values prometheus -n observability

# Rollback if needed
helm rollback grafana 1 -n observability
```

### Custom Helm Values

Custom configuration files are provided in the `helm/` directory:

- `values-prometheus.yaml`: Prometheus with Istio scrape configs
- `values-grafana.yaml`: Grafana with Istio dashboards
- `values-jaeger.yaml`: Jaeger all-in-one configuration
- `values-kiali.yaml`: Kiali with service integrations

**Modify and reapply:**
```bash
# Edit values
vim helm/values-grafana.yaml

# Upgrade release
helm upgrade grafana grafana/grafana -n observability -f helm/values-grafana.yaml
```

### Prometheus Queries

Access: http://localhost:9090

**Key Metrics:**
```promql
# Request rate
rate(istio_requests_total[5m])

# Error rate
rate(istio_requests_total{response_code=~"5.."}[5m])

# Request duration (95th percentile)
histogram_quantile(0.95, rate(istio_request_duration_milliseconds_bucket[5m]))

# Circuit breaker open count
envoy_cluster_circuit_breakers_default_rq_open
```

### Kiali Service Mesh Visualization

Access: http://localhost:20001

**Features (fully integrated via Helm):**
- Real-time service topology
- Traffic flow visualization
- Integrated Prometheus metrics
- Direct links to Jaeger traces
- Grafana dashboard embedding
- Configuration validation

### Jaeger Tracing

Access: http://localhost:16686

**Integrated with:**
- Istio (100% sampling configured)
- Frontend and backend services via OpenTelemetry
- Kiali for unified view

## 🔧 Helm Configuration Management

### Custom Values Installation

Use the custom values installer:

```bash
./helm/install-with-values.sh
```

This installs all observability components with custom configurations.

### Helm Repositories Used

```bash
# View configured repositories
helm repo list

# Output:
# istio                 https://istio-release.storage.googleapis.com/charts
# prometheus-community  https://prometheus-community.github.io/helm-charts
# grafana               https://grafana.github.io/helm-charts
# jaegertracing         https://jaegertracing.github.io/helm-charts
# chaos-mesh            https://charts.chaos-mesh.org
```

### Upgrade Strategy

```bash
# Check for updates
helm repo update

# Upgrade Istio
helm upgrade istiod istio/istiod -n istio-system --version 1.23.2

# Upgrade Prometheus
helm upgrade prometheus prometheus-community/prometheus -n observability

# Upgrade with custom values
helm upgrade grafana grafana/grafana -n observability -f helm/values-grafana.yaml
```

## 🔒 Security Features

### 1. JWT Authentication
All frontend endpoints (except `/auth/token`) require JWT Bearer token.

### 2. Mutual TLS (mTLS) via Istio Helm
Istio enforces strict mTLS between all services (configured during Helm install).

### 3. Secrets Management
Sensitive data stored in Kubernetes Secrets.

## 📈 Horizontal Pod Autoscaling

Both services have HPA configured:

```yaml
minReplicas: 1
maxReplicas: 5
targetCPUUtilizationPercentage: 50
```

## 🧹 Cleanup

Remove all resources including Helm releases:

```bash
./scripts/cleanup.sh
```

**What it removes:**
- ✅ All Helm releases (Istio, Prometheus, Grafana, Jaeger, Kiali, Chaos Mesh)
- ✅ Kind cluster
- ✅ Docker images
- ✅ Log files and caches
- ✅ Optional: Helm repositories

## 📁 Project Structure

```
circuit-breaker-enterprise/
├── backend/
│   ├── main.py
│   ├── requirements.txt
│   ├── Dockerfile
│   └── tests/test_api.py
├── frontend/
│   ├── main.py
│   ├── requirements.txt
│   ├── Dockerfile
│   └── tests/test_api.py
├── k8s/
│   ├── backend-deployment.yaml
│   ├── frontend-deployment.yaml
│   ├── postgres-backend.yaml
│   ├── postgres-frontend.yaml
│   ├── redis.yaml
│   └── secrets.yaml
├── istio/
│   ├── gateway.yaml
│   ├── circuit-breaker.yaml
│   ├── mtls.yaml
│   └── telemetry.yaml
├── helm/                           # 🆕 Helm values
│   ├── values-prometheus.yaml      # Custom Prometheus config
│   ├── values-grafana.yaml         # Grafana with Istio dashboards
│   ├── values-jaeger.yaml          # Jaeger configuration
│   ├── values-kiali.yaml           # Kiali integrations
│   └── install-with-values.sh      # Custom values installer
├── observability/
│   ├── prometheus.yaml             # (Legacy, replaced by Helm)
│   └── chaos-mesh.yaml
├── scripts/
│   ├── setup-cluster.sh            # 🔄 Updated for Helm
│   ├── build-images.sh
│   ├── deploy-apps.sh
│   ├── test-apis.sh
│   ├── load-test.sh
│   ├── chaos-test.sh
│   ├── port-forward.sh             # 🔄 Updated for Helm
│   └── cleanup.sh                  # 🔄 Updated for Helm
├── kind-config.yaml
└── README.md
```

## 🔍 Troubleshooting

### Check Helm Releases

```bash
# Check all releases
helm list -A

# Check specific namespace
helm list -n istio-system
helm list -n observability

# Get release status
helm status prometheus -n observability

# View release history
helm history grafana -n observability
```

### Helm Release Issues

```bash
# View release values
helm get values prometheus -n observability

# View all resources
helm get manifest prometheus -n observability

# Debug installation
helm install --dry-run --debug grafana grafana/grafana -f helm/values-grafana.yaml
```

### Reinstall a Component

```bash
# Uninstall
helm uninstall grafana -n observability

# Reinstall
helm install grafana grafana/grafana -n observability -f helm/values-grafana.yaml
```

### Pods not starting

```bash
kubectl get pods -n default
kubectl logs -l app=backend --tail=50
kubectl describe pod <pod-name>
```

### Istio Configuration via Helm

```bash
# Check Istio installation
helm list -n istio-system

# View Istio configuration
helm get values istiod -n istio-system

# Check Istio components
kubectl get pods -n istio-system
```

## 📚 Helm Resources

### Official Helm Charts

- **Istio**: https://istio.io/latest/docs/setup/install/helm/
- **Prometheus**: https://github.com/prometheus-community/helm-charts
- **Grafana**: https://github.com/grafana/helm-charts
- **Jaeger**: https://github.com/jaegertracing/helm-charts
- **Kiali**: https://kiali.io/docs/installation/installation-guide/install-with-helm/
- **Chaos Mesh**: https://chaos-mesh.org/docs/production-installation-using-helm/

### Helm Best Practices

1. **Always use custom values files** for configuration
2. **Version lock your charts** for reproducibility
3. **Use `helm upgrade --install`** for idempotent deployments
4. **Test with `--dry-run --debug`** before applying
5. **Keep values files in version control**

## 🎯 Key Learning Objectives

1. **Helm Package Management**: Install and manage complex applications
2. **Multi-layer Circuit Breaking**: Application and service mesh layers
3. **Observability Stack**: Prometheus, Grafana, Jaeger, Kiali integration
4. **Zero-Trust Security**: mTLS, JWT authentication
5. **Chaos Engineering**: Test resilience with Chaos Mesh
6. **Service Mesh**: Istio traffic management and security

## 🤝 Contributing

This is a learning project. Experiment with:
- Custom Helm values
- Different Istio configurations
- Additional chaos experiments
- Enhanced Grafana dashboards

## 📄 License

MIT License - Use for learning and educational purposes.

---

**Happy Learning with Helm! 🚀**

All components are now production-ready with Helm-based deployment, making upgrades and configuration management much easier!
