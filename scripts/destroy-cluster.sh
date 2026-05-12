#!/usr/bin/env bash
# =============================================================================
# destroy-cluster.sh — Destroi o cluster kind e limpa recursos
# =============================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

CLUSTER_NAME="devops-lab"
REGISTRY_NAME="registry.localhost"

echo -e "${RED}"
echo "╔══════════════════════════════════════════════════════════╗"
echo "║  ⚠️  ATENÇÃO: Esta ação é IRREVERSÍVEL!                  ║"
echo "║                                                          ║"
echo "║  Será deletado:                                          ║"
echo "║  - Cluster kind '${CLUSTER_NAME}'                       ║"
echo "║  - Container de registry '${REGISTRY_NAME}'             ║"
echo "║  - Dados persistentes em /tmp/kind-lab-data              ║"
echo "╚══════════════════════════════════════════════════════════╝"
echo -e "${NC}"

read -p "Tem certeza? Digite 'sim' para confirmar: " -r
echo

if [[ "$REPLY" != "sim" ]]; then
  echo -e "${YELLOW}Operação cancelada.${NC}"
  exit 0
fi

# Deletar cluster kind
echo -e "${RED}Deletando cluster kind '${CLUSTER_NAME}'...${NC}"
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
  kind delete cluster --name "$CLUSTER_NAME"
  echo -e "${GREEN}✅ Cluster deletado${NC}"
else
  echo -e "${YELLOW}⚠️  Cluster '${CLUSTER_NAME}' não encontrado${NC}"
fi

# Parar e remover o container do registry
echo "Removendo container de registry..."
if docker inspect "${REGISTRY_NAME}" &>/dev/null; then
  docker stop "${REGISTRY_NAME}" 2>/dev/null || true
  docker rm   "${REGISTRY_NAME}" 2>/dev/null || true
  echo -e "${GREEN}✅ Registry removido${NC}"
else
  echo -e "${YELLOW}⚠️  Registry '${REGISTRY_NAME}' não encontrado${NC}"
fi

# Limpar dados persistentes
echo "Limpando dados persistentes..."
rm -rf /tmp/kind-lab-data
echo -e "${GREEN}✅ Dados persistentes removidos${NC}"

# Remover entradas do /etc/hosts
echo "Removendo entradas do /etc/hosts..."
if grep -q "kind-lab-start" /etc/hosts 2>/dev/null; then
  sudo sed -i '/# kind-lab-start/,/# kind-lab-end/d' /etc/hosts
  echo -e "${GREEN}✅ Entradas do /etc/hosts removidas${NC}"
fi

echo ""
echo -e "${GREEN}✅ Cluster destruído com sucesso!${NC}"
echo "Para recriar: make setup"
