# OpenTelemetry OTLP Migration Guide

## Overview

This document describes the migration from the deprecated Jaeger exporter to the modern OTLP (OpenTelemetry Protocol) exporter.

## Why Migrate?

- **Jaeger Exporter Deprecated**: The `opentelemetry-exporter-jaeger` package was deprecated in version 1.35
- **Support Ended**: Official support ended in July 2023
- **Latest Available Version**: 1.21.0 (released November 2023)
- **Native OTLP Support**: Jaeger v1.35+ natively supports OTLP protocol
- **Future-Proof**: OTLP is the standard protocol for OpenTelemetry

## Changes Made

### 1. Dependencies Updated (`requirements.txt`)

**Before:**
```
opentelemetry-api==1.25.0
opentelemetry-sdk==1.25.0
opentelemetry-instrumentation-fastapi==0.46b0
opentelemetry-exporter-jaeger==1.25.0  # This version didn't exist!
```

**After:**
```
opentelemetry-api==1.27.0
opentelemetry-sdk==1.27.0
opentelemetry-instrumentation-fastapi==0.48b0
opentelemetry-exporter-otlp==1.27.0
```

### 2. Python Code Updates

#### Backend (`backend/main.py`)

**Import Changes:**
```python
# Before
from opentelemetry.exporter.jaeger.thrift import JaegerExporter

# After
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter
```

**Configuration Changes:**
```python
# Before
class Settings(BaseSettings):
    jaeger_host: str = os.getenv("JAEGER_HOST", "localhost")
    jaeger_port: int = int(os.getenv("JAEGER_PORT", "6831"))

# After
class Settings(BaseSettings):
    otlp_endpoint: str = os.getenv("OTEL_EXPORTER_OTLP_ENDPOINT", "http://jaeger-collector:4317")
```

**Tracing Setup:**
```python
# Before
def setup_tracing():
    resource = Resource(attributes={SERVICE_NAME: "backend-service"})
    jaeger_exporter = JaegerExporter(
        agent_host_name=settings.jaeger_host,
        agent_port=settings.jaeger_port,
    )
    provider = TracerProvider(resource=resource)
    processor = BatchSpanProcessor(jaeger_exporter)
    provider.add_span_processor(processor)
    trace.set_tracer_provider(provider)

# After
def setup_tracing():
    resource = Resource(attributes={SERVICE_NAME: "backend-service"})
    otlp_exporter = OTLPSpanExporter(
        endpoint=settings.otlp_endpoint,
        insecure=True,  # Use insecure for local development
    )
    provider = TracerProvider(resource=resource)
    processor = BatchSpanProcessor(otlp_exporter)
    provider.add_span_processor(processor)
    trace.set_tracer_provider(provider)
```

#### Frontend (`frontend/main.py`)

Same changes as backend service.

### 3. Kubernetes Deployment Updates

#### Backend Deployment (`k8s/backend-deployment.yaml`)

**Environment Variables:**
```yaml
# Before
- name: JAEGER_HOST
  value: "jaeger-collector.istio-system.svc.cluster.local"
- name: JAEGER_PORT
  value: "6831"

# After
- name: OTEL_EXPORTER_OTLP_ENDPOINT
  value: "http://jaeger-collector.observability:4317"
```

#### Frontend Deployment (`k8s/frontend-deployment.yaml`)

Same environment variable changes as backend deployment.

### 4. Jaeger Helm Configuration (`helm/values-jaeger.yaml`)

**Enhanced OTLP Support:**
```yaml
allInOne:
  service:
    type: ClusterIP
    # OTLP gRPC port explicitly configured
    otlpGrpc:
      name: otlp-grpc
      port: 4317

  extraEnv:
  - name: COLLECTOR_OTLP_ENABLED
    value: "true"
  - name: COLLECTOR_OTLP_GRPC_HOST_PORT
    value: ":4317"
```

## Protocol Comparison

### Old: Jaeger Thrift Agent Protocol
- Port: 6831 (UDP)
- Protocol: Thrift over UDP
- Direct agent communication
- Deprecated

