#!/usr/bin/env bash
# =============================================================================
# inject-failure.sh — Injeta falhas para testes de resiliência (Chaos Engineering)
# =============================================================================
# Uso: ./inject-failure.sh [kill-pod|network|memory-leak|cpu-stress|db-down]
# =============================================================================
set -euo pipefail

BLUE='\033[0;34m'
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

log()      { echo -e "${BLUE}[$(date +'%H:%M:%S')] $1${NC}"; }
log_ok()   { echo -e "${GREEN}[$(date +'%H:%M:%S')] ✅ $1${NC}"; }
log_err()  { echo -e "${RED}[$(date +'%H:%M:%S')] 💥 $1${NC}"; }
log_warn() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] ⚠️  $1${NC}"; }

FAILURE_TYPE="${1:-kill-pod}"

echo ""
echo -e "${RED}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${RED}║  💥 CHAOS ENGINEERING — Injetando Falha: $FAILURE_TYPE   ${NC}"
echo -e "${RED}╚══════════════════════════════════════════════════════════╝${NC}"
echo ""

case "$FAILURE_TYPE" in

  # ---------------------------------------------------------------------------
  # Mata um pod aleatório — testa self-healing
  # ---------------------------------------------------------------------------
  kill-pod)
    log_warn "Matando pod aleatório no namespace apps..."
    POD=$(kubectl get pods -n apps -o jsonpath='{.items[*].metadata.name}' | \
          tr ' ' '\n' | shuf | head -1)

    if [ -z "$POD" ]; then
      log_err "Nenhum pod encontrado no namespace apps"
      exit 1
    fi

    log_err "Deletando pod: $POD"
    kubectl delete pod "$POD" -n apps --grace-period=0 --force

    log "Observando self-healing..."
    echo "Execute: watch kubectl get pods -n apps"
    echo "O Kubernetes deve recriar o pod automaticamente em segundos."
    ;;

  # ---------------------------------------------------------------------------
  # Simula falha de rede — adiciona latência e perda de pacotes
  # ---------------------------------------------------------------------------
  network)
    log_warn "Simulando falha de rede no namespace apps..."
    log "Aplicando NetworkPolicy restritiva temporária..."

    kubectl apply -f - << 'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: chaos-network-failure
  namespace: apps
  labels:
    chaos: "true"
spec:
  podSelector:
    matchLabels:
      app: worker-python
  policyTypes:
    - Egress
  egress:
    # Bloqueia saída para o RabbitMQ
    - ports:
        - port: 53
          protocol: UDP
EOF

    log_err "NetworkPolicy aplicada — workers não conseguem mais acessar RabbitMQ"
    log "Para reverter: kubectl delete networkpolicy chaos-network-failure -n apps"
    echo ""
    echo "Observe os logs: kubectl logs -n apps -l app=worker-python -f"
    ;;

  # ---------------------------------------------------------------------------
  # Simula memory leak — pod consome memória até ser OOMKilled
  # ---------------------------------------------------------------------------
  memory-leak)
    log_warn "Simulando memory leak..."
    log "Criando pod que consome memória progressivamente..."

    kubectl run memory-leak-test \
      --image=polinux/stress \
      --namespace=apps \
      --restart=Never \
      --limits='memory=256Mi' \
      --requests='memory=64Mi' \
      -- stress --vm 1 --vm-bytes 512M --vm-hang 0

    log_err "Pod memory-leak-test criado — será OOMKilled em breve"
    echo ""
    echo "Observe: kubectl get pod memory-leak-test -n apps -w"
    echo "Logs:    kubectl describe pod memory-leak-test -n apps"
    echo "Limpar:  kubectl delete pod memory-leak-test -n apps"
    ;;

  # ---------------------------------------------------------------------------
  # Simula CPU stress — testa throttling e HPA
  # ---------------------------------------------------------------------------
  cpu-stress)
    log_warn "Simulando CPU stress..."
    log "Criando pod que consome CPU intensamente..."

    kubectl run cpu-stress-test \
      --image=polinux/stress \
      --namespace=apps \
      --restart=Never \
      --limits='cpu=500m' \
      --requests='cpu=100m' \
      -- stress --cpu 4 --timeout 120s

    log_err "Pod cpu-stress-test criado — consumindo CPU por 2 minutos"
    echo ""
    echo "Observe o throttling: kubectl top pod cpu-stress-test -n apps"
    echo "Observe o HPA:        kubectl get hpa -n apps -w"
    echo "Limpar:               kubectl delete pod cpu-stress-test -n apps"
    ;;

  # ---------------------------------------------------------------------------
  # Simula indisponibilidade do banco de dados
  # ---------------------------------------------------------------------------
  db-down)
    log_warn "Simulando indisponibilidade do PostgreSQL..."
    log "Escalando PostgreSQL para 0 réplicas..."

    kubectl scale statefulset postgresql -n middleware --replicas=0

    log_err "PostgreSQL indisponível!"
    echo ""
    echo "Observe os erros na API: kubectl logs -n apps -l app=api-node -f"
    echo "Restaurar: kubectl scale statefulset postgresql -n middleware --replicas=1"
    ;;

  # ---------------------------------------------------------------------------
  # Remove a falha de rede
  # ---------------------------------------------------------------------------
  fix-network)
    log "Removendo falha de rede..."
    kubectl delete networkpolicy chaos-network-failure -n apps 2>/dev/null || true
    log_ok "NetworkPolicy removida — rede restaurada"
    ;;

  # ---------------------------------------------------------------------------
  # Restaura o banco de dados
  # ---------------------------------------------------------------------------
  fix-db)
    log "Restaurando PostgreSQL..."
    kubectl scale statefulset postgresql -n middleware --replicas=1
    kubectl rollout status statefulset/postgresql -n middleware --timeout=120s
    log_ok "PostgreSQL restaurado"
    ;;

  *)
    echo "Uso: $0 [kill-pod|network|memory-leak|cpu-stress|db-down|fix-network|fix-db]"
    echo ""
    echo "Tipos de falha disponíveis:"
    echo "  kill-pod     — Mata um pod aleatório (testa self-healing)"
    echo "  network      — Bloqueia rede dos workers (testa circuit breaker)"
    echo "  memory-leak  — Simula memory leak (testa OOMKill)"
    echo "  cpu-stress   — Simula CPU stress (testa throttling e HPA)"
    echo "  db-down      — Derruba o banco (testa resiliência da API)"
    echo "  fix-network  — Remove falha de rede"
    echo "  fix-db       — Restaura o banco"
    exit 1
    ;;
esac
