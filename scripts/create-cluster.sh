#!/usr/bin/env bash
# =============================================================================
# create-cluster.sh — Cria o cluster kind completo
# =============================================================================
# Este script:
# 1. Verifica pré-requisitos
# 2. Cria um registry Docker local (container separado)
# 3. Cria o cluster kind com configuração customizada
# 4. Conecta o registry à rede do kind
# 5. Instala o Local Path Provisioner (storage)
# 6. Adiciona entradas no /etc/hosts
# 7. Adiciona repositórios Helm
#
# Diferenças em relação ao k3d:
# - Registry é um container Docker separado (não embutido)
# - Storage provisioner precisa ser instalado manualmente
# - Ingress usa hostPort no control-plane (não LoadBalancer externo)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"

# Cores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log()      { echo -e "${BLUE}[$(date +'%H:%M:%S')] $1${NC}"; }
log_ok()   { echo -e "${GREEN}[$(date +'%H:%M:%S')] ✅ $1${NC}"; }
log_warn() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] ⚠️  $1${NC}"; }
log_err()  { echo -e "${RED}[$(date +'%H:%M:%S')] ❌ $1${NC}"; exit 1; }

CLUSTER_NAME="devops-lab"
REGISTRY_NAME="registry.localhost"
REGISTRY_PORT="5050"
# O contexto do kind tem o prefixo "kind-"
KUBE_CONTEXT="kind-${CLUSTER_NAME}"

# =============================================================================
# Verificar pré-requisitos básicos
# =============================================================================
log "Verificando pré-requisitos..."

for tool in docker kind kubectl helm; do
  if ! command -v "$tool" &>/dev/null; then
    log_err "$tool não encontrado. Execute 'make check-prereqs' para detalhes."
  fi
done

if ! docker info &>/dev/null; then
  log_err "Docker não está rodando. Inicie o Docker primeiro."
fi

log_ok "Pré-requisitos OK"

# =============================================================================
# Criar diretório de dados persistentes no host
# =============================================================================
log "Criando diretório de dados persistentes..."
mkdir -p /tmp/kind-lab-data
log_ok "Diretório /tmp/kind-lab-data criado"

# =============================================================================
# Verificar se cluster já existe
# =============================================================================
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
  log_warn "Cluster '${CLUSTER_NAME}' já existe."
  read -p "Deseja recriar? (s/N): " -n 1 -r
  echo
  if [[ $REPLY =~ ^[Ss]$ ]]; then
    log "Deletando cluster existente..."
    kind delete cluster --name "$CLUSTER_NAME"
    log_ok "Cluster deletado"
  else
    log "Mantendo cluster existente. Pulando criação."
    kubectl config use-context "$KUBE_CONTEXT"
    exit 0
  fi
fi

# =============================================================================
# Criar registry Docker local
# =============================================================================
# O kind não tem registry embutido. Criamos um container Docker separado
# que funciona como registry e depois conectamos à rede do kind.
# =============================================================================
log "Configurando registry Docker local..."

# Verifica se o registry já existe
if docker inspect "${REGISTRY_NAME}" &>/dev/null; then
  log_warn "Registry '${REGISTRY_NAME}' já existe, reutilizando."
else
  log "Criando container de registry em 0.0.0.0:${REGISTRY_PORT}..."
  # IMPORTANTE: usar 0.0.0.0 (não 127.0.0.1) para que os nodes kind
  # consigam acessar via IP da rede Docker
  docker run -d \
    --name "${REGISTRY_NAME}" \
    --restart=always \
    -p "0.0.0.0:${REGISTRY_PORT}:5000" \
    registry:2
  log_ok "Registry criado"
fi

# =============================================================================
# Criar o cluster kind
# =============================================================================
log "Criando cluster kind '${CLUSTER_NAME}'..."
log "Isso pode levar alguns minutos na primeira vez (download de imagens)..."

kind create cluster \
  --name "$CLUSTER_NAME" \
  --config "$LAB_DIR/clusters/kind-config.yaml"

log_ok "Cluster '${CLUSTER_NAME}' criado com sucesso!"

# Garante que o contexto correto está ativo
kubectl config use-context "$KUBE_CONTEXT"

# =============================================================================
# Conectar o registry à rede do kind
# =============================================================================
# Os nodes do kind precisam conseguir resolver e acessar o registry.
# Conectamos o container do registry à rede Docker do kind.
# =============================================================================
log "Conectando registry à rede do kind..."

