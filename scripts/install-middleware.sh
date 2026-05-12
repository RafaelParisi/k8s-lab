#!/usr/bin/env bash
# =============================================================================
# install-middleware.sh — Instala middleware com manifests diretos
# =============================================================================
# Usa manifests Kubernetes com imagens oficiais do Docker Hub ao invés
# de charts Bitnami, que removeram as imagens gratuitas do Docker Hub
# a partir de agosto/setembro 2025.
#
# Imagens usadas:
#   PostgreSQL : postgres:16-alpine       (oficial Docker Hub)
#   Redis      : redis:7.2-alpine         (oficial Docker Hub)
#   RabbitMQ   : rabbitmq:3.13-management (oficial Docker Hub)
#   MinIO      : minio/minio:latest       (oficial Docker Hub)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"

BLUE='\033[0;34m'
GREEN='\033[0;32m'
NC='\033[0m'

log()    { echo -e "${BLUE}[$(date +'%H:%M:%S')] $1${NC}"; }
log_ok() { echo -e "${GREEN}[$(date +'%H:%M:%S')] ✅ $1${NC}"; }

wait_ready() {
  local resource=$1
  local ns=$2
  log "Aguardando $resource ficar pronto..."
  kubectl rollout status "$resource" -n "$ns" --timeout=300s
}

# Remover releases Bitnami com falha se existirem
for release in rabbitmq postgresql redis minio; do
  if helm status "$release" -n middleware &>/dev/null; then
    log "Removendo release Bitnami '$release' com falha..."
    helm uninstall "$release" -n middleware 2>/dev/null || true
  fi
done

# Aguarda remoção dos pods
sleep 5

# =============================================================================
# Aplicar todos os manifests de middleware
# =============================================================================
log "Aplicando manifests de middleware..."
kubectl apply -f "$LAB_DIR/manifests/middleware/"
log_ok "Manifests aplicados"

# =============================================================================
# Aguardar cada serviço ficar pronto
# =============================================================================
log "Aguardando PostgreSQL..."
kubectl rollout status statefulset/postgresql -n middleware --timeout=180s
log_ok "PostgreSQL pronto"

log "Aguardando Redis..."
kubectl rollout status statefulset/redis -n middleware --timeout=120s
log_ok "Redis pronto"

log "Aguardando RabbitMQ..."
kubectl rollout status statefulset/rabbitmq -n middleware --timeout=180s
log_ok "RabbitMQ pronto"

log "Aguardando MinIO..."
kubectl rollout status statefulset/minio -n middleware --timeout=180s
log_ok "MinIO pronto"

# =============================================================================
# Verificação final
# =============================================================================
echo ""
log_ok "Middleware instalado!"
kubectl get pods -n middleware
echo ""
echo "Acesse:"
echo "  RabbitMQ: http://rabbitmq.lab.local (admin/admin123)"
echo "  MinIO:    http://minio.lab.local    (minioadmin/minio123)"
