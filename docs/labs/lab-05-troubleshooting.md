# 🧪 Lab 05 — Troubleshooting Avançado

## Cenários de Debug

### Cenário 1: CrashLoopBackOff

```bash
# Simular CrashLoopBackOff
kubectl run crash-test \
  --image=busybox \
  --namespace=apps \
  --restart=Always \
  -- sh -c "echo 'Iniciando...'; sleep 5; exit 1"

# Investigar
kubectl get pod crash-test -n apps
kubectl describe pod crash-test -n apps
kubectl logs crash-test -n apps --previous

# Limpar
kubectl delete pod crash-test -n apps
```

### Cenário 2: ImagePullBackOff

```bash
# Simular ImagePullBackOff
kubectl run pull-error \
  --image=registry.localhost:5050/imagem-que-nao-existe:latest \
  --namespace=apps

# Investigar
kubectl describe pod pull-error -n apps | grep -A 10 Events

# Limpar
kubectl delete pod pull-error -n apps
```

### Cenário 3: Readiness Probe Falhando

```bash
# Simular probe falhando
kubectl run probe-fail \
  --image=nginx \
  --namespace=apps \
  --port=80

kubectl patch pod probe-fail -n apps --type='json' -p='[
  {
    "op": "add",
    "path": "/spec/containers/0/readinessProbe",
    "value": {
      "httpGet": {"path": "/nao-existe", "port": 80},
      "initialDelaySeconds": 5,
      "periodSeconds": 5
    }
  }
]'

# Observar
kubectl get pod probe-fail -n apps -w
kubectl describe pod probe-fail -n apps | grep -A 5 "Readiness"

# Limpar
kubectl delete pod probe-fail -n apps
```

### Cenário 4: DNS Interno

```bash
# Testar resolução DNS
kubectl run dns-debug --rm -it --image=busybox -- sh

# Dentro do pod:
nslookup api-node.apps.svc.cluster.local
nslookup rabbitmq.middleware.svc.cluster.local
nslookup kubernetes.default.svc.cluster.local

# Verificar /etc/resolv.conf
cat /etc/resolv.conf
```

### Cenário 5: Ingress não funciona

```bash
# Verificar Ingress
kubectl get ingress -n apps -o yaml

# Verificar se o IngressClass existe
kubectl get ingressclass

# Verificar logs do NGINX
kubectl logs -n ingress-nginx \
  $(kubectl get pod -n ingress-nginx -l app.kubernetes.io/name=ingress-nginx -o jsonpath='{.items[0].metadata.name}') \
  --tail=50

# Testar diretamente no Service (bypass do Ingress)
kubectl port-forward -n apps svc/api-node 8080:80
curl http://localhost:8080/health
```
