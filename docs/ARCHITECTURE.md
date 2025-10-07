# Circuit Breaker Enterprise - Architecture Documentation

This document provides detailed architecture diagrams for the circuit breaker microservices system.

## Table of Contents

- [Circuit Breaker Enterprise - Architecture Documentation](#circuit-breaker-enterprise---architecture-documentation)
  - [Table of Contents](#table-of-contents)
  - [Tech Stack Overview](#tech-stack-overview)
  - [System Architecture](#system-architecture)
  - [Request Flow with Circuit Breaker](#request-flow-with-circuit-breaker)
  - [Circuit Breaker Layers](#circuit-breaker-layers)
  - [Observability Stack Architecture](#observability-stack-architecture)
  - [Network Architecture \& Security](#network-architecture--security)
  - [Helm Release Dependencies](#helm-release-dependencies)
  - [Deployment Sequence](#deployment-sequence)
  - [Summary](#summary)

---

## Tech Stack Overview

```mermaid
graph TB
    subgraph "Application Layer"
        A1[FastAPI 0.115.0]
        A2[Python 3.9]
        A3[Uvicorn 0.30.6]
    end
    
    subgraph "Resilience Patterns"
        R1[PyBreaker<br/>Circuit Breaker]
        R2[Tenacity<br/>Retry Logic]
        R3[FastAPI-Limiter<br/>Rate Limiting]
    end
    
    subgraph "Security"
        S1[JWT Auth<br/>python-jose]
        S2[Istio mTLS<br/>STRICT mode]
        S3[K8s Secrets]
    end
    
    subgraph "Data & Cache"
        D1[PostgreSQL 15<br/>Persistent Storage]
        D2[Redis 7<br/>Rate Limiting]
        D3[SQLAlchemy ORM<br/>AsyncPG Driver]
    end
    
    subgraph "Orchestration - Helm Managed"
        O1[Kubernetes<br/>Kind Cluster]
        O2[Istio 1.23.2<br/>Service Mesh]
        O3[HPA<br/>Auto Scaling]
    end
    
    subgraph "Observability - Helm Charts"
        V1[Prometheus<br/>Metrics]
        V2[Grafana<br/>Dashboards]
        V3[Jaeger<br/>Tracing]
        V4[Kiali<br/>Mesh Visualization]
    end
    
    subgraph "Chaos Engineering"
        C1[Chaos Mesh 2.6.3<br/>Helm Managed]
    end
    
    subgraph "Tracing"
        T1[OpenTelemetry<br/>Instrumentation]
        T2[Loguru<br/>Structured Logging]
    end
    
    A1 --> R1
    A1 --> R2
    A1 --> R3
    A1 --> S1
    A1 --> D3
    A1 --> T1
    A1 --> T2
    
    D3 --> D1
    R3 --> D2
    
    O1 --> O2
    O2 --> S2
    O1 --> O3
    
    T1 --> V3
    O2 --> V1
    V1 --> V2
    V2 --> V4
    V3 --> V4
    
    O1 --> C1
    
    style O1 fill:#326CE5
    style O2 fill:#466BB0
    style V1 fill:#E6522C
    style V2 fill:#F46800
    style V3 fill:#60D0E4
    style V4 fill:#1D2632
    style C1 fill:#FF6B6B
```

---

## System Architecture

```mermaid
graph TB
    subgraph "External Access"
        USER[👤 User/Client]
    end
    
    subgraph "Kubernetes Cluster - Kind"
        subgraph "Istio Service Mesh - istio-system namespace"
            IG[Istio Ingress Gateway<br/>:80, :443<br/>Helm: istio/gateway]
            ISTIOD[Istiod Control Plane<br/>Helm: istio/istiod]
            
            subgraph "Istio Configuration"
                GW[Gateway<br/>frontend-gateway]
                VS[VirtualService<br/>Route: /api/frontend]
                DR[DestinationRule<br/>Circuit Breaker Config]
                PA[PeerAuthentication<br/>mTLS: STRICT]
            end
        end
        
        subgraph "default namespace - Application Services"
            subgraph "Frontend Deployment - 2 replicas"
                F1[Frontend Pod 1<br/>+ Envoy Sidecar]
                F2[Frontend Pod 2<br/>+ Envoy Sidecar]
                FSVC[frontend-service<br/>ClusterIP :8080]
            end
            
            subgraph "Backend Deployment - 2 replicas"
                B1[Backend Pod 1<br/>+ Envoy Sidecar]
                B2[Backend Pod 2<br/>+ Envoy Sidecar]
                BSVC[backend-service<br/>ClusterIP :8081]
            end
            
            subgraph "Data Layer"
                PGF[PostgreSQL Frontend<br/>frontend_db<br/>PVC: 1Gi]
                PGB[PostgreSQL Backend<br/>backend_db<br/>PVC: 1Gi]
                REDIS[Redis<br/>Rate Limiting]
            end
            
            subgraph "Configuration"
                SEC[Secrets<br/>JWT Key<br/>DB Passwords]
                HPA1[Frontend HPA<br/>Min: 1, Max: 5<br/>CPU: 50%]
                HPA2[Backend HPA<br/>Min: 1, Max: 5<br/>CPU: 50%]
            end
        end
        
        subgraph "observability namespace - Helm Charts"
            PROM[Prometheus Server<br/>Helm: prometheus-community/prometheus<br/>Custom Istio Scrape Configs]
            GRAF[Grafana<br/>Helm: grafana/grafana<br/>Pre-loaded Istio Dashboards]
            JAEG[Jaeger All-in-One<br/>Helm: jaegertracing/jaeger<br/>Collector + Query + UI]
        end
        
        subgraph "istio-system namespace - Service Mesh Observability"
            KIALI[Kiali Server<br/>Helm: kiali/kiali-server<br/>Integrated with Prom/Jaeger/Grafana]
        end
        
        subgraph "chaos-mesh namespace"
            CHAOS[Chaos Mesh<br/>Helm: chaos-mesh/chaos-mesh<br/>Dashboard + Controller]
        end
    end
    
    USER -->|HTTP :8080| IG
    IG --> GW
    GW --> VS
    VS --> FSVC
    FSVC --> F1
    FSVC --> F2
    
    F1 -.->|Circuit Breaker<br/>+ Retry + Timeout| BSVC
    F2 -.->|Circuit Breaker<br/>+ Retry + Timeout| BSVC
    
    BSVC --> B1
    BSVC --> B2
    
    F1 -.-> PGF
    F2 -.-> PGF
    B1 -.-> PGB
    B2 -.-> PGB
    
    F1 -.-> REDIS
    F2 -.-> REDIS
    B1 -.-> REDIS
    B2 -.-> REDIS
    
    F1 -.-> SEC
    F2 -.-> SEC
    
    DR -.->|Istio CB Config| BSVC
    PA -.->|mTLS Enforcement| F1
    PA -.->|mTLS Enforcement| F2
    PA -.->|mTLS Enforcement| B1
    PA -.->|mTLS Enforcement| B2
    
    ISTIOD -.->|Config Push| F1
    ISTIOD -.->|Config Push| F2
    ISTIOD -.->|Config Push| B1
    ISTIOD -.->|Config Push| B2
    
    F1 -->|Traces| JAEG
    F2 -->|Traces| JAEG
    B1 -->|Traces| JAEG
    B2 -->|Traces| JAEG
    
    F1 -->|Metrics| PROM
    F2 -->|Metrics| PROM
    B1 -->|Metrics| PROM
    B2 -->|Metrics| PROM
    IG -->|Envoy Metrics| PROM
    
    PROM --> GRAF
    JAEG --> KIALI
    PROM --> KIALI
    GRAF -.-> KIALI
    
    CHAOS -.->|Chaos Experiments| F1
    CHAOS -.->|Chaos Experiments| B1
    
    HPA1 -.->|Scale| F1
    HPA1 -.->|Scale| F2
    HPA2 -.->|Scale| B1
    HPA2 -.->|Scale| B2
    
    style USER fill:#4A90E2
    style IG fill:#466BB0
    style ISTIOD fill:#466BB0
    style F1 fill:#00D9FF
    style F2 fill:#00D9FF
    style B1 fill:#00C853
    style B2 fill:#00C853
    style PGF fill:#336791
    style PGB fill:#336791
    style REDIS fill:#DC382D
    style PROM fill:#E6522C
    style GRAF fill:#F46800
    style JAEG fill:#60D0E4
    style KIALI fill:#1D2632
    style CHAOS fill:#FF6B6B
```

---

## Request Flow with Circuit Breaker

```mermaid
sequenceDiagram
    autonumber
    
    participant User
    participant Ingress as Istio Ingress<br/>Gateway
    participant Frontend as Frontend Service<br/>(+ Envoy Sidecar)
    participant Backend as Backend Service<br/>(+ Envoy Sidecar)
    participant PG as PostgreSQL
    participant Redis
    participant Jaeger
    participant Prometheus
    
    User->>Ingress: POST /auth/token<br/>{username, password}
    Ingress->>Frontend: Route to Frontend
    Frontend->>Frontend: Generate JWT Token
    Frontend->>User: Return JWT Token
    
    User->>Ingress: GET /api/frontend?fail_chance=50<br/>Authorization: Bearer {token}
    Ingress->>Frontend: Route with mTLS
    
    Frontend->>Frontend: Validate JWT Token
    Frontend->>Redis: Check Rate Limit
    Redis-->>Frontend: OK (within limit)
    
    Frontend->>Frontend: Check PyBreaker CB State
    
    alt Circuit Breaker CLOSED
        Frontend->>Jaeger: Start Span (frontend-request)
        Frontend->>Backend: HTTP GET /api/backend?fail_chance=50<br/>(with Tenacity Retry)
        
        Backend->>Redis: Check Rate Limit
        Redis-->>Backend: OK
        Backend->>Backend: Simulate Failure (50% chance)
        
        alt Backend Success
            Backend->>PG: INSERT response_log (status=success)
            PG-->>Backend: OK
            Backend->>Jaeger: Log Success Span
            Backend->>Prometheus: Metrics (success)
            Backend-->>Frontend: 200 OK {message, timestamp}
            Frontend->>PG: INSERT request_log (status=success)
            Frontend->>Jaeger: End Span (success)
            Frontend->>Prometheus: Metrics (success)
            Frontend-->>User: 200 OK {backend_data, cb_state: closed}
        else Backend Failure
            Backend->>PG: INSERT response_log (status=failed)
            Backend->>Jaeger: Log Error Span
            Backend->>Prometheus: Metrics (5xx)
            Backend-->>Frontend: 500 Internal Server Error
            Frontend->>Frontend: PyBreaker: Increment Fail Counter
            Frontend->>Frontend: Tenacity: Retry (Exponential Backoff)
            
            alt Retry Success
                Backend-->>Frontend: 200 OK
                Frontend->>PG: INSERT request_log (status=success)
                Frontend-->>User: 200 OK
            else Retry Failed (Max Attempts)
                Frontend->>Frontend: PyBreaker: Check Fail Counter
                
                alt Fail Counter < 5
                    Frontend->>PG: INSERT request_log (status=backend_error)
                    Frontend->>Jaeger: End Span (error)
                    Frontend-->>User: 200 OK {message: error, cb_state: closed}
                else Fail Counter >= 5
                    Frontend->>Frontend: PyBreaker: OPEN Circuit
                    Frontend->>PG: INSERT request_log (status=circuit_breaker_open)
                    Frontend->>Jaeger: End Span (cb_open)
                    Frontend->>Prometheus: CB Open Metric
                    Frontend-->>User: 200 OK {message: CB open, cb_state: open}
                end
            end
        end
    else Circuit Breaker OPEN
        Frontend->>Frontend: Fail Fast (No Backend Call)
        Frontend->>PG: INSERT request_log (status=circuit_breaker_open)
        Frontend->>Jaeger: Log CB Open Event
        Frontend->>Prometheus: CB Open Metric
        Frontend-->>User: 200 OK {message: CB open, cb_state: open}
    else Circuit Breaker HALF_OPEN
        Frontend->>Backend: Test Request (Limited)
        
        alt Test Success
            Backend-->>Frontend: 200 OK
            Frontend->>Frontend: PyBreaker: CLOSE Circuit
            Frontend->>Prometheus: CB Closed Metric
            Frontend-->>User: 200 OK {cb_state: closed}
        else Test Failed
            Backend-->>Frontend: 500 Error
            Frontend->>Frontend: PyBreaker: OPEN Circuit Again
            Frontend-->>User: 200 OK {cb_state: open}
        end
    end
    
    Note over Frontend,Backend: Istio Layer Circuit Breaker<br/>also monitors and ejects unhealthy instances
```

---

## Circuit Breaker Layers

```mermaid
graph TB
    subgraph "Layer 1: Istio Service Mesh Circuit Breaker"
        IST[Istio DestinationRule<br/>backend-circuit-breaker]
        IST1[consecutive5xxErrors: 5]
        IST2[interval: 1s]
        IST3[baseEjectionTime: 15s]
        IST4[maxEjectionPercent: 50%]
        IST5[Connection Pool Limits]
        
        IST --> IST1
        IST --> IST2
        IST --> IST3
        IST --> IST4
        IST --> IST5
    end
    
    subgraph "Layer 2: Application Circuit Breaker"
        PYB[PyBreaker in Frontend]
        PYB1[fail_max: 5]
        PYB2[reset_timeout: 10s]
        PYB3[half_open_max_calls: 2]
        PYB4[States: CLOSED → OPEN → HALF_OPEN]
        
        PYB --> PYB1
        PYB --> PYB2
        PYB --> PYB3
        PYB --> PYB4
    end
    
    subgraph "Layer 3: Retry Logic"
        TEN[Tenacity Retry]
        TEN1[max_attempts: 3]
        TEN2[wait: exponential backoff]
        TEN3[min_wait: 1s, max_wait: 10s]
        TEN4[retry_on: HTTPError, Timeout]
        
        TEN --> TEN1
        TEN --> TEN2
        TEN --> TEN3
        TEN --> TEN4
    end
    
    subgraph "Layer 4: Rate Limiting"
        RATE[FastAPI-Limiter]
        RATE1[Frontend: 20 req/min]
        RATE2[Backend: 10 req/min]
        RATE3[Storage: Redis]
        
        RATE --> RATE1
        RATE --> RATE2
        RATE --> RATE3
    end
    
    subgraph "Layer 5: Timeouts"
        TO[Multiple Timeout Layers]
        TO1[Istio VirtualService: 30s]
        TO2[HTTP Client: 30s]
        TO3[Database Queries: default]
        
        TO --> TO1
        TO --> TO2
        TO --> TO3
    end
    
    CLIENT[Client Request] --> IST
    IST --> PYB
    PYB --> TEN
    TEN --> RATE
    RATE --> TO
    TO --> BACKEND[Backend Service]
    
    style IST fill:#466BB0
    style PYB fill:#00D9FF
    style TEN fill:#00C853
    style RATE fill:#DC382D
    style TO fill:#FF6B6B
```

---

## Observability Stack Architecture

```mermaid
graph TB
    subgraph "Data Sources"
        subgraph "Application Services"
            FE[Frontend Service<br/>OpenTelemetry SDK]
            BE[Backend Service<br/>OpenTelemetry SDK]
        end
        
        subgraph "Istio Components"
            ENV[Envoy Sidecars<br/>Prometheus Metrics<br/>:15090/stats/prometheus]
            ISTD[Istiod<br/>Control Plane Metrics]
        end
        
        subgraph "Kubernetes"
            NODES[Node Exporter<br/>Host Metrics]
            KUBE[kube-state-metrics<br/>K8s Objects]
        end
    end
    
    subgraph "Observability Layer - Helm Managed"
        subgraph "Metrics Pipeline"
            PROM[Prometheus Server<br/>Helm Chart: prometheus-community/prometheus<br/>Scrape Interval: 15s]
            PROM_CONFIG[Custom Scrape Configs<br/>- Istio Mesh<br/>- Envoy Stats<br/>- K8s Pods]
            
            PROM --> PROM_CONFIG
        end
        
        subgraph "Tracing Pipeline"
            JAEG_COL[Jaeger Collector<br/>:9411 Zipkin<br/>:14268 HTTP]
            JAEG_STORE[In-Memory Storage<br/>Configurable: Cassandra/ES]
            JAEG_QUERY[Jaeger Query & UI<br/>:16686]
            
            JAEG_COL --> JAEG_STORE
            JAEG_STORE --> JAEG_QUERY
        end
        
        subgraph "Visualization"
            GRAF[Grafana<br/>Helm Chart: grafana/grafana<br/>Pre-loaded Dashboards]
            GRAF_DS[Datasources<br/>- Prometheus<br/>- Jaeger]
            GRAF_DASH[Istio Dashboards<br/>- Mesh (7639)<br/>- Service (7636)<br/>- Workload (7630)<br/>- Performance (11829)<br/>- Control Plane (7645)]
            
            GRAF --> GRAF_DS
            GRAF --> GRAF_DASH
        end
        
        subgraph "Service Mesh Visualization"
            KIALI[Kiali Server<br/>Helm Chart: kiali/kiali-server<br/>:20001]
            KIALI_INT[Integrations<br/>- Prometheus (metrics)<br/>- Jaeger (traces)<br/>- Grafana (dashboards)<br/>- Istio (config)]
            
            KIALI --> KIALI_INT
        end
    end
    
    subgraph "Access Layer"
        PF[Port Forwards<br/>Local Access]
        PF_GRAF[localhost:3000 → Grafana]
        PF_JAEG[localhost:16686 → Jaeger]
        PF_KIALI[localhost:20001 → Kiali]
        PF_PROM[localhost:9090 → Prometheus]
        
        PF --> PF_GRAF
        PF --> PF_JAEG
        PF --> PF_KIALI
        PF --> PF_PROM
    end
    
    FE -->|Traces<br/>100% Sampling| JAEG_COL
    BE -->|Traces<br/>100% Sampling| JAEG_COL
    FE -->|Logs<br/>Loguru| FILE[Log Files<br/>/var/log/*.log]
    BE -->|Logs<br/>Loguru| FILE
    
    ENV -->|Scrape<br/>:15090| PROM
    ISTD -->|Scrape<br/>:15014| PROM
    NODES -->|Scrape| PROM
    KUBE -->|Scrape| PROM
    FE -->|Metrics<br/>Custom| PROM
    BE -->|Metrics<br/>Custom| PROM
    
    PROM -->|Query API| GRAF
    PROM -->|Query API| KIALI
    JAEG_QUERY -->|Trace API| KIALI
    GRAF -.->|Embed| KIALI
    
    PF_GRAF --> GRAF
    PF_JAEG --> JAEG_QUERY
    PF_KIALI --> KIALI
    PF_PROM --> PROM
    
    style PROM fill:#E6522C
    style GRAF fill:#F46800
    style JAEG_COL fill:#60D0E4
    style JAEG_QUERY fill:#60D0E4
    style KIALI fill:#1D2632
    style ENV fill:#466BB0
```

---

## Network Architecture & Security

```mermaid
graph TB
    subgraph "External Network"
        INTERNET[Internet/localhost]
    end
    
    subgraph "Kind Docker Network"
        subgraph "Host Port Mapping"
            HP80[Host :8080]
            HP443[Host :8443]
        end
        
        subgraph "Container Network - bridge"
            subgraph "Control Plane Node"
                CP[control-plane]
                CP_80[Container :80]
                CP_443[Container :443]
                ETCD[etcd<br/>Cluster State]
                API[kube-apiserver]
                
                CP --> CP_80
                CP --> CP_443
                CP --> ETCD
                CP --> API
            end
            
            subgraph "Worker Node 1"
                W1[worker-1]
                W1_PODS[Pod Network<br/>10.244.1.0/24]
                
                W1 --> W1_PODS
            end
            
            subgraph "Worker Node 2"
                W2[worker-2]
                W2_PODS[Pod Network<br/>10.244.2.0/24]
                
                W2 --> W2_PODS
            end
        end
        
        subgraph "Service Network - 10.96.0.0/12"
            subgraph "ClusterIP Services"
                SVC_FE[frontend-service<br/>10.96.x.x:8080]
                SVC_BE[backend-service<br/>10.96.x.x:8081]
                SVC_PG_FE[postgres-frontend<br/>10.96.x.x:5432]
                SVC_PG_BE[postgres-backend<br/>10.96.x.x:5432]
                SVC_REDIS[redis<br/>10.96.x.x:6379]
            end
            
            subgraph "Istio Gateway Service"
                SVC_IG[istio-ingressgateway<br/>LoadBalancer → NodePort]
            end
        end
        
        subgraph "mTLS Security Layer"
            MTLS[Istio Mutual TLS<br/>STRICT Mode]
            CERT[Service Certificates<br/>Auto-rotated by Istiod]
            AUTHZ[Authorization Policies<br/>- frontend-authz<br/>- backend-authz]
            
            MTLS --> CERT
            MTLS --> AUTHZ
        end
        
        subgraph "Storage Layer"
            subgraph "PersistentVolumes"
                PV_FE[PV: postgres-frontend-pvc<br/>1Gi HostPath]
                PV_BE[PV: postgres-backend-pvc<br/>1Gi HostPath]
            end
        end
    end
    
    INTERNET -->|HTTP| HP80
    INTERNET -->|HTTPS| HP443
    
    HP80 --> CP_80
    HP443 --> CP_443
    
    CP_80 --> SVC_IG
    CP_443 --> SVC_IG
    
    SVC_IG -->|mTLS| SVC_FE
    SVC_FE -->|mTLS| SVC_BE
    
    SVC_FE -.-> W1_PODS
    SVC_FE -.-> W2_PODS
    SVC_BE -.-> W1_PODS
    SVC_BE -.-> W2_PODS
    
    W1_PODS -->|mTLS| SVC_FE
    W1_PODS -->|mTLS| SVC_BE
    W2_PODS -->|mTLS| SVC_FE
    W2_PODS -->|mTLS| SVC_BE
    
    W1_PODS --> SVC_PG_FE
    W1_PODS --> SVC_PG_BE
    W1_PODS --> SVC_REDIS
    W2_PODS --> SVC_PG_FE
    W2_PODS --> SVC_PG_BE
    W2_PODS --> SVC_REDIS
    
    SVC_PG_FE --> PV_FE
    SVC_PG_BE --> PV_BE
    
    MTLS -.->|Enforce| SVC_FE
    MTLS -.->|Enforce| SVC_BE
    
    API -.->|Manage| W1
    API -.->|Manage| W2
    API -.->|Manage| ETCD
    
    style HP80 fill:#4A90E2
    style HP443 fill:#4A90E2
    style SVC_IG fill:#466BB0
    style MTLS fill:#FF6B6B
    style CERT fill:#FFD93D
    style PV_FE fill:#336791
    style PV_BE fill:#336791
```

---

## Helm Release Dependencies

```mermaid
graph TB
    subgraph "Helm Repositories"
        REPO_ISTIO[istio<br/>https://istio-release.storage.googleapis.com/charts]
        REPO_PROM[prometheus-community<br/>https://prometheus-community.github.io/helm-charts]
        REPO_GRAF[grafana<br/>https://grafana.github.io/helm-charts]
        REPO_JAEG[jaegertracing<br/>https://jaegertracing.github.io/helm-charts]
        REPO_KIALI[kiali<br/>https://kiali.org/helm-charts]
        REPO_CHAOS[chaos-mesh<br/>https://charts.chaos-mesh.org]
    end
    
    subgraph "Helm Releases - istio-system namespace"
        REL_BASE[istio-base<br/>Version: 1.23.2<br/>CRDs]
        REL_ISTIOD[istiod<br/>Version: 1.23.2<br/>Control Plane]
        REL_IG[istio-ingressgateway<br/>Version: 1.23.2<br/>Gateway]
        REL_KIALI[kiali-server<br/>Latest<br/>Mesh Visualization]
    end
    
    subgraph "Helm Releases - observability namespace"
        REL_PROM[prometheus<br/>Latest<br/>Metrics Server]
        REL_GRAF[grafana<br/>Latest<br/>Dashboards]
        REL_JAEG[jaeger<br/>Latest<br/>Tracing]
    end
    
    subgraph "Helm Releases - chaos-mesh namespace"
        REL_CHAOS[chaos-mesh<br/>Version: 2.6.3<br/>Chaos Engineering]
    end
    
    subgraph "Custom Values Files"
        VAL_PROM[values-prometheus.yaml<br/>Istio Scrape Configs]
        VAL_GRAF[values-grafana.yaml<br/>Pre-loaded Dashboards]
        VAL_JAEG[values-jaeger.yaml<br/>All-in-one Config]
        VAL_KIALI[values-kiali.yaml<br/>Service Integrations]
    end
    
    REPO_ISTIO --> REL_BASE
    REPO_ISTIO --> REL_ISTIOD
    REPO_ISTIO --> REL_IG
    REPO_PROM --> REL_PROM
    REPO_GRAF --> REL_GRAF
    REPO_JAEG --> REL_JAEG
    REPO_KIALI --> REL_KIALI
    REPO_CHAOS --> REL_CHAOS
    
    REL_BASE --> REL_ISTIOD
    REL_ISTIOD --> REL_IG
    REL_ISTIOD --> REL_KIALI
    
    REL_PROM --> REL_GRAF
    REL_PROM --> REL_KIALI
    REL_JAEG --> REL_KIALI
    REL_GRAF -.-> REL_KIALI
    
    VAL_PROM -.->|Applied to| REL_PROM
    VAL_GRAF -.->|Applied to| REL_GRAF
    VAL_JAEG -.->|Applied to| REL_JAEG
    VAL_KIALI -.->|Applied to| REL_KIALI
    
    style REL_BASE fill:#466BB0
    style REL_ISTIOD fill:#466BB0
    style REL_IG fill:#466BB0
    style REL_PROM fill:#E6522C
    style REL_GRAF fill:#F46800
    style REL_JAEG fill:#60D0E4
    style REL_KIALI fill:#1D2632
    style REL_CHAOS fill:#FF6B6B
```

---

## Deployment Sequence

```mermaid
sequenceDiagram
    autonumber
    
    participant User
    participant Script as setup-cluster.sh
    participant Kind
    participant Helm
    participant K8s as Kubernetes API
    participant Istio
    
    User->>Script: ./scripts/setup-cluster.sh
    
    Script->>Kind: Create Kind cluster
    Kind->>K8s: Initialize cluster
    K8s-->>Script: Cluster ready
    
    Script->>Helm: Add Helm repositories
    Helm-->>Script: Repositories added
    
    Script->>Helm: Install istio-base (CRDs)
    Helm->>K8s: Create Istio CRDs
    K8s-->>Helm: CRDs created
    Helm-->>Script: istio-base installed
    
    Script->>Helm: Install istiod
    Helm->>K8s: Deploy Istiod control plane
    K8s-->>Helm: Deployment ready
    Helm-->>Script: istiod installed
    
    Script->>Helm: Install istio-ingressgateway
    Helm->>K8s: Deploy Ingress Gateway
    K8s-->>Helm: Gateway ready
    Helm-->>Script: Gateway installed
    
    Script->>K8s: Label namespace default<br/>istio-injection=enabled
    K8s-->>Script: Namespace labeled
    
    Script->>Helm: Install Prometheus<br/>values-prometheus.yaml
    Helm->>K8s: Deploy Prometheus
    K8s-->>Script: Prometheus ready
    
    Script->>Helm: Install Grafana<br/>values-grafana.yaml
    Helm->>K8s: Deploy Grafana<br/>Import Istio dashboards
    K8s-->>Script: Grafana ready
    
    Script->>Helm: Install Jaeger<br/>values-jaeger.yaml
    Helm->>K8s: Deploy Jaeger all-in-one
    K8s-->>Script: Jaeger ready
    
    Script->>Helm: Install Kiali<br/>values-kiali.yaml
    Helm->>K8s: Deploy Kiali<br/>Configure integrations
    K8s-->>Script: Kiali ready
    
    Script->>Helm: Install Chaos Mesh
    Helm->>K8s: Deploy Chaos Mesh
    K8s-->>Script: Chaos Mesh ready
    
    Script->>K8s: Configure Istio telemetry<br/>Point to Jaeger
    K8s-->>Script: Telemetry configured
    
    Script->>Istio: Restart Istiod
    Istio-->>Script: Config applied
    
    Script-->>User: ✅ Setup complete!
    
    Note over User,Script: Next: build-images.sh
    
    User->>Script: ./scripts/build-images.sh
    Script->>Kind: Build & load Docker images
    Kind-->>User: Images loaded
    
    Note over User,Script: Next: deploy-apps.sh
    
    User->>Script: ./scripts/deploy-apps.sh
    Script->>K8s: Deploy PostgreSQL databases
    Script->>K8s: Deploy Redis
    Script->>K8s: Deploy Backend service
    Script->>K8s: Deploy Frontend service
    Script->>K8s: Apply Istio configs<br/>(Gateway, VS, DR, mTLS)
    K8s-->>User: ✅ Applications deployed!
```

---

## Summary

This architecture demonstrates:

1. **Multi-layer Resilience**: Circuit breakers at both application (PyBreaker) and service mesh (Istio) layers
2. **Comprehensive Observability**: Helm-managed Prometheus, Grafana, Jaeger, and Kiali
3. **Zero-Trust Security**: mTLS everywhere, JWT authentication, K8s secrets
4. **Production Patterns**: HPA, proper resource limits, health checks
5. **Chaos Engineering**: Controlled failure injection with Chaos Mesh
6. **Helm Best Practices**: All infrastructure components managed as Helm releases

The system is designed for learning enterprise-grade microservices patterns while running entirely on a local machine.