KIND_NETWORK="kind"

# Conecta o registry à rede do kind (ignora erro se já estiver conectado)
docker network connect "${KIND_NETWORK}" "${REGISTRY_NAME}" 2>/dev/null || \
  log_warn "Registry já conectado à rede '${KIND_NETWORK}'"

# Cria um ConfigMap que documenta o registry para ferramentas que o consultam
# (padrão recomendado pela comunidade kind)
kubectl apply -f - <<EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: local-registry-hosting
  namespace: kube-public
  annotations:
    description: "Registry local para o lab kind"
data:
  localRegistryHosting.v1: |
    host: "${REGISTRY_NAME}:${REGISTRY_PORT}"
    help: "https://kind.sigs.k8s.io/docs/user/local-registry/"
EOF

log_ok "Registry conectado à rede do kind"

# =============================================================================
# Corrigir o mirror do containerd para usar o IP interno do registry
# =============================================================================
# O kind-config.yaml usa "registry.localhost:5050" como placeholder.
# Dentro dos nodes, esse hostname resolve para IPv6, causando connection refused.
# Aqui substituímos pelo IP IPv4 real do registry na rede kind + porta interna 5000.
# =============================================================================
log "Corrigindo mirror do containerd nos nodes..."

REGISTRY_IP=$(docker inspect "${REGISTRY_NAME}" \
  --format "{{(index .NetworkSettings.Networks \"${KIND_NETWORK}\").IPAddress}}" 2>/dev/null)

if [ -z "$REGISTRY_IP" ]; then
  log_warn "Não foi possível obter o IP do registry. Mirror pode não funcionar."
else
  log "IP do registry na rede kind: ${REGISTRY_IP}"

  for node in $(kind get nodes --name "$CLUSTER_NAME" 2>/dev/null); do
    docker exec "$node" bash -c "
      # Substitui o endpoint do mirror pelo IP interno (porta 5000 = porta interna do container)
      sed -i 's|endpoint = \[\"http://registry.localhost:${REGISTRY_PORT}\"\]|endpoint = [\"http://${REGISTRY_IP}:5000\"]|g' \
        /etc/containerd/config.toml
      # Atualiza também o bloco de configs TLS
      sed -i 's|\"registry.localhost:${REGISTRY_PORT}\"|\"${REGISTRY_IP}:5000\"|g' \
        /etc/containerd/config.toml
      # Adiciona mirror para registry.localhost:5050 → IP:5000
      if ! grep -q 'registry.localhost:${REGISTRY_PORT}' /etc/containerd/config.toml; then
        sed -i '/\[plugins.\"io.containerd.grpc.v1.cri\".registry.mirrors\]/a\\        [plugins.\"io.containerd.grpc.v1.cri\".registry.mirrors.\"registry.localhost:${REGISTRY_PORT}\"]\n          endpoint = [\"http://${REGISTRY_IP}:5000\"]' \
          /etc/containerd/config.toml
      fi
      systemctl restart containerd
    " 2>/dev/null
    log_ok "Mirror corrigido no node: $node"
  done

  sleep 5
  log_ok "Mirrors do containerd atualizados para http://${REGISTRY_IP}:5000"
fi

# =============================================================================
# Aguardar nodes ficarem prontos
# =============================================================================
log "Aguardando nodes ficarem prontos..."
kubectl wait --for=condition=Ready nodes --all --timeout=180s
log_ok "Todos os nodes estão prontos"

kubectl get nodes -o wide

# =============================================================================
# Instalar Local Path Provisioner (storage)
# =============================================================================
# O kind não inclui um storage provisioner por padrão.
# O Local Path Provisioner do Rancher é leve e funciona bem para labs.
# Ele cria PVs usando diretórios locais nos nodes.
# =============================================================================
log "Instalando Local Path Provisioner..."

kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/v0.0.26/deploy/local-path-storage.yaml

# Aguarda o provisioner ficar pronto
kubectl rollout status deployment/local-path-provisioner \
  -n local-path-storage \
  --timeout=120s

# Aplica a StorageClass customizada do lab (marca como default)
kubectl apply -f "$LAB_DIR/manifests/storage/local-storage.yaml"

log_ok "Local Path Provisioner instalado"

