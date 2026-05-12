# 🚀 DevOps/Platform Engineering Lab — v1.0

Ambiente completo de laboratório local para estudos práticos de:

- **Kubernetes** (kind — Kubernetes IN Docker)
- **Observability** (Prometheus, Grafana, Loki, Jaeger, OpenTelemetry)
- **Autoscaling** (KEDA, HPA)
- **GitOps** (ArgoCD)
- **Chaos Engineering**
- **Load Testing** (k6)

---

## 📋 Pré-requisitos

| Ferramenta | Versão mínima | Instalação |
|---|---|---|
| Docker | 20.10 | https://docs.docker.com/get-docker/ |
| kind | 0.22 | https://kind.sigs.k8s.io/docs/user/quick-start/ |
| kubectl | 1.25 | https://kubernetes.io/docs/tasks/tools/ |
| helm | 3.10 | https://helm.sh/docs/intro/install/ |
| make | qualquer | `apt install make` / `brew install make` |
| jq | qualquer | `apt install jq` / `brew install jq` |

### Instalar kind

```bash
# Linux (amd64)
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.22.0/kind-linux-amd64
chmod +x ./kind && sudo mv ./kind /usr/local/bin/kind

# macOS
brew install kind

# Windows
choco install kind
```

### ⚠️ Usuários WSL

O cluster roda no WSL mas é acessível pelo Windows. Após o setup:

```bash
# Ver o IP do WSL e instruções de acesso
bash scripts/wsl-info.sh
```

Execute o script PowerShell (como Administrador) para configurar o `hosts` do Windows:
```
scripts\update-windows-hosts.ps1
```

> O IP do WSL muda a cada reinicialização — rode o script novamente quando isso acontecer.

---

## 🚀 Quick Start

```bash
# 1. Verificar pré-requisitos
make check-prereqs

# 2. Criar o cluster e instalar tudo (≈ 15 minutos)
make setup

# 3. Verificar status
make status

# 4. Acessar dashboards
make open-dashboards
```

> **Nota:** O setup cria automaticamente um registry Docker local
> (`registry.localhost:5050`), faz o build das imagens das aplicações
> e as publica no registry.

---

## 🌐 Endpoints

| Serviço | URL | Credenciais |
|---|---|---|
| Grafana | http://grafana.lab.local | admin / admin123 |
| Prometheus | http://prometheus.lab.local | — |
| AlertManager | http://alertmanager.lab.local | — |
| Jaeger | http://jaeger.lab.local | — |
| ArgoCD | http://argocd.lab.local | admin / `make argocd-password` |
| RabbitMQ | http://rabbitmq.lab.local | admin / admin123 |
| MinIO | http://minio.lab.local | minioadmin / minio123 |
| API Node.js | http://api.lab.local | — |

---

## 🗂️ Estrutura do Projeto

```
lab/
├── clusters/              # Configuração do cluster kind
│   └── kind-config.yaml
├── helm-values/           # Values customizados para Helm
│   ├── prometheus-stack.yaml
│   ├── loki.yaml
│   ├── promtail.yaml
│   ├── jaeger.yaml
│   ├── otel-collector.yaml
│   └── argocd.yaml
├── manifests/             # YAMLs do Kubernetes
│   ├── namespaces/        # Namespaces organizados
│   ├── rbac/              # ServiceAccounts, Roles, ClusterRoles
│   ├── storage/           # StorageClass local
│   ├── middleware/        # PostgreSQL, Redis, RabbitMQ, MinIO (imagens oficiais)
│   ├── apps/              # api-node, worker-python, producer-go, consumer-python
│   ├── autoscaling/       # KEDA ScaledObjects
│   ├── monitoring/        # ServiceMonitors e PrometheusRules
│   ├── network/           # Ingress e NetworkPolicies
│   └── cert-manager/      # ClusterIssuer self-signed
├── apps/                  # Código-fonte das aplicações
│   ├── api-node/          # API REST Node.js + OpenTelemetry
│   ├── worker-python/     # Worker RabbitMQ (push/basic_consume)
│   ├── producer-go/       # Producer de fila em Go
│   └── consumer-python/   # Consumer RabbitMQ (polling/basic_get)
├── observability/
│   ├── dashboards/        # ConfigMaps com dashboards Grafana
│   └── alerts/            # PrometheusRules customizadas
├── scripts/               # Scripts de automação
├── load-tests/            # Scripts k6
├── chaos/                 # Experimentos de chaos engineering
├── gitops/                # ArgoCD Applications
└── docs/                  # Documentação e laboratórios
    ├── architecture.md
    ├── how-it-works.md
    ├── troubleshooting.md
    ├── useful-commands.md
    └── labs/
        ├── lab-01-keda-rabbitmq.md
        ├── lab-02-observability.md
        ├── lab-03-chaos.md
        ├── lab-04-gitops-argocd.md
        └── lab-05-troubleshooting.md
```

