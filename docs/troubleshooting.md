# 🔧 Guia de Troubleshooting

## Diagnóstico Rápido

```bash
# Contexto ativo (deve ser kind-devops-lab)
kubectl config current-context

# Status geral do cluster
kubectl get nodes
kubectl get pods -A | grep -v Running | grep -v Completed

# Eventos recentes (erros e warnings)
kubectl get events -A --sort-by='.lastTimestamp' | grep -E "Warning|Error" | tail -20

# Uso de recursos
kubectl top nodes
kubectl top pods -A --sort-by=memory
```

---

## Problemas Comuns

### 1. Pod em CrashLoopBackOff

**Sintoma:** Pod reinicia repetidamente.

```bash
# Ver status do pod
kubectl get pod <pod-name> -n <namespace>

# Ver logs do container atual
kubectl logs <pod-name> -n <namespace>

# Ver logs do container anterior (antes do crash)
kubectl logs <pod-name> -n <namespace> --previous

# Ver detalhes do pod (exit code, reason)
kubectl describe pod <pod-name> -n <namespace>

# Causas comuns:
# - Exit code 1: erro na aplicação (ver logs)
# - Exit code 137: OOMKilled (aumentar memory limit)
# - Exit code 143: SIGTERM não tratado (verificar graceful shutdown)
```

**Solução:**
```bash
# Se OOMKilled: aumentar memory limit
kubectl patch deployment <deploy> -n <ns> \
  --patch '{"spec":{"template":{"spec":{"containers":[{"name":"<container>","resources":{"limits":{"memory":"1Gi"}}}]}}}}'

# Se erro de configuração: verificar ConfigMap e Secrets
kubectl get configmap <name> -n <ns> -o yaml
kubectl get secret <name> -n <ns> -o yaml
```

---

### 2. Pod em Pending

**Sintoma:** Pod não consegue ser agendado.

```bash
# Ver por que o pod está pending
kubectl describe pod <pod-name> -n <namespace>

# Causas comuns:
# - Insufficient CPU/memory: nodes sem recursos
# - No nodes match affinity: regras de afinidade muito restritivas
# - PVC not bound: problema com storage
```

**Diagnóstico:**
```bash
# Ver recursos disponíveis nos nodes
kubectl describe nodes | grep -A 5 "Allocated resources"

# Ver se há PVCs pendentes
kubectl get pvc -A | grep Pending

# Ver eventos de scheduling
kubectl get events -n <namespace> | grep FailedScheduling
```

---

### 3. Serviço não acessível

**Sintoma:** `curl http://api.lab.local` retorna erro de conexão.

```bash
# Verificar se o Ingress está configurado
kubectl get ingress -n apps

# Verificar se o Service existe e tem endpoints
kubectl get svc -n apps
kubectl get endpoints -n apps

# Verificar se os pods estão prontos
kubectl get pods -n apps

# Testar conectividade interna
kubectl run test --rm -it --image=busybox -- \
  wget -qO- http://api-node.apps.svc.cluster.local/health

# Verificar logs do NGINX Ingress
kubectl logs -n ingress-nginx -l app.kubernetes.io/name=ingress-nginx --tail=50
```

---

### 4. Prometheus não coleta métricas

**Sintoma:** Métricas não aparecem no Grafana.

```bash
# Verificar se o ServiceMonitor existe
kubectl get servicemonitor -n apps

# Verificar se o Prometheus descobriu o target
# Acesse: http://prometheus.lab.local/targets

# Verificar logs do Prometheus
kubectl logs -n monitoring -l app.kubernetes.io/name=prometheus --tail=50

# Testar o endpoint de métricas diretamente
kubectl port-forward -n apps svc/api-node 3000:80
curl http://localhost:3000/metrics
```

---

### 5. KEDA não está escalando

**Sintoma:** Fila crescendo mas workers não aumentam.

```bash
# Verificar status do ScaledObject
kubectl describe scaledobject worker-python-rabbitmq-scaler -n apps

# Verificar logs do KEDA
kubectl logs -n keda -l app=keda-operator --tail=100

# Verificar TriggerAuthentication
kubectl describe triggerauthentication rabbitmq-trigger-auth -n apps

# Testar conectividade com RabbitMQ
kubectl run test --rm -it --image=busybox -n apps -- \
  nc -zv rabbitmq.middleware.svc.cluster.local 5672

# Verificar se o HPA foi criado pelo KEDA
kubectl get hpa -n apps
```

---

### 6. Loki não recebe logs

**Sintoma:** Logs não aparecem no Grafana/Loki.

