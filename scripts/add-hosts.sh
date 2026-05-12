#!/usr/bin/env bash
# =============================================================================
# add-hosts.sh — Adiciona entradas no /etc/hosts para acesso local
# =============================================================================
# No kind, o Ingress NGINX usa hostPort no node control-plane.
# O control-plane expõe as portas 80 e 443 diretamente no host via
# extraPortMappings definido no kind-config.yaml.
# Por isso, todos os domínios apontam para 127.0.0.1.
# =============================================================================
set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

HOSTS_ENTRY_START="# kind-lab-start"
HOSTS_ENTRY_END="# kind-lab-end"

# Remover entradas antigas se existirem (suporte a migração do k3d também)
for marker in "k3d-lab-start" "kind-lab-start"; do
  if grep -q "# ${marker}" /etc/hosts 2>/dev/null; then
    echo -e "${YELLOW}Removendo entradas antigas (${marker})...${NC}"
    sudo sed -i "/# ${marker}/,/# ${marker/start/end}/d" /etc/hosts
  fi
done

echo -e "${YELLOW}Adicionando entradas no /etc/hosts (requer sudo)...${NC}"

sudo tee -a /etc/hosts > /dev/null << 'EOF'
# kind-lab-start
# Entradas para o laboratório DevOps/Platform Engineering (kind)
# O Ingress NGINX usa hostPort no control-plane, mapeado para 127.0.0.1
127.0.0.1 grafana.lab.local
127.0.0.1 prometheus.lab.local
127.0.0.1 alertmanager.lab.local
127.0.0.1 jaeger.lab.local
127.0.0.1 argocd.lab.local
127.0.0.1 rabbitmq.lab.local
127.0.0.1 minio.lab.local
127.0.0.1 minio-console.lab.local
127.0.0.1 api.lab.local
127.0.0.1 registry.localhost
# kind-lab-end
EOF

echo -e "${GREEN}✅ Entradas adicionadas no /etc/hosts${NC}"
echo ""
echo "Domínios configurados:"
grep -A 20 "kind-lab-start" /etc/hosts | grep -v "^#" | grep -v "^$"