### New: OTLP gRPC Protocol
- Port: 4317 (TCP)
- Protocol: gRPC (HTTP/2)
- Collector communication
- Standard and future-proof

## Benefits of OTLP

1. **Standardization**: OTLP is the official OpenTelemetry protocol
2. **Better Performance**: gRPC provides better performance and reliability than UDP
3. **Vendor Neutral**: Works with any OTLP-compatible backend (Jaeger, Tempo, etc.)
4. **Active Development**: Continued support and updates
5. **Rich Features**: Better metadata support, batching, compression

## Testing the Migration

### 1. Rebuild Docker Images
```bash
./scripts/build-images.sh
```

### 2. Deploy to Kubernetes
```bash
./scripts/deploy-apps.sh
```

### 3. Verify Traces
1. Port-forward Jaeger UI:
   ```bash
   kubectl port-forward -n observability svc/jaeger-query 16686:16686
   ```
2. Open browser to http://localhost:16686
3. Select `backend-service` or `frontend-service` from the service dropdown
4. Click "Find Traces" to see OTLP-based traces

### 4. Test Application
```bash
# Get a JWT token
TOKEN=$(curl -X POST http://localhost:8080/auth/token \
  -H "Content-Type: application/json" \
  -d '{"username":"testuser","password":"testpass"}' | jq -r '.access_token')

# Make a request
curl -H "Authorization: Bearer $TOKEN" \
  "http://localhost:8080/api/frontend?fail_chance=30"
```

## Troubleshooting

### Issue: No traces appearing in Jaeger

**Check OTLP endpoint connectivity:**
```bash
kubectl exec -n default deployment/backend-deployment -- \
  nc -zv jaeger-collector.observability 4317
```

**Check Jaeger collector logs:**
```bash
kubectl logs -n observability deployment/jaeger
```

**Verify environment variable:**
```bash
kubectl exec -n default deployment/backend-deployment -- \
  env | grep OTEL_EXPORTER_OTLP_ENDPOINT
```

### Issue: gRPC connection errors

Ensure the OTLP endpoint is correct:
- Format: `http://host:port` (not `https://` for insecure)
- Port: 4317 for gRPC (4318 is for HTTP)
- Service name: `jaeger-collector.observability` in the cluster

## Production Considerations

For production deployments, consider:

1. **TLS/SSL**: Enable secure connections
   ```python
   otlp_exporter = OTLPSpanExporter(
       endpoint="https://jaeger-collector:4317",
       insecure=False,
       credentials=grpc.ssl_channel_credentials()
   )
   ```

2. **Authentication**: Add headers for authentication
   ```python
   otlp_exporter = OTLPSpanExporter(
       endpoint=settings.otlp_endpoint,
       headers={"Authorization": f"Bearer {token}"}
   )
   ```

3. **Compression**: Enable compression for large traces
   ```python
   otlp_exporter = OTLPSpanExporter(
       endpoint=settings.otlp_endpoint,
       compression=Compression.Gzip
   )
   ```

4. **Resource Attributes**: Add more detailed resource attributes
   ```python
   resource = Resource(attributes={
       SERVICE_NAME: "backend-service",
       "service.version": "1.0.0",
       "deployment.environment": "production",
       "service.namespace": "default"
   })
   ```

## References

- [OpenTelemetry Python Documentation](https://opentelemetry-python.readthedocs.io/)
- [OTLP Specification](https://opentelemetry.io/docs/specs/otlp/)
- [Jaeger Native OTLP Support](https://www.jaegertracing.io/docs/latest/apis/#opentelemetry-protocol-stable)
- [Migration Guide](https://opentelemetry.io/docs/migration/)

## Rollback Plan

If you need to rollback (not recommended):

1. Revert `requirements.txt` to use `opentelemetry-exporter-jaeger==1.21.0`
2. Revert Python code to use `JaegerExporter`
3. Revert environment variables in Kubernetes deployments
4. Rebuild and redeploy

However, since OTLP is the future-proof solution, we recommend resolving any issues rather than rolling back.

