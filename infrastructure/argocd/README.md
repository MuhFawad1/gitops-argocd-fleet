# ArgoCD Installation

Install ArgoCD in the cluster.

## Installation

```bash
kubectl create namespace argocd
kubectl apply -n argocd -f install.yaml
```

## Access

```bash
# Get initial password
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d

# Port forward
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

## install.yaml

Uses the official ArgoCD installation manifest:

```bash
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

Or download and commit to repository for version control.
