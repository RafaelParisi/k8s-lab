#!/usr/bin/env bash
# =============================================================================
# install-argocd.sh — Instala ArgoCD para GitOps
# =============================================================================
# ArgoCD é uma ferramenta de GitOps que sincroniza o estado do cluster
# com o que está definido em repositórios Git.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"

BLUE='\033[0;34m'
GREEN='\033[0;32m'
NC='\033[0m'

log()    { echo -e "${BLUE}[$(date +'%H:%M:%S')] $1${NC}"; }
log_ok() { echo -e "${GREEN}[$(date +'%H:%M:%S')] ✅ $1${NC}"; }

# =============================================================================
# Instalar ArgoCD
# =============================================================================
log "Instalando ArgoCD..."

helm upgrade --install argocd argo/argo-cd \
  --namespace argocd \
  --create-namespace \
  --values "$LAB_DIR/helm-values/argocd.yaml" \
  --wait \
  --timeout 10m

log_ok "ArgoCD instalado"

# =============================================================================
# Configurar Ingress para ArgoCD
# =============================================================================
# O Ingress é criado automaticamente pelo chart via server.ingress.enabled=true
# no helm-values/argocd.yaml — não há arquivo manual para aplicar.

# =============================================================================
# Aplicar Applications do ArgoCD
# =============================================================================
log "Aplicando Applications do ArgoCD..."
kubectl apply -f "$LAB_DIR/gitops/applications/"
log_ok "Applications aplicadas"

# =============================================================================
# Obter senha inicial
# =============================================================================
log "Aguardando ArgoCD ficar pronto..."
kubectl rollout status deployment/argocd-server -n argocd --timeout=300s

ARGOCD_PASSWORD=$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 --decode)

echo ""
log_ok "ArgoCD instalado com sucesso!"
echo ""
echo "╔══════════════════════════════════════════════════════════╗"
echo "║  ArgoCD Credenciais                                      ║"
echo "║  URL:  http://argocd.lab.local                           ║"
echo "║  User: admin                                             ║"
echo "║  Pass: $ARGOCD_PASSWORD"
echo "╚══════════════════════════════════════════════════════════╝"
