# 🧪 Lab 02 — Observabilidade Ponta a Ponta

## Objetivo
Investigar um problema usando métricas (Prometheus/Grafana), logs (Loki) e traces (Jaeger).

## Cenário
A API está retornando erros 500 intermitentes. Você precisa investigar a causa raiz.

---

## Passo 1: Simular o problema

```bash
# Injeta erros na API (50% de chance de erro)
curl "http://api.lab.local/api/error?rate=0.5"

# Gera tráfego com erros
for i in $(seq 1 100); do
  curl -s "http://api.lab.local/api/error?rate=0.3" > /dev/null &
done
wait
```

---

## Passo 2: Detectar via Prometheus

Acesse: http://prometheus.lab.local

Execute estas queries PromQL:

```promql
# Taxa de erros 5xx nos últimos 5 minutos
sum(rate(http_requests_total{
  namespace="apps",
  app="api-node",
  status_code=~"5.."
}[5m]))

# Percentual de erros
sum(rate(http_requests_total{namespace="apps",app="api-node",status_code=~"5.."}[5m]))
/
sum(rate(http_requests_total{namespace="apps",app="api-node"}[5m]))

# Latência P95
histogram_quantile(0.95,
  sum(rate(http_request_duration_seconds_bucket{
    namespace="apps",app="api-node"
  }[5m])) by (le)
)
```

---

## Passo 3: Visualizar no Grafana

Acesse: http://grafana.lab.local

1. Abra o dashboard **API Node.js — Lab Dashboard**
2. Observe o painel "Taxa de Erro" — deve estar vermelho
3. Observe o painel "Latência por Percentil"
4. Anote o horário dos erros

---

## Passo 4: Investigar logs no Loki

No Grafana, vá em **Explore → Loki**

```logql
# Buscar logs de erro da API
{namespace="apps", app="api-node"} |= "error"

# Filtrar por nível
{namespace="apps", app="api-node"} | json | level="error"

# Ver logs com contexto de tempo
{namespace="apps", app="api-node"}
  | json
  | level="error"
  | line_format "{{.time}} [{{.level}}] {{.message}}"

# Contar erros por minuto
sum(count_over_time({namespace="apps", app="api-node"} |= "error" [1m]))
```

---

## Passo 5: Rastrear via Jaeger

Acesse: http://jaeger.lab.local

1. Selecione o serviço **api-node**
2. Filtre por **Tags**: `error=true`
3. Clique em um trace com erro
4. Observe o span que falhou
5. Veja os atributos do span (request_id, user_id, etc.)

**Correlacionando logs com traces:**
```bash
# Pegar o trace_id de um log de erro
kubectl logs -n apps -l app=api-node --tail=100 | \
  jq 'select(.level=="error") | {time, message, trace_id}'

# Buscar o trace no Jaeger pelo trace_id
# http://jaeger.lab.local/trace/<trace_id>
```

---

## Passo 6: Criar um alerta

No Prometheus, vá em **Alerts** e verifique se o alerta `APIHighErrorRate` disparou.

Se não disparou, verifique:
```bash
# Ver regras de alerta carregadas
kubectl get prometheusrule -n apps

# Ver estado dos alertas
curl -s http://prometheus.lab.local/api/v1/alerts | jq '.data.alerts[]'
```

---

## Perguntas para Reflexão

1. Qual é a diferença entre usar logs vs métricas para detectar erros?
2. Por que o trace_id é importante para correlacionar logs e traces?
3. Como você configuraria um alerta para ser notificado no Slack?
4. O que é um SLO e como você definiria um para esta API?

---

## Comandos Úteis de Observabilidade

```bash
# Logs em tempo real com stern (múltiplos pods)
stern -n apps api-node

# Logs com filtro
kubectl logs -n apps -l app=api-node --tail=100 | jq 'select(.level=="error")'

# Métricas do pod
kubectl top pod -n apps

# Eventos recentes
kubectl get events -n apps --sort-by='.lastTimestamp'

# Descrever pod com problemas
kubectl describe pod -n apps $(kubectl get pod -n apps -l app=api-node -o jsonpath='{.items[0].metadata.name}')
```
