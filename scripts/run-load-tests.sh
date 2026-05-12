#!/usr/bin/env bash
# =============================================================================
# run-load-tests.sh — Executa testes de carga com k6
# =============================================================================
# Uso: ./run-load-tests.sh [basic|heavy|spike|soak]
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"

BLUE='\033[0;34m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log()      { echo -e "${BLUE}[$(date +'%H:%M:%S')] $1${NC}"; }
log_ok()   { echo -e "${GREEN}[$(date +'%H:%M:%S')] ✅ $1${NC}"; }
log_warn() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] ⚠️  $1${NC}"; }

TEST_TYPE="${1:-basic}"

# Verificar se k6 está instalado
if ! command -v k6 &>/dev/null; then
  log_warn "k6 não encontrado. Executando via Docker..."
  K6_CMD="docker run --rm -i --network host grafana/k6"
else
  K6_CMD="k6"
fi

case "$TEST_TYPE" in
  basic)
    log "Executando teste de carga básico..."
    log "Duração: 2 minutos, 10 usuários virtuais"
    $K6_CMD run \
      --vus 10 \
      --duration 2m \
      "$LAB_DIR/load-tests/basic-load.js"
    ;;

  heavy)
    log "Executando teste de carga pesado..."
    log "Duração: 5 minutos, 100 usuários virtuais"
    log_warn "Este teste vai acionar o autoscaling!"
    $K6_CMD run \
      --vus 100 \
      --duration 5m \
      "$LAB_DIR/load-tests/heavy-load.js"
    ;;

  spike)
    log "Executando teste de spike..."
    log "Simula pico repentino de tráfego"
    $K6_CMD run "$LAB_DIR/load-tests/spike-test.js"
    ;;

  soak)
    log "Executando teste de soak (longa duração)..."
    log "Duração: 30 minutos, 20 usuários virtuais"
    $K6_CMD run \
      --vus 20 \
      --duration 30m \
      "$LAB_DIR/load-tests/basic-load.js"
    ;;

  queue)
    log "Executando teste de fila (enche o RabbitMQ)..."
    log "Isso vai acionar o KEDA para escalar os workers!"
    $K6_CMD run "$LAB_DIR/load-tests/queue-load.js"
    ;;

  *)
    echo "Uso: $0 [basic|heavy|spike|soak|queue]"
    exit 1
    ;;
esac

log_ok "Teste '$TEST_TYPE' concluído!"
echo ""
echo "Verifique o autoscaling:"
echo "  kubectl get hpa -n apps"
echo "  kubectl get scaledobjects -n apps"
echo "  kubectl get pods -n apps"
