#!/usr/bin/env bash
# =============================================================================
# wsl-info.sh — Mostra informações de acesso ao lab no WSL
# =============================================================================

WSL_IP=$(ip addr show eth0 2>/dev/null | grep "inet " | awk '{print $2}' | cut -d/ -f1)

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║           DevOps Lab — Acesso pelo Windows                   ║"
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║                                                              ║"
echo "║  IP do WSL: $WSL_IP"
echo "║                                                              ║"
echo "║  Adicione no C:\Windows\System32\drivers\etc\hosts:          ║"
echo "║                                                              ║"

for domain in grafana prometheus alertmanager jaeger argocd rabbitmq minio api; do
    printf "║  %-15s %s.lab.local\n" "$WSL_IP" "$domain"
done

echo "║                                                              ║"
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║  Ou execute no PowerShell (como Admin):                      ║"
echo "║  .\\scripts\\update-windows-hosts.ps1                         ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
echo "URLs disponíveis:"
echo "  http://grafana.lab.local      (admin/admin123)"
echo "  http://prometheus.lab.local"
echo "  http://argocd.lab.local       (admin / make argocd-password)"
echo "  http://rabbitmq.lab.local     (admin/admin123)"
echo "  http://minio.lab.local        (minioadmin/minio123)"
echo "  http://jaeger.lab.local"
echo "  http://api.lab.local"
echo ""
