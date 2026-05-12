# 🧪 Lab 03 — Chaos Engineering e Resiliência

## Objetivo
Testar a resiliência do sistema injetando falhas e observando o comportamento.

---

## Experimento 1: Self-Healing (Kill Pod)

### Hipótese
"O Kubernetes vai recriar o pod automaticamente em menos de 30 segundos."

### Execução

```bash
# Terminal 1: Observar pods
watch -n 1 kubectl get pods -n apps

# Terminal 2: Injetar falha
make chaos-kill-pod

# Ou manualmente:
kubectl delete pod -n apps \
  $(kubectl get pod -n apps -l app=api-node -o jsonpath='{.items[0].metadata.name}') \
  --grace-period=0 --force
```

### Verificação
```bash
# Verificar que o pod foi recriado
kubectl get pods -n apps -l app=api-node

# Verificar eventos
kubectl get events -n apps --sort-by='.lastTimestamp' | tail -10

# Verificar que a API ainda está respondendo
curl -s http://api.lab.local/health | jq
```

### Resultado Esperado
- Pod deletado em < 1 segundo
- Novo pod criado em < 10 segundos
- API disponível em < 30 segundos (readiness probe)

---

## Experimento 2: Memory Leak (OOMKill)

### Hipótese
"O Kubernetes vai matar o pod quando ele ultrapassar o memory limit e recriá-lo."

### Execução

```bash
# Terminal 1: Observar pods e eventos
watch -n 2 kubectl get pods -n apps

# Terminal 2: Simular memory leak
curl "http://api.lab.local/api/stress/memory?mb=600"
# O pod tem limit de 512Mi, então vai ser OOMKilled

# Verificar o motivo do restart
kubectl describe pod -n apps -l app=api-node | grep -A5 "Last State"
```

### Verificação
```bash
# Ver contagem de restarts
kubectl get pods -n apps

# Ver detalhes do OOMKill
kubectl describe pod -n apps $(kubectl get pod -n apps -l app=api-node -o jsonpath='{.items[0].metadata.name}') \
  | grep -A 10 "OOMKilled"

# Verificar no Grafana
# Dashboard: Kubernetes / Compute Resources / Pod
# Métrica: container_oom_events_total
```

---

## Experimento 3: CPU Throttling

### Hipótese
"Quando a CPU é limitada, a latência da API aumenta."

### Execução

```bash
# Terminal 1: Monitorar latência
watch -n 2 'curl -s -w "\nLatência: %{time_total}s\n" http://api.lab.local/health'

# Terminal 2: Simular CPU stress
curl "http://api.lab.local/api/stress/cpu?duration=30000"

# Terminal 3: Verificar throttling
kubectl top pod -n apps
```

### Verificação no Prometheus
```promql
# Percentual de throttling
sum(increase(container_cpu_cfs_throttled_periods_total{
  namespace="apps",
  container="api-node"
}[1m]))
/
sum(increase(container_cpu_cfs_periods_total{
  namespace="apps",
  container="api-node"
}[1m]))
```

---

## Experimento 4: Falha de Banco de Dados

### Hipótese
"A API deve retornar erro 503 quando o banco estiver indisponível, não travar."

### Execução

```bash
# Terminal 1: Monitorar API
watch -n 2 'curl -s -o /dev/null -w "%{http_code}" http://api.lab.local/ready'

# Terminal 2: Derrubar o banco
make chaos-db

# Verificar comportamento da API
curl -v http://api.lab.local/ready
curl -v http://api.lab.local/api/orders
```

### Verificação
```bash
# Ver logs de erro da API
kubectl logs -n apps -l app=api-node --tail=50 | jq 'select(.level=="error")'

# Restaurar o banco
bash scripts/inject-failure.sh fix-db

# Verificar que a API se recuperou
curl http://api.lab.local/ready
```

---

## Experimento 5: Falha de Rede (NetworkPolicy)

### Hipótese
"Quando os workers perdem acesso ao RabbitMQ, eles devem logar o erro e tentar reconectar."

### Execução

```bash
# Terminal 1: Monitorar workers
kubectl logs -n apps -l app=worker-python -f

# Terminal 2: Injetar falha de rede
make chaos-network

# Aguardar 30 segundos e observar os logs

# Terminal 3: Restaurar rede
bash scripts/inject-failure.sh fix-network
```

---

## Perguntas para Reflexão

1. O que é um "blast radius" em chaos engineering?
2. Como você garantiria que os experimentos não afetam usuários reais?
3. O que é um "steady state" e por que é importante defini-lo antes do experimento?
4. Como você automatizaria estes experimentos com Chaos Mesh ou LitmusChaos?

---

## Ferramentas de Chaos Engineering

Para ambientes mais avançados, considere:

```bash
# Chaos Mesh (CNCF)
helm install chaos-mesh chaos-mesh/chaos-mesh \
  --namespace=chaos-testing \
  --create-namespace

# LitmusChaos
kubectl apply -f https://litmuschaos.github.io/litmus/litmus-operator-v3.0.0.yaml
```
