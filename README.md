# ⚙️ GitOps ArgoCD Fleet

[![ArgoCD](https://img.shields.io/badge/ArgoCD-2.9+-00C7B7?logo=argo)](https://argo-cd.readthedocs.io/)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-1.28+-326CE5?logo=kubernetes)](https://kubernetes.io/)
[![Helm](https://img.shields.io/badge/Helm-3.0+-0F1689?logo=helm)](https://helm.sh/)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

Production GitOps implementation using ArgoCD with the App of Apps pattern, multi-environment deployments, and progressive delivery with Argo Rollouts.

## 🎯 Overview

This repository demonstrates a complete GitOps workflow for Kubernetes using ArgoCD. It includes infrastructure applications, sample workloads, helm charts, and Kustomize overlays for managing applications across dev, staging, and production environments.

### ✨ Key Features

- **App of Apps Pattern**: Hierarchical application management
- **Multi-Environment**: Dev, Staging, Production with environment-specific configurations
- **Secret Management**: Sealed Secrets for encrypted secrets in Git
- **Progressive Delivery**: Canary and blue-green deployments with Argo Rollouts
- **Infrastructure as Code**: ArgoCD, cert-manager, ingress-nginx, and more
- **GitOps Principles**: Git as single source of truth for cluster state
- **Self-Healing**: Automatic sync and drift detection

## 📁 Repository Structure

```
├── infrastructure/              # Platform infrastructure apps
│   ├── argocd/                # ArgoCD installation
│   ├── cert-manager/          # Certificate management
│   ├── ingress-nginx/         # Ingress controller
│   ├── sealed-secrets/        # Sealed Secrets controller
│   ├── prometheus/            # Monitoring stack
│   └── argo-rollouts/         # Progressive delivery
├── applications/              # Application deployments
│   ├── dev/                  # Development environment
│   ├── staging/              # Staging environment
│   └── production/           # Production environment
├── helm-charts/              # Custom Helm charts
│   ├── web-app/
│   └── api-service/
├── kustomize-overlays/       # Kustomize configurations
│   ├── base/
│   ├── dev/
│   ├── staging/
│   └── production/
└── bootstrap/                # Initial cluster bootstrap
    └── root-app.yaml         # App of Apps root
```

## 🏗️ Architecture

```mermaid
graph TB
    Git[Git Repository<br/>Single Source of Truth]
    
    subgraph "ArgoCD Control Plane"
        RootApp[Root Application<br/>App of Apps]
        
        subgraph "Infrastructure Apps"
            Infra1[cert-manager]
            Infra2[ingress-nginx]
            Infra3[sealed-secrets]
            Infra4[prometheus]
        end
        
        subgraph "Application Apps"
            AppDev[Dev Apps]
            AppStaging[Staging Apps]
            AppProd[Production Apps]
        end
    end
    
    subgraph "Kubernetes Cluster"
        subgraph "Infrastructure"
            CM[Cert Manager Pods]
            IN[Nginx Ingress Pods]
            SS[Sealed Secrets Controller]
            PM[Prometheus Stack]
        end
        
        subgraph "Workloads"
            Dev[Dev Namespace]
            Staging[Staging Namespace]
            Prod[Production Namespace]
        end
    end
    
    Git -->|Monitors| RootApp
    RootApp -->|Manages| Infra1
    RootApp -->|Manages| Infra2
    RootApp -->|Manages| Infra3
    RootApp -->|Manages| AppDev
    RootApp -->|Manages| AppStaging
    RootApp -->|Manages| AppProd
    
    Infra1 -->|Deploys| CM
    Infra2 -->|Deploys| IN
    Infra3 -->|Deploys| SS
    AppDev -->|Deploys| Dev
    AppStaging -->|Deploys| Staging
    AppProd -->|Deploys| Prod
```

## 🚀 Quick Start

### Prerequisites

- Kubernetes cluster (1.28+)
- kubectl configured
- Helm 3.0+
- ArgoCD CLI (optional)

### 1. Bootstrap ArgoCD

```bash
# Create ArgoCD namespace
kubectl create namespace argocd

# Install ArgoCD
kubectl apply -n argocd -f infrastructure/argocd/install.yaml

# Wait for ArgoCD to be ready
kubectl wait --for=condition=available --timeout=300s \
  deployment/argocd-server -n argocd

# Get initial admin password
kubectl  -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d

# Port forward to access UI
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

### 2. Deploy Root Application (App of Apps)

```bash
# Apply root application
kubectl apply -f bootstrap/root-app.yaml

# Watch ArgoCD deploy all applications
kubectl get applications -n argocd --watch
```

### 3. Access ArgoCD UI

```bash
# Open browser
open https://localhost:8080

# Login with:
# Username: admin
# Password: <from step 1>
```

## 📊 Application Management

### App of Apps Pattern

The root application (`bootstrap/root-app.yaml`) manages all other applications:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: root-app
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/MuhFawad1/gitops-argocd-fleet
    targetRevision: main
    path: applications/production
  destination:
    server: https://kubernetes.default.svc
    namespace: argocd
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
```

### Multi-Environment Promotion

Promote changes through environments:

```bash
# 1. Merge to main -> Auto-deploy to dev
git checkout main
git merge feature/new-app
git push

# 2. Tag for staging
git tag -a staging-v1.2.0 -m "Staging release"
git push --tags

# 3. Tag for production (after validation)
git tag -a production-v1.2.0-m "Production release"
git push --tags
```

## 🔐 Secret Management

Using Sealed Secrets for encrypted secrets in Git:

```bash
# Install kubeseal CLI
brew install kubeseal

# Create a secret
kubectl create secret generic db-credentials \
  --from-literal=username=admin \
  --from-literal=password=secret123 \
  --dry-run=client -o yaml > secret.yaml

# Seal the secret
kubeseal --format=yaml < secret.yaml > sealed-secret.yaml

# Commit sealed secret to Git
git add sealed-secret.yaml
git commit -m "Add database credentials"
git push
```

## 🎯 Progressive Delivery

### Canary Deployment with Argo Rollouts

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Rollout
metadata:
  name: web-app
spec:
  replicas: 10
  strategy:
    canary:
      steps:
      - setWeight: 20      # 20% traffic to new version
      - pause: {duration: 5m}
      - setWeight: 50      # 50% traffic
      - pause: {duration: 5m}
      - setWeight: 80      # 80% traffic
      - pause: {duration: 5m}
  template:
    spec:
      containers:
      - name: web-app
        image: webapp:v2.0.0
```

### Blue-Green Deployment

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Rollout
metadata:
  name: api-service
spec:
  replicas: 3
  strategy:
    blueGreen:
      activeService: api-service-active
      previewService: api-service-preview
      autoPromotionEnabled: false
      scaleDownDelaySeconds: 300
  template:
    spec:
      containers:
      - name: api
        image: api:v3.0.0
```

## 📈 Monitoring & Observability

### ArgoCD Metrics

- **Application Health**: Track application sync status
- **Sync Performance**: Monitor sync duration and frequency
- **Drift Detection**: Alert on configuration drift

### Integration with Prometheus

```yaml
apiVersion: v1
kind: ServiceMonitor
metadata:
  name: argocd-metrics
spec:
  selector:
    matchLabels:
      app.kubernetes.io/name: argocd-metrics
  endpoints:
  - port: metrics
```

## 🔄 GitOps Workflow

### Development Flow

1. **Create Feature Branch**
   ```bash
   git checkout -b feature/new-app
   ```

2. **Add Application Manifest**
   ```bash
   # Add to applications/dev/
   vim applications/dev/new-app.yaml
   ```

3. **Test in Dev Environment**
   ```bash
   git commit -am "Add new app"
   git push origin feature/new-app
   # ArgoCD automatically syncs to dev
   ```

4. **Promote to Staging**
   ```bash
   # Copy to staging with environment-specific configs
   cp applications/dev/new-app.yaml applications/staging/
   # Update image tag, resources, etc.
   vim applications/staging/new-app.yaml
   ```

5. **Production Release**
   ```bash
   # After staging validation
   cp applications/staging/new-app.yaml applications/production/
   git tag -a prod-v1.0.0
   git push --tags
   ```

## 🛠️ Disaster Recovery

### Backup ArgoCD

```bash
# Export all applications
kubectl get applications -n argocd -o yaml > argocd-apps-backup.yaml

# Export application projects
kubectl get appprojects -n argocd -o yaml > argocd-projects-backup.yaml
```

### Restore Cluster

```bash
# 1. Bootstrap ArgoCD
kubectl apply -f infrastructure/argocd/install.yaml

# 2. Apply root application
kubectl apply -f bootstrap/root-app.yaml

# 3. ArgoCD will restore all applications from Git
```

## 📚 Best Practices

1. **Use App of Apps Pattern**: Manage applications hierarchically
2. **Environment Isolation**: Separate namespaces and configs per environment
3. **Automated Sync**: Enable auto-sync for non-production
4. **Manual Approval**: Production requires manual sync approval
5. **Sealed Secrets**: Never commit plain secrets to Git
6. **Health Checks**: Define custom health checks for CRDs
7. **Sync Waves**: Control deployment order with annotations
8. **Pruning**: Enable auto-pruning for resource cleanup

## 🤝 Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidelines.

## 📄 License

MIT License - see [LICENSE](LICENSE)

## 🙏 Resources

- [ArgoCD Documentation](https://argo-cd.readthedocs.io/)
- [Argo Rollouts](https://argoproj.github.io/argo-rollouts/)
- [Sealed Secrets](https://sealed-secrets.netlify.app/)
- [GitOps Principles](https://opengitops.dev/)

---

**⭐ Star this repository for GitOps best practices!**
