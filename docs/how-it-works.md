# 📖 Como Funciona — Guia Técnico

## Como funciona o KEDA

```
┌─────────────────────────────────────────────────────────┐
│                    KEDA Architecture                     │
│                                                         │
│  ScaledObject (CRD)                                     │
│  ┌─────────────────────────────────────────────────┐   │
│  │  scaleTargetRef: worker-python                  │   │
│  │  minReplicas: 0                                 │   │
│  │  maxReplicas: 10                                │   │
│  │  triggers:                                      │   │
│  │    - type: rabbitmq                             │   │
│  │      queueName: tasks                           │   │
│  │      value: "10"  ← msgs por worker             │   │
│  └─────────────────────────────────────────────────┘   │
│                          │                              │
│                          ▼                              │
│  KEDA Operator (monitora a fila a cada 5s)              │
│  ┌─────────────────────────────────────────────────┐   │
│  │  Fila tem 50 msgs → precisa de 5 workers        │   │
│  │  Cria/atualiza HPA com desiredReplicas=5        │   │
│  └─────────────────────────────────────────────────┘   │
│                          │                              │
│                          ▼                              │
│  HPA (gerenciado pelo KEDA)                             │
│  ┌─────────────────────────────────────────────────┐   │
│  │  currentReplicas: 1                             │   │
│  │  desiredReplicas: 5                             │   │
│  │  → Kubernetes cria 4 novos pods                 │   │
│  └─────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────┘
```

**Diferença KEDA vs HPA padrão:**
- HPA padrão: só escala por CPU/memória
- KEDA: escala por qualquer evento (filas, métricas, cron, etc.)
- KEDA: pode escalar para ZERO (HPA padrão mínimo é 1)

---

## Como funciona o Prometheus

```
┌─────────────────────────────────────────────────────────┐
│                  Prometheus Pull Model                   │
│                                                         │
│  Pods expõem /metrics                                   │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐             │
│  │ api-node │  │  worker  │  │ producer │             │
│  │ :3000    │  │  :8000   │  │  :8080   │             │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘             │
│       │              │              │                   │
│       └──────────────┴──────────────┘                   │
│                          │                              │
│                    Prometheus                           │
│              (scrape a cada 15s)                        │
│                          │                              │
│              ┌───────────┴───────────┐                  │
│              ▼                       ▼                  │
│           Grafana              AlertManager             │
│         (dashboards)            (alertas)               │
└─────────────────────────────────────────────────────────┘
```

**ServiceMonitor** diz ao Prometheus onde fazer scrape:
```yaml
# "Faça scrape de todos os Services com label app=api-node
#  no namespace apps, na porta http, no path /metrics"
spec:
  selector:
    matchLabels:
      app: api-node
  endpoints:
    - port: http
      path: /metrics
      interval: 15s
```

---

## Como funciona o OpenTelemetry

```
┌─────────────────────────────────────────────────────────┐
│                OpenTelemetry Flow                        │
│                                                         │
│  Aplicação (com OTel SDK)                               │
│  ┌─────────────────────────────────────────────────┐   │
│  │  // Cria um span para cada operação             │   │
│  │  const span = tracer.startSpan('db.query')      │   │
│  │  // ... executa a operação ...                  │   │
│  │  span.end()                                     │   │
│  └──────────────────────┬──────────────────────────┘   │
│                         │ OTLP (gRPC/HTTP)              │
│                         ▼                               │
│  OTel Collector                                         │
│  ┌─────────────────────────────────────────────────┐   │
│  │  Receivers: OTLP, Jaeger, Zipkin                │   │
│  │  Processors: batch, k8sattributes, resource     │   │
│  │  Exporters: Jaeger, Prometheus, Loki            │   │
│  └──────┬──────────────┬──────────────┬────────────┘   │
│         │              │              │                 │
│         ▼              ▼              ▼                 │
│       Jaeger       Prometheus       Loki                │
│      (traces)      (métricas)      (logs)               │
└─────────────────────────────────────────────────────────┘
```

**Por que usar OTel Collector ao invés de exportar direto?**
- Centraliza a configuração de exportação
- Adiciona metadados do Kubernetes automaticamente
- Permite mudar o backend sem alterar o código
- Faz batching e retry para eficiência

---

## Como funciona o Loki

```
┌─────────────────────────────────────────────────────────┐
│                    Loki Architecture                     │
│                                                         │
│  Pods (stdout/stderr)                                   │
│  ┌──────────────────────────────────────────────────┐  │
│  │  {"time":"...","level":"info","msg":"Iniciando"} │  │
│  └──────────────────────┬─────────────────────────┘  │
│                         │                              │
│  Promtail (DaemonSet)                                   │
│  ┌─────────────────────────────────────────────────┐   │
│  │  Lê: /var/log/pods/apps_api-node-xxx/*.log      │   │
│  │  Adiciona labels: namespace, pod, app           │   │
│  │  Envia para Loki                                │   │
│  └──────────────────────┬──────────────────────────┘   │
│                         │                              │
│  Loki                                                   │
│  ┌─────────────────────────────────────────────────┐   │
│  │  Indexa apenas labels (não o conteúdo!)         │   │
│  │  Armazena logs comprimidos                      │   │
│  │  Responde queries LogQL                         │   │
│  └──────────────────────┬──────────────────────────┘   │
│                         │                              │
│  Grafana (Explore → Loki)                               │
│  ┌─────────────────────────────────────────────────┐   │
│  │  {namespace="apps", app="api-node"} |= "error"  │   │
│  └─────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────┘
```

**Por que Loki é mais eficiente que Elasticsearch?**
- Elasticsearch indexa TUDO (muito storage)
- Loki indexa apenas labels (pouco storage)
- Loki comprime os logs (até 10x menos espaço)
- Tradeoff: queries de texto livre são mais lentas no Loki

---

## Como funciona o HPA

```
┌─────────────────────────────────────────────────────────┐
│              HPA Control Loop (a cada 15s)               │
│                                                         │
│  1. Coleta métricas atuais                              │
│     CPU atual: 80%                                      │
│     CPU target: 70%                                     │
│                                                         │
│  2. Calcula réplicas desejadas                          │
│     desiredReplicas = ceil(currentReplicas *            │
│                       (currentMetric / desiredMetric))  │
│     = ceil(2 * (80/70)) = ceil(2.28) = 3               │
│                                                         │
│  3. Aplica limites                                      │
│     min: 2, max: 10                                     │
│     desiredReplicas = max(2, min(10, 3)) = 3            │
│                                                         │
│  4. Atualiza o Deployment                               │
│     kubectl scale deployment api-node --replicas=3      │
└─────────────────────────────────────────────────────────┘
```

**Stabilization Window** evita flapping:
- Scale up: aguarda 30s antes de escalar novamente
- Scale down: aguarda 5 minutos antes de reduzir réplicas