```bash
# Verificar se o Promtail está rodando em todos os nodes
kubectl get pods -n logging -l app.kubernetes.io/name=promtail

# Verificar logs do Promtail
kubectl logs -n logging -l app.kubernetes.io/name=promtail --tail=50

# Verificar se o Loki está recebendo dados
kubectl port-forward -n logging svc/loki 3100:3100
curl http://localhost:3100/ready
curl http://localhost:3100/metrics | grep loki_ingester

# Testar query no Loki
curl -G http://localhost:3100/loki/api/v1/query \
  --data-urlencode 'query={namespace="apps"}' | jq
```

---

### 7. ArgoCD não sincroniza

**Sintoma:** Application no ArgoCD mostra "OutOfSync" ou "Degraded".

```bash
# Ver status da Application
kubectl get application -n argocd

# Ver detalhes
kubectl describe application lab-apps -n argocd

# Forçar sincronização manual
kubectl patch application lab-apps -n argocd \
  --type merge \
  --patch '{"operation":{"sync":{"revision":"HEAD"}}}'

# Ver logs do ArgoCD
kubectl logs -n argocd -l app.kubernetes.io/name=argocd-application-controller --tail=50
```

---

## Comandos de Debug Avançados

```bash
# Executar shell em um pod
kubectl exec -it <pod-name> -n <namespace> -- /bin/sh

# Debug com container efêmero (sem modificar o pod)
kubectl debug -it <pod-name> -n <namespace> \
  --image=busybox \
  --target=<container-name>

# Copiar arquivo do pod para local
kubectl cp <namespace>/<pod-name>:/path/to/file ./local-file

# Port-forward para debug
kubectl port-forward -n <namespace> pod/<pod-name> 8080:3000

# Ver configuração resolvida do pod (com variáveis expandidas)
kubectl get pod <pod-name> -n <namespace> -o json | \
  jq '.spec.containers[0].env'

# Verificar RBAC — quem pode fazer o quê
kubectl auth can-i list pods -n apps --as=system:serviceaccount:apps:apps-service-account

# Verificar NetworkPolicies ativas
kubectl get networkpolicy -A

# DNS troubleshooting
kubectl run dns-test --rm -it --image=busybox -- nslookup rabbitmq.middleware.svc.cluster.local
```

---

## Ferramentas Recomendadas

```bash
# k9s — TUI para Kubernetes (muito útil!)
k9s

# stern — logs de múltiplos pods
stern -n apps api-node

# kubectx/kubens — trocar contexto/namespace rapidamente
kubectx devops-lab
kubens apps

# kubectl-neat — limpa output do kubectl
kubectl get pod <name> -o yaml | kubectl neat

# kube-capacity — ver capacidade dos nodes
kubectl-capacity
```

---

## Problemas Conhecidos (kind + WSL)

### Registry local inacessível pelos nodes

**Sintoma:** `ImagePullBackOff` com `connection refused` para `registry.localhost:5050`

**Causa:** O registry foi criado com `-p 127.0.0.1:5050:5000` (só loopback) ou o hostname resolve para IPv6 dentro dos nodes.

**Solução:**
```bash
# Recriar o registry escutando em todas as interfaces
docker stop registry.localhost && docker rm registry.localhost
docker run -d --name registry.localhost --restart=always \
  -p 0.0.0.0:5050:5000 registry:2
docker network connect kind registry.localhost

# Corrigir o mirror nos nodes (usar IP interno, porta 5000)
REGISTRY_IP=$(docker inspect registry.localhost \
  --format '{{(index .NetworkSettings.Networks "kind").IPAddress}}')

for node in $(kind get nodes --name devops-lab); do
  docker exec $node sed -i \
    "s|endpoint = .*registry.localhost.*|endpoint = [\"http://${REGISTRY_IP}:5000\"]|g" \
    /etc/containerd/config.toml
  docker exec $node systemctl restart containerd
done
```

### KEDA ScaledObject com erro "mode must be specified"

**Sintoma:** `kubectl describe scaledobject` mostra `mode must be specified`

**Solução:** Adicionar `mode: QueueLength` no metadata do trigger RabbitMQ:
```yaml
triggers:
  - type: rabbitmq
    metadata:
      mode: QueueLength   # obrigatório nas versões recentes do KEDA
      value: "10"
```

### RabbitMQ PRECONDITION_FAILED ao declarar fila

**Sintoma:** Worker/consumer crashando com `inequivalent arg 'x-message-ttl'`

**Causa:** A fila foi criada pelo producer com `x-message-ttl=3600000` mas o worker tenta redeclará-la sem esse argumento.

**Solução:** Usar `passive=True` na declaração:
```python
channel.queue_declare(queue=QUEUE, durable=True, passive=True)
```

### IP do WSL muda após reinicialização

**Sintoma:** URLs `*.lab.local` param de funcionar no Windows após reiniciar o WSL.

**Solução:**
```bash
# No WSL: ver o novo IP
bash scripts/wsl-info.sh

# No Windows PowerShell (como Admin): atualizar o hosts
.\scripts\update-windows-hosts.ps1
```
