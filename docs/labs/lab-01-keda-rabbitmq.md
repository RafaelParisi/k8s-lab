# 🧪 Lab 01 — Autoscaling com KEDA e RabbitMQ

## Objetivo
Observar o KEDA escalando workers automaticamente conforme a fila RabbitMQ cresce.

## Conceitos Abordados
- KEDA ScaledObject
- Scale-to-zero
- Autoscaling baseado em eventos
- Observabilidade do autoscaling

## Pré-requisitos
- Cluster rodando (`make status`)
- Middleware instalado (`make install-middleware`)
- Apps deployadas (`make deploy-apps`)

---

## Passo 1: Verificar estado inicial

```bash
# Verificar pods no namespace apps
kubectl get pods -n apps

# Verificar ScaledObjects do KEDA
kubectl get scaledobjects -n apps

# Verificar tamanho da fila (deve estar vazia)
make rabbitmq-queue-size
```

**Resultado esperado:** 1 worker rodando, fila vazia.

---

## Passo 2: Observar em tempo real

Abra 3 terminais:

**Terminal 1 — Pods:**
```bash
watch -n 2 kubectl get pods -n apps
```

**Terminal 2 — ScaledObjects:**
```bash
watch -n 5 kubectl describe scaledobject worker-python-rabbitmq-scaler -n apps
```

**Terminal 3 — Fila RabbitMQ:**
```bash
watch -n 3 kubectl exec -n middleware \
  $(kubectl get pod -n middleware -l app=rabbitmq -o jsonpath='{.items[0].metadata.name}') \
  -- rabbitmqctl list_queues name messages consumers
```

---

## Passo 3: Encher a fila

```bash
# Opção 1: Via teste de carga k6
make load-test-queue

# Opção 2: Via API diretamente (cria 200 pedidos rapidamente)
for i in $(seq 1 200); do
  curl -s -X POST http://api.lab.local/api/orders \
    -H "Content-Type: application/json" \
    -d "{\"customer_id\": $i, \"product_id\": 1, \"quantity\": 1}" &
done
wait
echo "200 pedidos criados!"
```

---

## Passo 4: Observar o autoscaling

Observe nos terminais:
1. A fila crescendo no Terminal 3
2. O KEDA detectando o crescimento no Terminal 2
3. Novos pods sendo criados no Terminal 1

**O que acontece:**
```
Fila: 0 msgs   → 0 workers + 0 consumers (scale-to-zero)
Fila: 1 msg    → 1 worker  + 1 consumer  (ativação)
Fila: 20 msgs  → 2 workers + 1 consumer
Fila: 50 msgs  → 5 workers + 2 consumers
Fila: 100 msgs → 10 workers + 5 consumers (máximo)
```

> **Dois padrões de consumo:**
> - `worker-python` usa **push** (`basic_consume`) — mais eficiente, 1 worker por 10 msgs
> - `consumer-python` usa **polling** (`basic_get`) — mais controlado, 1 consumer por 20 msgs

---

## Passo 5: Verificar no Grafana

Acesse: http://grafana.lab.local

1. Vá em **Dashboards → KEDA Autoscaling**
2. Observe o gráfico "Fila Tasks vs Workers"
3. Veja a correlação entre tamanho da fila e número de workers

---

## Passo 6: Aguardar scale-down

Após a fila esvaziar:
```bash
# Verificar que a fila está vazia
make rabbitmq-queue-size

# Aguardar o cooldown period (60 segundos configurado)
# Depois verificar que os workers foram removidos
kubectl get pods -n apps -l app=worker-python
```

**Resultado esperado:** Após ~60 segundos com fila vazia, workers são removidos.

---

## Perguntas para Reflexão

1. Por que o KEDA tem um `cooldownPeriod`? O que aconteceria sem ele?
2. Qual é a diferença entre `minReplicaCount: 0` e `minReplicaCount: 1`?
3. Como você ajustaria o `value: "10"` para processar mais rápido?
4. O que acontece se um worker falhar durante o processamento?

---

## Troubleshooting

**KEDA não está escalando:**
```bash
# Verificar logs do KEDA
kubectl logs -n keda -l app=keda-operator --tail=50

# Verificar eventos do ScaledObject
kubectl describe scaledobject worker-python-rabbitmq-scaler -n apps

# Verificar se o TriggerAuthentication está correto
kubectl get triggerauthentication -n apps
kubectl describe triggerauthentication rabbitmq-trigger-auth -n apps
```

**Workers não conseguem conectar ao RabbitMQ:**
```bash
# Testar conectividade
kubectl run test-conn --rm -it --image=busybox -n apps -- \
  nc -zv rabbitmq.middleware.svc.cluster.local 5672

# Verificar logs do worker
kubectl logs -n apps -l app=worker-python --tail=50
```
