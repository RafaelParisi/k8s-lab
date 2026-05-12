# 🏗️ Arquitetura do Laboratório

## Visão Geral

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         kind Cluster (Docker)                           │
│                                                                         │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │                    NGINX Ingress Controller                      │   │
│  │  (hostPort 80/443 no control-plane → mapeado para 127.0.0.1)   │   │
│  │  grafana.lab.local  prometheus.lab.local  jaeger.lab.local      │   │
│  │  argocd.lab.local   rabbitmq.lab.local    api.lab.local         │   │
│  └──────────────────────────┬──────────────────────────────────────┘   │
│                             │                                           │
│  ┌──────────────────────────▼──────────────────────────────────────┐   │
│  │                    Namespace: apps                               │   │
│  │                                                                  │   │
│  │  ┌───────────┐  ┌────────────┐  ┌────────────┐  ┌──────────┐  │   │
│  │  │ api-node  │  │producer-go │  │worker-python│  │consumer  │  │   │
│  │  │ (Node.js) │  │   (Go)     │  │  (Python)  │  │ (Python) │  │   │
│  │  │ KEDA:2-20 │  │ 1 réplica  │  │ KEDA: 0-10 │  │KEDA:0-5  │  │   │
│  │  └─────┬─────┘  └─────┬──────┘  └─────┬──────┘  └────┬─────┘  │   │
│  │        │               │               │               │         │   │
│  └────────┼───────────────┼───────────────┼───────────────┼─────────┘  │
│           │               │               │               │             │
│  ┌────────▼───────────────▼───────────────▼───────────────▼─────────┐  │
│  │                    Namespace: middleware                           │  │
│  │  ┌──────────┐  ┌──────────┐  ┌──────────────┐  ┌──────────┐    │  │
│  │  │PostgreSQL│  │  Redis   │  │   RabbitMQ   │  │  MinIO   │    │  │
│  │  │postgres: │  │redis:    │  │rabbitmq:     │  │minio/    │    │  │
│  │  │16-alpine │  │7.2-alpine│  │3.13-mgmt     │  │minio     │    │  │
│  │  └──────────┘  └──────────┘  └──────────────┘  └──────────┘    │  │
│  └───────────────────────────────────────────────────────────────────┘  │
│                                                                         │
│  ┌──────────────────────────────────────────────────────────────────┐   │
│  │  monitoring: Prometheus + Grafana + AlertManager + OTel Collector│   │
│  │  logging:    Loki + Promtail                                      │   │
│  │  tracing:    Jaeger                                               │   │
│  │  keda:       KEDA Operator                                        │   │
│  │  argocd:     ArgoCD                                               │   │
│  └──────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────┘
```

## Fluxo de Dados

### Fluxo de Requisição HTTP

```
Cliente → NGINX Ingress → api-node Service → api-node Pod
                                                    │
                                          ┌─────────┼─────────┐
                                          ▼         ▼         ▼
                                       Redis    PostgreSQL  RabbitMQ
                                      (cache)   (dados)    (eventos)
                                                              │
                                                    ┌─────────▼─────────┐
                                                    │  worker-python     │
                                                    │  (processa evento) │
                                                    └───────────────────┘
```

### Fluxo de Métricas

```
Pods (prom-client) → /metrics endpoint
                          │
                    Prometheus (scrape a cada 15s)
                          │
                    ┌─────┴──────┐
                    ▼            ▼
                 Grafana    AlertManager
               (dashboards)  (alertas)
```

### Fluxo de Logs

```
Pods (stdout/stderr)
        │
   Promtail (DaemonSet — lê logs do filesystem do node)
        │
      Loki (armazena e indexa)
        │
   Grafana (visualiza com LogQL)
```

### Fluxo de Traces

```
Pods (OTel SDK) → OTel Collector → Jaeger
                       │
                  (processa, enriquece com metadados K8s)
```

### Fluxo de Autoscaling

```
RabbitMQ (fila crescendo)
        │
   KEDA (monitora a fila a cada 5s)
        │
   HPA (ajusta réplicas)
        │
   Kubernetes Scheduler (cria/remove pods)
```

## Namespaces

| Namespace | Propósito | Componentes |
|---|---|---|
| `apps` | Aplicações de teste | api-node, worker-python, producer-go, consumer-python |
| `middleware` | Infraestrutura de dados | PostgreSQL, Redis, RabbitMQ, MinIO |
| `monitoring` | Observability de métricas | Prometheus, Grafana, AlertManager, OTel Collector |
| `logging` | Centralização de logs | Loki, Promtail |
| `tracing` | Distributed tracing | Jaeger |
| `argocd` | GitOps | ArgoCD |
| `keda` | Event-driven autoscaling | KEDA Operator |
| `ingress-nginx` | Ingress Controller | NGINX Ingress |
| `cert-manager` | Gerenciamento de certificados TLS | Cert-Manager |
| `local-path-storage` | Storage provisioner | Local Path Provisioner |

## Notas sobre o Registry Local (kind)

O kind não tem registry embutido. O setup cria um container Docker separado:

```
Host
├── registry.localhost:5050  ← container Docker (registry:2)
│   └── conectado à rede Docker "kind"
└── kind-devops-lab
    ├── control-plane  ← consegue resolver registry.localhost via rede kind
    ├── worker         ← idem
    └── worker         ← idem
```

O `containerdConfigPatches` no `kind-config.yaml` configura o containerd
de cada node para aceitar o registry inseguro (HTTP) em `registry.localhost:5050`.

**Alternativa sem registry:** `kind load docker-image <imagem> --name devops-lab`
copia a imagem diretamente para os nodes via tarball — mais rápido para
desenvolvimento, mas não simula o fluxo real de produção.

## Decisões de Design

### Por que kind?
- Usa imagens oficiais do Kubernetes (kubeadm) — mais fiel a um cluster real
- Suporte a múltiplos nodes em Docker
- Amplamente usado em CI/CD (GitHub Actions, etc.)
- Compatível com kubectl e helm padrão
- Mantido pela SIG Testing do Kubernetes

### Por que kind ao invés de k3d/k3s?
- k3s é uma distribuição leve do Kubernetes com componentes substituídos
- kind usa o Kubernetes upstream sem modificações
- Melhor para estudar comportamentos que seriam idênticos em produção
- Registry local requer um container separado (mais explícito e educativo)

### Por que KEDA ao invés de apenas HPA?
- HPA só escala baseado em CPU/memória
- KEDA escala baseado em eventos externos (filas, métricas customizadas)
- KEDA pode escalar para ZERO (economiza recursos)
- 60+ scalers disponíveis (RabbitMQ, Kafka, SQS, Prometheus, etc.)

### Por que Loki ao invés de Elasticsearch?
- Muito mais leve em recursos
- Não indexa o conteúdo dos logs (só os labels)
- Integração nativa com Grafana
- Suficiente para a maioria dos casos de uso

### Por que OpenTelemetry?
- Padrão aberto e vendor-neutral
- Uma SDK para métricas, logs e traces
- Compatível com Prometheus, Jaeger, Zipkin, etc.
- Futuro da observability

### Por que imagens oficiais ao invés de Bitnami?
- A Bitnami removeu as imagens gratuitas do Docker Hub em 2025
- Imagens oficiais são mantidas pelos próprios projetos
- Mais estáveis e sem dependência de terceiros para tags específicas
