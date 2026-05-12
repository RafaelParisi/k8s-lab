#!/usr/bin/env bash
# =============================================================================
# install-observability.sh — Instala a stack completa de observability
# =============================================================================
# Instala:
# - Prometheus Stack (Prometheus + Grafana + AlertManager + kube-state-metrics
#                     + node-exporter)
# - Loki + Promtail (logs centralizados)
# - Jaeger (distributed tracing)
# - OpenTelemetry Collector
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

# =============================================================================
# 1. Prometheus Stack (kube-prometheus-stack)
# =============================================================================
# O kube-prometheus-stack inclui:
# - Prometheus Operator
# - Prometheus
# - Grafana
# - AlertManager
# - kube-state-metrics (métricas de objetos K8s)
# - node-exporter (métricas de hardware dos nodes)
# - Regras de alerta padrão
# =============================================================================
log "Instalando kube-prometheus-stack..."

helm upgrade --install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --create-namespace \
  --values "$LAB_DIR/helm-values/prometheus-stack.yaml" \
  --wait \
  --timeout 10m

log_ok "kube-prometheus-stack instalado"

# Aguarda os CRDs do Prometheus Operator ficarem estabelecidos antes de
# prosseguir. Sem isso, qualquer kubectl apply de ServiceMonitor/PrometheusRule
# nas etapas seguintes falharia com "no matches for kind".
log "Aguardando CRDs do Prometheus Operator ficarem disponíveis..."
kubectl wait --for=condition=Established \
  crd/servicemonitors.monitoring.coreos.com \
  crd/prometheusrules.monitoring.coreos.com \
  crd/podmonitors.monitoring.coreos.com \
  --timeout=120s
log_ok "CRDs do Prometheus Operator disponíveis"

# =============================================================================
# 2. Loki Stack (Loki + Promtail)
# =============================================================================
# Loki: sistema de agregação de logs (como Elasticsearch mas mais leve)
# Promtail: agente que coleta logs dos pods e envia para o Loki
# =============================================================================
log "Instalando Loki Stack..."

helm upgrade --install loki grafana/loki \
  --namespace logging \
  --create-namespace \
  --values "$LAB_DIR/helm-values/loki.yaml" \
  --wait \
  --timeout 10m

log_ok "Loki instalado"

log "Instalando Promtail..."
helm upgrade --install promtail grafana/promtail \
  --namespace logging \
  --values "$LAB_DIR/helm-values/promtail.yaml" \
  --wait \
  --timeout 5m

log_ok "Promtail instalado"

# =============================================================================
# 3. Jaeger (Distributed Tracing)
# =============================================================================
# Jaeger coleta e visualiza traces distribuídos
# Permite rastrear uma requisição através de múltiplos microserviços
# =============================================================================
log "Instalando Jaeger..."

helm upgrade --install jaeger jaegertracing/jaeger \
  --namespace tracing \
  --create-namespace \
  --values "$LAB_DIR/helm-values/jaeger.yaml" \
  --wait \
  --timeout 5m

log_ok "Jaeger instalado"

# =============================================================================
# 4. OpenTelemetry Collector
# =============================================================================
# O OTel Collector recebe telemetria (métricas, logs, traces) das aplicações
# e as encaminha para os backends corretos (Prometheus, Loki, Jaeger)
# =============================================================================
log "Instalando OpenTelemetry Collector..."

helm upgrade --install otel-collector open-telemetry/opentelemetry-collector \
  --namespace monitoring \
  --values "$LAB_DIR/helm-values/otel-collector.yaml" \
  --wait \
  --timeout 5m

log_ok "OpenTelemetry Collector instalado"

# =============================================================================
# 5. Aplicar dashboards e alertas customizados
# =============================================================================
# Aplica apenas arquivos .yaml — a pasta dashboards/ também contém JSONs
# do Grafana que NÃO são manifestos Kubernetes e não devem ser passados
# ao kubectl. Os JSONs ficam em observability/dashboards/json/ e são
# referenciados dentro dos ConfigMaps em dashboard-configmap.yaml.
log "Aplicando dashboards Grafana customizados..."
kubectl apply -f "$LAB_DIR/observability/dashboards/dashboard-configmap.yaml"

log "Aplicando regras de alerta customizadas..."
kubectl apply -f "$LAB_DIR/observability/alerts/"

log "Aplicando ServiceMonitors..."
kubectl apply -f "$LAB_DIR/manifests/monitoring/"

log_ok "Dashboards e alertas aplicados"

# =============================================================================
# 6. Aplicar Ingress para acesso externo
# =============================================================================
log "Configurando Ingress para observability..."
kubectl apply -f "$LAB_DIR/manifests/network/ingress-observability.yaml"
log_ok "Ingress configurado"

# =============================================================================
# Verificação final
# =============================================================================
echo ""
log_ok "Stack de observability instalada!"
echo ""
echo "Pods no namespace monitoring:"
kubectl get pods -n monitoring
echo ""
echo "Pods no namespace logging:"
kubectl get pods -n logging
echo ""
echo "Pods no namespace tracing:"
kubectl get pods -n tracing
echo ""
echo "Acesse:"
echo "  Grafana:    http://grafana.lab.local (admin/admin123)"
echo "  Prometheus: http://prometheus.lab.local"
echo "  Jaeger:     http://jaeger.lab.local"
