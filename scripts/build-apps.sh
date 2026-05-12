#!/usr/bin/env bash
# =============================================================================
# build-apps.sh — Build e push das imagens Docker das aplicações
# =============================================================================
# No kind, há duas formas de disponibilizar imagens para o cluster:
#
# 1. Registry local (padrão deste script):
#    - Build → push para registry.localhost:5050
#    - Nodes do kind puxam do registry via containerd
#    - Mais próximo do fluxo real de produção
#
# 2. kind load (alternativa, sem registry):
#    - Build local → kind load docker-image <imagem> --name devops-lab
#    - Copia a imagem diretamente para os nodes via tarball
#    - Mais rápido para iteração, mas não simula um registry real
#
# Este script usa a opção 1 (registry local).
# Para usar a opção 2: make kind-load IMAGE=registry.localhost:5050/api-node:latest
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"
REGISTRY="registry.localhost:5050"
CLUSTER_NAME="devops-lab"

BLUE='\033[0;34m'
GREEN='\033[0;32m'
NC='\033[0m'

log()    { echo -e "${BLUE}[$(date +'%H:%M:%S')] Building $1...${NC}"; }
log_ok() { echo -e "${GREEN}[$(date +'%H:%M:%S')] ✅ $1 OK${NC}"; }

# Verifica se o registry está acessível
if ! curl -s "http://${REGISTRY}/v2/_catalog" &>/dev/null; then
  echo -e "${BLUE}Registry não acessível. Verificando se o container existe...${NC}"
  if ! docker inspect "registry.localhost" &>/dev/null; then
    echo "Registry não encontrado. Execute 'make create-cluster' primeiro."
    exit 1
  fi
fi

APPS=("api-node" "worker-python" "producer-go" "consumer-python")

for app in "${APPS[@]}"; do
  log "$app"
  docker build \
    -t "$REGISTRY/$app:latest" \
    -t "$REGISTRY/$app:$(git rev-parse --short HEAD 2>/dev/null || echo 'dev')" \
    "$LAB_DIR/apps/$app/"

  docker push "$REGISTRY/$app:latest"
  log_ok "$app"
done

echo ""
echo -e "${GREEN}✅ Todas as imagens buildadas e enviadas para o registry!${NC}"
echo ""
echo "Imagens disponíveis:"
curl -s "http://${REGISTRY}/v2/_catalog" | jq -r '.repositories[]' | \
  while read -r repo; do
    tags=$(curl -s "http://${REGISTRY}/v2/${repo}/tags/list" | jq -r '.tags[]' 2>/dev/null || echo "latest")
    echo "  ${REGISTRY}/${repo}:${tags}"
  done