---

## 🔧 Comandos Principais

```bash
make help                              # Lista todos os comandos disponíveis
make check-prereqs                     # Verifica pré-requisitos
make setup                             # Setup completo (cluster + tudo)
make status                            # Status geral do cluster
make destroy                           # Destroi o cluster completamente

# Aplicações
make logs APP=api-node                 # Logs de uma aplicação
make scale APP=worker-python REPLICAS=5  # Escalar manualmente
make restart APP=api-node              # Rolling restart

# Observabilidade
make grafana-password                  # Senha do Grafana
make argocd-password                   # Senha do ArgoCD
make rabbitmq-queue-size               # Tamanho das filas

# Testes de carga
make load-test                         # Teste básico (10 VUs, 2 min)
make load-test-heavy                   # Teste pesado (100 VUs, 5 min)
make load-test-spike                   # Teste de spike

# Chaos Engineering
make chaos-kill-pod                    # Mata pod aleatório
make chaos-memory                      # Simula memory leak
make chaos-cpu                         # Simula CPU stress
make chaos-db                          # Derruba o banco

# Port-forwards (acesso direto sem Ingress)
make port-forward-grafana              # localhost:3000
make port-forward-prometheus           # localhost:9090
make port-forward-jaeger               # localhost:16686
make port-forward-argocd               # localhost:8080
```

---

## 🏗️ Arquitetura

Veja [docs/architecture.md](docs/architecture.md) para diagramas detalhados.

**Stack resumida:**

| Camada | Componentes |
|---|---|
| Cluster | kind (1 control-plane + 2 workers) |
| Ingress | NGINX Ingress Controller (hostPort) |
| Observability | Prometheus + Grafana + Loki + Promtail + Jaeger + OTel Collector |
| Autoscaling | KEDA (RabbitMQ scaler) + HPA (CPU/RPS) |
| GitOps | ArgoCD |
| Middleware | PostgreSQL 16 + Redis 7.2 + RabbitMQ 3.13 + MinIO |
| Apps | api-node (Node.js) + worker-python + producer-go + consumer-python |

---

## 📚 Laboratórios Práticos

| Lab | Tema | Arquivo |
|---|---|---|
| Lab 01 | Autoscaling com KEDA e RabbitMQ | [docs/labs/lab-01-keda-rabbitmq.md](docs/labs/lab-01-keda-rabbitmq.md) |
| Lab 02 | Observabilidade ponta a ponta | [docs/labs/lab-02-observability.md](docs/labs/lab-02-observability.md) |
| Lab 03 | Chaos Engineering e resiliência | [docs/labs/lab-03-chaos.md](docs/labs/lab-03-chaos.md) |
| Lab 04 | GitOps com ArgoCD | [docs/labs/lab-04-gitops-argocd.md](docs/labs/lab-04-gitops-argocd.md) |
| Lab 05 | Troubleshooting avançado | [docs/labs/lab-05-troubleshooting.md](docs/labs/lab-05-troubleshooting.md) |

---

## ⚠️ Notas Importantes

### Imagens Docker
O middleware usa imagens **oficiais do Docker Hub** (não Bitnami):
- PostgreSQL: `postgres:16-alpine`
- Redis: `redis:7.2-alpine`
- RabbitMQ: `rabbitmq:3.13-management`
- MinIO: `minio/minio:latest`

As imagens Bitnami foram removidas do Docker Hub gratuito em 2025.

### Registry Local
O registry `registry.localhost:5050` é um container Docker separado.
Os nodes kind acessam via IP interno (`172.18.x.x:5000`).
Se o registry parar: `docker start registry.localhost`

### Contexto kubectl
O contexto do kind é `kind-devops-lab`:
```bash
kubectl config use-context kind-devops-lab
```
