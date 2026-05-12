# 📋 Comandos Úteis do Laboratório

## kubectl — Operações Básicas

```bash
# ============================================================
# PODS
# ============================================================

# Listar pods com mais detalhes
kubectl get pods -n apps -o wide

# Listar pods com labels
kubectl get pods -n apps --show-labels

# Filtrar pods por label
kubectl get pods -n apps -l app=api-node

# Ver logs em tempo real
kubectl logs -n apps -l app=api-node -f

# Ver logs dos últimos 100 linhas
kubectl logs -n apps <pod-name> --tail=100

# Ver logs do container anterior (após crash)
kubectl logs -n apps <pod-name> --previous

# Executar comando em um pod
kubectl exec -n apps <pod-name> -- env | grep POSTGRES

# Abrir shell interativo
kubectl exec -it -n apps <pod-name> -- /bin/sh

# Copiar arquivo do pod
kubectl cp apps/<pod-name>:/app/logs/app.log ./app.log

# ============================================================
# DEPLOYMENTS
# ============================================================

# Ver status do rollout
kubectl rollout status deployment/api-node -n apps

# Ver histórico de rollouts
kubectl rollout history deployment/api-node -n apps

# Fazer rollback para versão anterior
kubectl rollout undo deployment/api-node -n apps

# Fazer rollback para versão específica
kubectl rollout undo deployment/api-node -n apps --to-revision=2

# Reiniciar deployment (rolling restart)
kubectl rollout restart deployment/api-node -n apps

# Escalar manualmente
kubectl scale deployment/api-node -n apps --replicas=5

# Pausar rollout (útil durante incidentes)
kubectl rollout pause deployment/api-node -n apps
kubectl rollout resume deployment/api-node -n apps

# ============================================================
# RECURSOS E MÉTRICAS
# ============================================================

# Uso de CPU e memória dos nodes
kubectl top nodes

# Uso de CPU e memória dos pods
kubectl top pods -n apps

# Ordenar por memória
kubectl top pods -A --sort-by=memory

# Ordenar por CPU
kubectl top pods -A --sort-by=cpu

# Ver requests e limits de todos os pods
kubectl get pods -n apps -o json | jq '
  .items[] | {
    name: .metadata.name,
    containers: [.spec.containers[] | {
      name: .name,
      requests: .resources.requests,
      limits: .resources.limits
    }]
  }
'

# ============================================================
# AUTOSCALING
# ============================================================

# Ver HPAs (criados e gerenciados pelo KEDA)
kubectl get hpa -n apps

# Descrever HPA da API (gerenciado pelo ScaledObject api-node-rps-scaler)
kubectl describe hpa -n apps

# Ver ScaledObjects do KEDA
kubectl get scaledobjects -n apps

# Ver ScaledJobs do KEDA
kubectl get scaledjobs -n apps

# Ver TriggerAuthentications
kubectl get triggerauthentication -n apps

# ============================================================
# SERVIÇOS E REDE
# ============================================================

# Ver serviços
kubectl get svc -n apps

# Ver endpoints (pods que o service está roteando)
kubectl get endpoints -n apps

# Ver ingresses
kubectl get ingress -A

# Testar DNS interno
kubectl run dns-test --rm -it --image=busybox -- \
  nslookup api-node.apps.svc.cluster.local

# Port-forward para debug local
kubectl port-forward -n apps svc/api-node 8080:80
kubectl port-forward -n monitoring svc/grafana 3000:80
kubectl port-forward -n monitoring svc/prometheus-operated 9090:9090

# ============================================================
# CONFIGURAÇÃO
# ============================================================

# Ver ConfigMaps
kubectl get configmap -n apps
kubectl describe configmap api-node-config -n apps

# Ver Secrets (sem mostrar valores)
kubectl get secrets -n apps

# Ver valor de um Secret específico
kubectl get secret api-node-secrets -n apps \
  -o jsonpath='{.data.POSTGRES_PASSWORD}' | base64 --decode

# ============================================================
# EVENTOS E DIAGNÓSTICO
# ============================================================

# Ver eventos recentes
kubectl get events -n apps --sort-by='.lastTimestamp'

# Ver apenas warnings
kubectl get events -n apps --field-selector=type=Warning

# Descrever pod com problemas
kubectl describe pod <pod-name> -n apps

# Ver condições do node
kubectl describe node <node-name> | grep -A 10 Conditions

# ============================================================
# RBAC
# ============================================================

# Verificar permissões
kubectl auth can-i list pods -n apps
kubectl auth can-i create deployments -n apps

# Verificar permissões de uma ServiceAccount
kubectl auth can-i list pods -n apps \
  --as=system:serviceaccount:apps:apps-service-account

# ============================================================
# STORAGE
# ============================================================

# Ver PersistentVolumeClaims
kubectl get pvc -A

# Ver PersistentVolumes
kubectl get pv

# Ver StorageClasses
kubectl get storageclass
```

