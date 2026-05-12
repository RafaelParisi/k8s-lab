#!/usr/bin/env bash
# =============================================================================
# deploy-apps.sh — Build e deploy das aplicações de teste (kind)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"

BLUE='\033[0;34m'
GREEN='\033[0;32m'
NC='\033[0m'

log()    { echo -e "${BLUE}[$(date +'%H:%M:%S')] $1${NC}"; }
log_ok() { echo -e "${GREEN}[$(date +'%H:%M:%S')] ✅ $1${NC}"; }

REGISTRY="registry.localhost:5050"

# =============================================================================
# Build e push das imagens
# =============================================================================
log "Fazendo build das imagens..."

# API Node.js
log "Building api-node..."
docker build -t "$REGISTRY/api-node:latest" "$LAB_DIR/apps/api-node/"
docker push "$REGISTRY/api-node:latest"
log_ok "api-node buildada e enviada"

# Worker Python
log "Building worker-python..."
docker build -t "$REGISTRY/worker-python:latest" "$LAB_DIR/apps/worker-python/"
docker push "$REGISTRY/worker-python:latest"
log_ok "worker-python buildada e enviada"

# Producer Go
log "Building producer-go..."
docker build -t "$REGISTRY/producer-go:latest" "$LAB_DIR/apps/producer-go/"
docker push "$REGISTRY/producer-go:latest"
log_ok "producer-go buildada e enviada"

# Consumer Python
log "Building consumer-python..."
docker build -t "$REGISTRY/consumer-python:latest" "$LAB_DIR/apps/consumer-python/"
docker push "$REGISTRY/consumer-python:latest"
log_ok "consumer-python buildada e enviada"

# =============================================================================
# Deploy das aplicações
# =============================================================================
log "Fazendo deploy das aplicações..."
kubectl apply -f "$LAB_DIR/manifests/apps/"
log_ok "Aplicações deployadas"

# =============================================================================
# Aplicar ScaledObjects do KEDA
# =============================================================================
log "Aplicando ScaledObjects do KEDA..."
kubectl apply -f "$LAB_DIR/manifests/autoscaling/"
log_ok "ScaledObjects aplicados"

# =============================================================================
# Configurar Ingress para apps
# =============================================================================
log "Configurando Ingress para apps..."
kubectl apply -f "$LAB_DIR/manifests/network/ingress-apps.yaml"
log_ok "Ingress configurado"

# =============================================================================
# Aguardar apps ficarem prontas
# =============================================================================
log "Aguardando aplicações ficarem prontas..."
kubectl rollout status deployment/api-node -n apps --timeout=120s
kubectl rollout status deployment/producer-go -n apps --timeout=120s
log_ok "Aplicações prontas"

echo ""
log_ok "Aplicações deployadas com sucesso!"
kubectl get pods -n apps
echo ""
echo "Acesse: http://api.lab.local"
