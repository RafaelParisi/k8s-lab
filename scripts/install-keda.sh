#!/usr/bin/env bash
# =============================================================================
# install-keda.sh — Instala KEDA (Kubernetes Event-Driven Autoscaling)
# =============================================================================
# KEDA permite escalar workloads baseado em eventos externos como:
# - Tamanho de filas (RabbitMQ, Kafka, SQS, etc.)
# - Métricas do Prometheus
# - Cron schedules
# - E muito mais (60+ scalers disponíveis)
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
# Instalar KEDA
# =============================================================================
log "Instalando KEDA..."

helm upgrade --install keda kedacore/keda \
  --namespace keda \
  --create-namespace \
  --set watchNamespace="" \
  --set prometheus.metricServer.enabled=true \
  --set prometheus.metricServer.serviceMonitor.enabled=true \
  --set prometheus.operator.enabled=true \
  --set prometheus.operator.serviceMonitor.enabled=true \
  --wait \
  --timeout 5m

log_ok "KEDA instalado"

# Aguardar CRDs ficarem disponíveis
log "Aguardando CRDs do KEDA..."
kubectl wait --for=condition=Established \
  crd/scaledobjects.keda.sh \
  crd/scaledjobs.keda.sh \
  crd/triggerauthentications.keda.sh \
  --timeout=60s

log_ok "CRDs do KEDA disponíveis"

# =============================================================================
# Verificação
# =============================================================================
echo ""
log_ok "KEDA instalado com sucesso!"
kubectl get pods -n keda
echo ""
echo "CRDs disponíveis:"
kubectl get crd | grep keda