## Helm — Gerenciamento de Charts

```bash
# Listar releases instaladas
helm list -A

# Ver status de uma release
helm status kube-prometheus-stack -n monitoring

# Ver valores de uma release
helm get values kube-prometheus-stack -n monitoring

# Atualizar uma release
helm upgrade kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  -n monitoring \
  --values helm-values/prometheus-stack.yaml

# Ver histórico de uma release
helm history kube-prometheus-stack -n monitoring

# Rollback de uma release
helm rollback kube-prometheus-stack 1 -n monitoring

# Renderizar templates sem instalar (dry-run)
helm template kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  --values helm-values/prometheus-stack.yaml
```

## Prometheus — Queries PromQL Úteis

```promql
# Taxa de requisições por segundo
sum(rate(http_requests_total{namespace="apps"}[5m])) by (app)

# Taxa de erros
sum(rate(http_requests_total{namespace="apps",status_code=~"5.."}[5m]))
/
sum(rate(http_requests_total{namespace="apps"}[5m]))

# Latência P95
histogram_quantile(0.95,
  sum(rate(http_request_duration_seconds_bucket{namespace="apps"}[5m])) by (le, app)
)

# Uso de CPU por pod
sum(rate(container_cpu_usage_seconds_total{namespace="apps",container!=""}[5m])) by (pod)

# Uso de memória por pod
sum(container_memory_working_set_bytes{namespace="apps",container!=""}) by (pod)

# Pods em CrashLoopBackOff
kube_pod_container_status_waiting_reason{reason="CrashLoopBackOff"}

# Tamanho da fila RabbitMQ
rabbitmq_queue_messages{queue="tasks"}

# Número de réplicas do HPA
kube_horizontalpodautoscaler_status_current_replicas{namespace="apps"}
```

## Loki — Queries LogQL Úteis

```logql
# Todos os logs de erro
{namespace="apps"} |= "error"

# Logs de um pod específico
{namespace="apps", pod="api-node-xxx"}

# Logs com parsing JSON
{namespace="apps", app="api-node"} | json

# Filtrar por nível
{namespace="apps", app="api-node"} | json | level="error"

# Contar erros por minuto
sum(count_over_time({namespace="apps"} |= "error" [1m]))

# Logs de múltiplos namespaces
{namespace=~"apps|middleware"} |= "error"

# Buscar por trace_id
{namespace="apps"} | json | trace_id="abc123"
```

## RabbitMQ — Comandos de Gerenciamento

```bash
# Executar comandos no pod do RabbitMQ
RABBIT_POD=$(kubectl get pod -n middleware -l app=rabbitmq -o jsonpath='{.items[0].metadata.name}')

# Listar filas com tamanho
kubectl exec -n middleware $RABBIT_POD -- rabbitmqctl list_queues name messages consumers

# Listar conexões
kubectl exec -n middleware $RABBIT_POD -- rabbitmqctl list_connections

# Purgar uma fila (cuidado!)
kubectl exec -n middleware $RABBIT_POD -- rabbitmqctl purge_queue tasks

# Ver status do cluster
kubectl exec -n middleware $RABBIT_POD -- rabbitmqctl cluster_status
```

## PostgreSQL — Comandos Úteis

```bash
# Conectar ao PostgreSQL
kubectl exec -it -n middleware \
  $(kubectl get pod -n middleware -l app=postgresql -o jsonpath='{.items[0].metadata.name}') \
  -- psql -U labuser -d labdb

# Queries úteis dentro do psql:
# \dt                    -- listar tabelas
# \d orders              -- descrever tabela
# SELECT count(*) FROM orders;
# SELECT status, count(*) FROM orders GROUP BY status;
# SELECT * FROM orders ORDER BY created_at DESC LIMIT 10;
```
