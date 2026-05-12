# =============================================================================
# Makefile — DevOps/Platform Engineering Lab
# =============================================================================
# Uso: make <target>
# Exemplo: make setup
# =============================================================================

SHELL := /bin/bash
.DEFAULT_GOAL := help

# Variáveis do cluster
CLUSTER_NAME    := devops-lab
KIND_VERSION    := v0.22.0
# O contexto do kind tem o prefixo "kind-"
KUBE_CONTEXT    := kind-$(CLUSTER_NAME)
REGISTRY_NAME   := registry.localhost
REGISTRY_PORT   := 5050
KUBECONFIG_PATH := $(HOME)/.kube/config

# Namespaces
NS_MONITORING   := monitoring
NS_LOGGING      := logging
NS_TRACING      := tracing
NS_GITOPS       := argocd
NS_MIDDLEWARE   := middleware
NS_APPS         := apps
NS_KEDA         := keda
NS_INGRESS      := ingress-nginx
NS_CERTMANAGER  := cert-manager

# Cores para output
RED    := \033[0;31m
GREEN  := \033[0;32m
YELLOW := \033[1;33m
BLUE   := \033[0;34m
NC     := \033[0m # No Color

# =============================================================================
# TARGETS PRINCIPAIS
# =============================================================================

.PHONY: help
help: ## Mostra esta ajuda
	@echo ""
	@echo "$(BLUE)╔══════════════════════════════════════════════════════════╗$(NC)"
	@echo "$(BLUE)║         DevOps/Platform Engineering Lab                  ║$(NC)"
	@echo "$(BLUE)╚══════════════════════════════════════════════════════════╝$(NC)"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  $(GREEN)%-30s$(NC) %s\n", $$1, $$2}'
	@echo ""

.PHONY: setup
setup: ## 🚀 Setup completo do laboratório (tudo)
	@echo "$(BLUE)🚀 Iniciando setup completo do laboratório...$(NC)"
	@bash scripts/create-cluster.sh
	@bash scripts/install-base.sh
	@bash scripts/install-observability.sh
	@bash scripts/install-keda.sh
	@bash scripts/install-middleware.sh
	@bash scripts/install-argocd.sh
	@bash scripts/deploy-apps.sh
	@echo "$(GREEN)✅ Setup completo! Execute 'make status' para verificar.$(NC)"

.PHONY: destroy
destroy: ## 💥 Destroi o cluster completamente
	@echo "$(RED)⚠️  Destruindo o cluster $(CLUSTER_NAME)...$(NC)"
	@bash scripts/destroy-cluster.sh

.PHONY: status
status: ## 📊 Status geral do cluster
	@echo "$(BLUE)📊 Status do Cluster$(NC)"
	@echo "---"
	@kubectl get nodes -o wide
	@echo ""
	@echo "$(BLUE)📦 Pods por namespace:$(NC)"
	@kubectl get pods -A --field-selector=status.phase!=Running 2>/dev/null | head -30 || true
	@echo ""
	@echo "$(BLUE)🔄 Deployments:$(NC)"
	@kubectl get deployments -A

# =============================================================================
# CLUSTER
# =============================================================================

.PHONY: create-cluster
create-cluster: ## Cria o cluster kind
	@bash scripts/create-cluster.sh

.PHONY: destroy-cluster
destroy-cluster: ## Destroi o cluster kind
	@bash scripts/destroy-cluster.sh

.PHONY: cluster-info
cluster-info: ## Informações do cluster
	@kubectl cluster-info --context $(KUBE_CONTEXT)
	@kubectl get nodes -o wide

# =============================================================================
# INSTALAÇÃO DE COMPONENTES
# =============================================================================

.PHONY: install-base
install-base: ## Instala componentes base (ingress, cert-manager, metrics-server)
	@bash scripts/install-base.sh

.PHONY: install-observability
install-observability: ## Instala stack de observability
	@bash scripts/install-observability.sh

.PHONY: install-keda
install-keda: ## Instala KEDA para autoscaling
	@bash scripts/install-keda.sh

.PHONY: install-middleware
install-middleware: ## Instala middleware (PostgreSQL, Redis, RabbitMQ, MinIO)
	@bash scripts/install-middleware.sh

.PHONY: install-argocd
install-argocd: ## Instala ArgoCD para GitOps
	@bash scripts/install-argocd.sh

.PHONY: deploy-apps
deploy-apps: ## Deploy das aplicações de teste
	@bash scripts/deploy-apps.sh

# =============================================================================
# OBSERVABILITY
# =============================================================================

.PHONY: grafana-password
grafana-password: ## Mostra a senha do Grafana
	@kubectl get secret -n $(NS_MONITORING) grafana \
		-o jsonpath="{.data.admin-password}" | base64 --decode; echo

.PHONY: argocd-password
argocd-password: ## Mostra a senha inicial do ArgoCD
	@kubectl -n $(NS_GITOPS) get secret argocd-initial-admin-secret \
		-o jsonpath="{.data.password}" | base64 --decode; echo

.PHONY: open-dashboards
open-dashboards: ## Abre os dashboards no browser
	@echo "$(BLUE)Abrindo dashboards...$(NC)"
	@xdg-open http://grafana.lab.local 2>/dev/null || open http://grafana.lab.local 2>/dev/null || true
	@xdg-open http://argocd.lab.local 2>/dev/null || open http://argocd.lab.local 2>/dev/null || true
	@xdg-open http://jaeger.lab.local 2>/dev/null || open http://jaeger.lab.local 2>/dev/null || true

# =============================================================================
# LOAD TESTS
# =============================================================================

.PHONY: load-test
load-test: ## Executa teste de carga básico
	@bash scripts/run-load-tests.sh basic

.PHONY: load-test-heavy
load-test-heavy: ## Executa teste de carga pesado
	@bash scripts/run-load-tests.sh heavy

.PHONY: load-test-spike
load-test-spike: ## Executa teste de spike
	@bash scripts/run-load-tests.sh spike

# =============================================================================
# CHAOS ENGINEERING
# =============================================================================

.PHONY: chaos-kill-pod
chaos-kill-pod: ## Mata um pod aleatório no namespace apps
	@bash scripts/inject-failure.sh kill-pod

.PHONY: chaos-network
chaos-network: ## Simula falha de rede
	@bash scripts/inject-failure.sh network

.PHONY: chaos-memory
chaos-memory: ## Simula memory leak
	@bash scripts/inject-failure.sh memory-leak

.PHONY: chaos-cpu
chaos-cpu: ## Simula CPU stress
	@bash scripts/inject-failure.sh cpu-stress

.PHONY: chaos-db
chaos-db: ## Simula indisponibilidade do banco
	@bash scripts/inject-failure.sh db-down

# =============================================================================
# DEBUGGING
# =============================================================================

.PHONY: logs
logs: ## Logs de uma aplicação (uso: make logs APP=api-node)
	@stern -n $(NS_APPS) $(APP) 2>/dev/null || \
		kubectl logs -n $(NS_APPS) -l app=$(APP) --tail=100 -f

.PHONY: debug-pod
debug-pod: ## Debug de um pod (uso: make debug-pod POD=nome-do-pod)
	@kubectl debug -n $(NS_APPS) $(POD) -it --image=busybox --share-processes

.PHONY: top-nodes
top-nodes: ## Uso de recursos dos nodes
	@kubectl top nodes

.PHONY: top-pods
top-pods: ## Uso de recursos dos pods
	@kubectl top pods -A --sort-by=memory

.PHONY: events
events: ## Eventos recentes do cluster
	@kubectl get events -A --sort-by='.lastTimestamp' | tail -30

.PHONY: describe-hpa
describe-hpa: ## Descreve todos os HPAs
	@kubectl get hpa -A
	@kubectl describe hpa -A

.PHONY: describe-scaledobjects
describe-scaledobjects: ## Descreve todos os ScaledObjects do KEDA
	@kubectl get scaledobjects -A
	@kubectl describe scaledobjects -A

# =============================================================================
# UTILITÁRIOS
# =============================================================================

.PHONY: port-forward-grafana
port-forward-grafana: ## Port-forward do Grafana (localhost:3000)
	@kubectl port-forward -n $(NS_MONITORING) svc/grafana 3000:80

.PHONY: port-forward-prometheus
port-forward-prometheus: ## Port-forward do Prometheus (localhost:9090)
	@kubectl port-forward -n $(NS_MONITORING) svc/prometheus-operated 9090:9090

.PHONY: port-forward-jaeger
port-forward-jaeger: ## Port-forward do Jaeger (localhost:16686)
	@kubectl port-forward -n $(NS_TRACING) svc/jaeger-query 16686:16686

.PHONY: port-forward-argocd
port-forward-argocd: ## Port-forward do ArgoCD (localhost:8080)
	@kubectl port-forward -n $(NS_GITOPS) svc/argocd-server 8080:443

.PHONY: rabbitmq-queue-size
rabbitmq-queue-size: ## Mostra tamanho das filas RabbitMQ
	@kubectl exec -n $(NS_MIDDLEWARE) \
		$(shell kubectl get pod -n $(NS_MIDDLEWARE) -l app=rabbitmq -o jsonpath='{.items[0].metadata.name}') \
		-- rabbitmqctl list_queues name messages

.PHONY: scale
scale: ## Escala uma aplicação (uso: make scale APP=worker-python REPLICAS=5)
	@kubectl scale deployment -n $(NS_APPS) $(APP) --replicas=$(REPLICAS)

.PHONY: restart
restart: ## Reinicia um deployment (uso: make restart APP=api-node)
	@kubectl rollout restart deployment -n $(NS_APPS) $(APP)

.PHONY: watch-pods
watch-pods: ## Observa pods em tempo real
	@watch -n 2 kubectl get pods -A

.PHONY: check-prereqs
check-prereqs: ## Verifica pré-requisitos
	@bash scripts/check-prereqs.sh

.PHONY: add-hosts
add-hosts: ## Adiciona entradas no /etc/hosts
	@bash scripts/add-hosts.sh

.PHONY: registry-list
registry-list: ## Lista imagens no registry local
	@curl -s http://$(REGISTRY_NAME):$(REGISTRY_PORT)/v2/_catalog | jq

.PHONY: kind-load
kind-load: ## Carrega uma imagem diretamente nos nodes kind (alternativa ao registry)
	@kind load docker-image $(IMAGE) --name $(CLUSTER_NAME)

.PHONY: build-apps
build-apps: ## Build das imagens das aplicações
	@bash scripts/build-apps.sh

.PHONY: push-apps
push-apps: ## Push das imagens para o registry local
	@bash scripts/push-apps.sh
