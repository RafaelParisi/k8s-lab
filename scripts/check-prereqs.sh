#!/usr/bin/env bash
# =============================================================================
# check-prereqs.sh — Verifica pré-requisitos do laboratório
# =============================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

ERRORS=0

log_ok()   { echo -e "  ${GREEN}✅ $1${NC}"; }
log_warn() { echo -e "  ${YELLOW}⚠️  $1${NC}"; }
log_err()  { echo -e "  ${RED}❌ $1${NC}"; ERRORS=$((ERRORS+1)); }
log_info() { echo -e "  ${BLUE}ℹ️  $1${NC}"; }

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║         Verificando Pré-requisitos do Lab                ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════════╝${NC}"
echo ""

# -----------------------------------------------------------------------------
# Ferramentas obrigatórias
# -----------------------------------------------------------------------------
echo -e "${BLUE}🔧 Ferramentas obrigatórias:${NC}"

check_tool() {
  local tool=$1
  local install_hint=$2
  if command -v "$tool" &>/dev/null; then
    local version
    version=$("$tool" version 2>/dev/null | head -1 || \
               "$tool" --version 2>/dev/null | head -1 || echo "unknown")
    log_ok "$tool encontrado: $version"
  else
    log_err "$tool NÃO encontrado. Instale: $install_hint"
  fi
}

check_tool "docker"  "https://docs.docker.com/get-docker/"
check_tool "kind"    "https://kind.sigs.k8s.io/docs/user/quick-start/#installation"
check_tool "kubectl" "https://kubernetes.io/docs/tasks/tools/"
check_tool "helm"    "https://helm.sh/docs/intro/install/"
check_tool "jq"      "apt install jq / brew install jq"
check_tool "curl"    "apt install curl / brew install curl"
check_tool "make"    "apt install make / brew install make"

echo ""
echo -e "${BLUE}🔧 Ferramentas opcionais (recomendadas):${NC}"

check_optional() {
  local tool=$1
  local install_hint=$2
  if command -v "$tool" &>/dev/null; then
    log_ok "$tool encontrado"
  else
    log_warn "$tool não encontrado (opcional). Instale: $install_hint"
  fi
}

check_optional "stern"  "https://github.com/stern/stern"
check_optional "k9s"    "https://k9scli.io/topics/install/"
check_optional "k6"     "https://k6.io/docs/get-started/installation/"
check_optional "watch"  "apt install procps / brew install watch"

# -----------------------------------------------------------------------------
# Docker
# -----------------------------------------------------------------------------
echo ""
echo -e "${BLUE}🐳 Docker:${NC}"

if docker info &>/dev/null; then
  log_ok "Docker daemon está rodando"

  DOCKER_MEM=$(docker info --format '{{.MemTotal}}' 2>/dev/null || echo "0")
  DOCKER_MEM_GB=$((DOCKER_MEM / 1024 / 1024 / 1024))

  if   [ "$DOCKER_MEM_GB" -ge 8 ]; then
    log_ok "Memória Docker: ${DOCKER_MEM_GB}GB (recomendado: 8GB+)"
  elif [ "$DOCKER_MEM_GB" -ge 4 ]; then
    log_warn "Memória Docker: ${DOCKER_MEM_GB}GB (mínimo: 4GB, recomendado: 8GB+)"
  else
    log_err "Memória Docker: ${DOCKER_MEM_GB}GB — muito pouco! Configure pelo menos 4GB"
  fi

  DOCKER_CPUS=$(docker info --format '{{.NCPU}}' 2>/dev/null || echo "0")
  if [ "$DOCKER_CPUS" -ge 4 ]; then
    log_ok "CPUs Docker: $DOCKER_CPUS (recomendado: 4+)"
  else
    log_warn "CPUs Docker: $DOCKER_CPUS (recomendado: 4+)"
  fi
else
  log_err "Docker daemon NÃO está rodando. Inicie o Docker primeiro."
fi

# -----------------------------------------------------------------------------
# Espaço em disco
# -----------------------------------------------------------------------------
echo ""
echo -e "${BLUE}💾 Espaço em disco:${NC}"

DISK_FREE=$(df -BG / | awk 'NR==2 {print $4}' | tr -d 'G')
if   [ "$DISK_FREE" -ge 20 ]; then
  log_ok "Espaço livre: ${DISK_FREE}GB (recomendado: 20GB+)"
elif [ "$DISK_FREE" -ge 10 ]; then
  log_warn "Espaço livre: ${DISK_FREE}GB (mínimo: 10GB, recomendado: 20GB+)"
else
  log_err "Espaço livre: ${DISK_FREE}GB — muito pouco! Libere espaço antes de continuar."
fi

# -----------------------------------------------------------------------------
# Cluster kind
# -----------------------------------------------------------------------------
echo ""
echo -e "${BLUE}☸️  Kubernetes (kind):${NC}"

if kind get clusters 2>/dev/null | grep -q "^devops-lab$"; then
  log_warn "Cluster 'devops-lab' já existe. Use 'make destroy' para recriar."
else
  log_info "Cluster 'devops-lab' não existe ainda (será criado pelo setup)"
fi

# Verifica se o registry já está rodando
if docker inspect "registry.localhost" &>/dev/null; then
  log_warn "Container de registry 'registry.localhost' já existe."
else
  log_info "Registry local não existe ainda (será criado pelo setup)"
fi

# -----------------------------------------------------------------------------
# Resultado final
# -----------------------------------------------------------------------------
echo ""
if [ "$ERRORS" -eq 0 ]; then
  echo -e "${GREEN}╔══════════════════════════════════════════════════════════╗${NC}"
  echo -e "${GREEN}║  ✅ Todos os pré-requisitos OK! Execute: make setup      ║${NC}"
  echo -e "${GREEN}╚══════════════════════════════════════════════════════════╝${NC}"
else
  echo -e "${RED}╔══════════════════════════════════════════════════════════╗${NC}"
  echo -e "${RED}║  ❌ $ERRORS erro(s) encontrado(s). Corrija antes de continuar. ║${NC}"
  echo -e "${RED}╚══════════════════════════════════════════════════════════╝${NC}"
  exit 1
fi
echo ""
