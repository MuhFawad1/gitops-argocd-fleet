.DEFAULT_GOAL := help

ARGOCD_VERSION ?= v3.6.3
REVISION ?= main
CRD_SCHEMAS := https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json
KUBECONFORM := kubeconform -strict -summary -schema-location default -schema-location '$(CRD_SCHEMAS)'

help: ## Show targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-17s\033[0m %s\n", $$1, $$2}'

validate: ## Schema-check the fleet, every cloud overlay and the rollout objects
	$(KUBECONFORM) fleet bootstrap clusters
	@for dir in platform/config/overlays/*/ workloads/llm-gateway/rollout/; do \
		echo "$$dir"; kustomize build "$$dir" | $(KUBECONFORM) || exit 1; \
	done

policies: ## Kyverno policy unit tests
	kyverno test platform/config/tests

verify-signature: ## Check the released llm-gateway image against the signature policy (network)
	cd platform/config/tests && kyverno apply ../base/policies/verify-signed-images.yaml \
		--resource signed-image-pod.yaml --values-file values.yaml

bootstrap: ## Install Argo CD in the current kube context and run the fleet at REVISION
	kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
	kubectl apply -n argocd --server-side --force-conflicts \
		-f https://raw.githubusercontent.com/argoproj/argo-cd/$(ARGOCD_VERSION)/manifests/install.yaml
	kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=5m
	kubectl apply -f clusters/local.yaml
	kubectl -n argocd annotate secret cluster-in-cluster fleet.gitops/revision=$(REVISION) --overwrite
	kubectl apply -f bootstrap/root.yaml
	kubectl -n argocd patch application fleet --type merge \
		-p '{"spec":{"source":{"targetRevision":"$(REVISION)"}}}'

status: ## Applications, the llm-gateway rollout and its analysis runs
	kubectl -n argocd get applications
	kubectl -n llm-gateway get rollout,analysisrun

.PHONY: help validate policies verify-signature bootstrap status
