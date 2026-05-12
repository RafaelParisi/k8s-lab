#!/usr/bin/env bash
# =============================================================================
# install-base.sh — Instala componentes base do cluster
# =============================================================================
# Instala:
# - Namespaces organizados
# - RBAC básico
# - NGINX Ingress Controller
# - Cert-Manager
# - Metrics Server
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"

BLUE='\033[0;34m'
GREEN='\033[0;32m'
NC='\033[0m'

log()    { echo -e "${BLUE}[$(date +'%H:%M:%S')] $1${NC}"; }
log_ok() { echo -e "${GREEN}[$(date +'%H:%M:%S')] ✅ $1${NC}"; }

wait_for_deployment() {
  local ns=$1
  local deploy=$2
  log "Aguardando deployment $deploy no namespace $ns..."
  kubectl rollout status deployment/"$deploy" -n "$ns" --timeout=300s
  log_ok "$deploy pronto"
}

# =============================================================================
# 1. Criar Namespaces
# =============================================================================
log "Criando namespaces..."
kubectl apply -f "$LAB_DIR/manifests/namespaces/"
log_ok "Namespaces criados"

# =============================================================================
# 2. Aplicar RBAC
# =============================================================================
log "Aplicando RBAC..."
kubectl apply -f "$LAB_DIR/manifests/rbac/"
log_ok "RBAC aplicado"

# =============================================================================
# 3. Instalar Metrics Server
# =============================================================================
# Usamos o chart oficial do kubernetes-sigs (não o bitnami).
# No kind, o kubelet não tem TLS verificável, então --kubelet-insecure-tls
# é obrigatório. Sem isso o metrics-server não consegue coletar métricas
# e o HPA não funciona.
# =============================================================================
log "Instalando Metrics Server (chart oficial kubernetes-sigs)..."

# Adiciona o repo oficial se ainda não existir
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/ 2>/dev/null || true
helm repo update metrics-server

helm upgrade --install metrics-server metrics-server/metrics-server \
  --namespace kube-system \
  --set args[0]="--kubelet-insecure-tls" \
  --set args[1]="--kubelet-preferred-address-types=InternalIP" \
  --wait \
  --timeout 5m

log_ok "Metrics Server instalado"

# =============================================================================
# 4. Instalar NGINX Ingress Controller
# =============================================================================
log "Instalando NGINX Ingress Controller..."
helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
  --namespace ingress-nginx \
  --create-namespace \
  --values "$LAB_DIR/helm-values/ingress-nginx.yaml" \
  --wait \
  --timeout 5m

log_ok "NGINX Ingress instalado"

# =============================================================================
# 5. Instalar Cert-Manager
# =============================================================================
log "Instalando Cert-Manager..."
helm upgrade --install cert-manager cert-manager/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --set installCRDs=true \
  --wait \
  --timeout 5m

# Aguardar webhooks ficarem prontos
sleep 10

# Criar ClusterIssuer self-signed para lab
kubectl apply -f "$LAB_DIR/manifests/cert-manager/"
log_ok "Cert-Manager instalado"

# =============================================================================
# Verificação final
# =============================================================================
echo ""
log_ok "Componentes base instalados!"
kubectl get pods -n ingress-nginx
kubectl get pods -n cert-manager
kubectl get pods -n kube-system | grep metrics-server
