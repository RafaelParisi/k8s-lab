# 🧪 Lab 04 — GitOps com ArgoCD

## Objetivo
Entender o fluxo GitOps: fazer uma mudança no Git e observar o ArgoCD aplicar automaticamente.

## Conceitos
- GitOps: Git como fonte da verdade
- Sync automático vs manual
- Self-healing: ArgoCD reverte mudanças manuais
- Drift detection

---

## Passo 1: Acessar o ArgoCD

```bash
# Obter senha
make argocd-password

# Acessar: http://argocd.lab.local
# Usuário: admin
# Senha: (saída do comando acima)
```

---

## Passo 2: Observar o estado atual

No ArgoCD UI:
1. Veja as Applications criadas
2. Clique em **lab-apps**
3. Observe o grafo de recursos
4. Verifique que está **Synced** e **Healthy**

---

## Passo 3: Fazer uma mudança manual (drift)

```bash
# Escalar manualmente a API para 5 réplicas
kubectl scale deployment api-node -n apps --replicas=5

# Verificar no ArgoCD — deve mostrar "OutOfSync"
# O ArgoCD detectou que o cluster divergiu do Git
```

Observe no ArgoCD:
- Status muda para **OutOfSync**
- O deployment aparece em amarelo/vermelho
- O ArgoCD mostra a diferença (diff)

---

## Passo 4: Self-healing

Como o `selfHeal: true` está configurado, o ArgoCD vai reverter automaticamente:

```bash
# Aguardar ~30 segundos
kubectl get deployment api-node -n apps

# O ArgoCD vai reverter para 2 réplicas (valor no Git)
```

---

## Passo 5: Fazer uma mudança via Git

Para simular uma mudança legítima:

```bash
# Editar o manifesto
vim manifests/apps/api-node.yaml
# Mudar replicas: 2 para replicas: 3

# Commit e push
git add manifests/apps/api-node.yaml
git commit -m "feat: aumentar réplicas da API para 3"
git push

# O ArgoCD vai detectar a mudança e aplicar automaticamente
# (polling a cada 3 minutos por padrão, ou via webhook)
```

---

## Passo 6: Forçar sync manual

```bash
# Via CLI do ArgoCD
argocd app sync lab-apps

# Via kubectl
kubectl patch application lab-apps -n argocd \
  --type merge \
  --patch '{"operation":{"sync":{"revision":"HEAD"}}}'
```

---

## Perguntas para Reflexão

1. Qual é a diferença entre `prune: true` e `prune: false`?
2. Por que é importante ter `selfHeal: true` em produção?
3. Como você configuraria o ArgoCD para usar webhooks ao invés de polling?
4. O que é uma "App of Apps" pattern no ArgoCD?