# =============================================================================
# Adicionar repositórios Helm
# =============================================================================
log "Adicionando repositórios Helm..."

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana              https://grafana.github.io/helm-charts
helm repo add ingress-nginx        https://kubernetes.github.io/ingress-nginx
helm repo add cert-manager         https://charts.jetstack.io
helm repo add kedacore             https://kedacore.github.io/charts
helm repo add argo                 https://argoproj.github.io/argo-helm
helm repo add bitnami              https://charts.bitnami.com/bitnami
helm repo add metrics-server       https://kubernetes-sigs.github.io/metrics-server/
helm repo add jaegertracing        https://jaegertracing.github.io/helm-charts
helm repo add open-telemetry       https://open-telemetry.github.io/opentelemetry-helm-charts

helm repo update

log_ok "Repositórios Helm adicionados e atualizados"

# =============================================================================
# Adicionar entradas no /etc/hosts
# =============================================================================
log "Configurando /etc/hosts..."
bash "$SCRIPT_DIR/add-hosts.sh"

# =============================================================================
# Verificar e configurar registry inseguro no Docker daemon
# =============================================================================
log "Verificando configuração de registry inseguro no Docker..."

DAEMON_JSON="/etc/docker/daemon.json"
REGISTRY_ENTRY="registry.localhost:5050"

if docker info 2>/dev/null | grep -q "$REGISTRY_ENTRY"; then
  log_ok "Registry inseguro já configurado no Docker daemon"
else
  log_warn "Registry inseguro NÃO configurado. Configurando agora (requer sudo)..."

  # Cria ou atualiza o daemon.json
  if [ -f "$DAEMON_JSON" ]; then
    # Arquivo existe — adiciona a entrada via jq se disponível
    if command -v jq &>/dev/null; then
      sudo jq --arg reg "$REGISTRY_ENTRY" \
        '.["insecure-registries"] = ((.["insecure-registries"] // []) + [$reg] | unique)' \
        "$DAEMON_JSON" | sudo tee "$DAEMON_JSON.tmp" > /dev/null
      sudo mv "$DAEMON_JSON.tmp" "$DAEMON_JSON"
    else
      log_warn "jq não encontrado. Adicione manualmente ao $DAEMON_JSON:"
      log_warn '  {"insecure-registries": ["registry.localhost:5050"]}'
    fi
  else
    # Arquivo não existe — cria do zero
    sudo tee "$DAEMON_JSON" > /dev/null << EOF
{
  "insecure-registries": [
    "registry.localhost:5050",
    "127.0.0.1:5050"
  ]
}
EOF
  fi

  log "Recarregando Docker daemon..."
  sudo systemctl reload docker 2>/dev/null || sudo systemctl restart docker 2>/dev/null || true
  sleep 3

  if docker info 2>/dev/null | grep -q "$REGISTRY_ENTRY"; then
    log_ok "Registry inseguro configurado com sucesso"
  else
    log_warn "Não foi possível configurar automaticamente."
    log_warn "Execute manualmente e reinicie o Docker:"
    log_warn "  sudo tee /etc/docker/daemon.json <<'EOF'"
    log_warn '  {"insecure-registries":["registry.localhost:5050"]}'
    log_warn "  EOF"
    log_warn "  sudo systemctl restart docker"
  fi
fi

# =============================================================================
# Resumo
# =============================================================================
echo ""
echo -e "${GREEN}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║  ✅ Cluster kind criado com sucesso!                     ║${NC}"
echo -e "${GREEN}║                                                          ║${NC}"
echo -e "${GREEN}║  Contexto: kind-devops-lab                               ║${NC}"
echo -e "${GREEN}║  Registry: ${REGISTRY_NAME}:${REGISTRY_PORT}                    ║${NC}"
echo -e "${GREEN}║                                                          ║${NC}"
echo -e "${GREEN}║  Próximo passo: make install-base                        ║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════════════════════════╝${NC}"
echo ""

kubectl cluster-info --context "$KUBE_CONTEXT"

# =============================================================================
# Verificar registry local
# =============================================================================
log "Verificando registry local..."
sleep 2

if curl -s "http://${REGISTRY_NAME}:${REGISTRY_PORT}/v2/_catalog" &>/dev/null; then
  log_ok "Registry local acessível em http://${REGISTRY_NAME}:${REGISTRY_PORT}"
else
  log_warn "Registry local pode não estar acessível ainda. Verifique após o setup."
fi
