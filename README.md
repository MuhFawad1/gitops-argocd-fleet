# gitops-argocd-fleet: one platform on EKS, AKS and GKE

[![CI](https://github.com/MuhFawad1/gitops-argocd-fleet/actions/workflows/ci.yml/badge.svg)](https://github.com/MuhFawad1/gitops-argocd-fleet/actions/workflows/ci.yml)
[![End-to-end](https://github.com/MuhFawad1/gitops-argocd-fleet/actions/workflows/e2e.yml/badge.svg)](https://github.com/MuhFawad1/gitops-argocd-fleet/actions/workflows/e2e.yml)
![Argo CD 3.6](https://img.shields.io/badge/argo%20cd-3.6-EF7B4D)
![Kyverno 1.20](https://img.shields.io/badge/kyverno-1.20-1F6FEB)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

An Argo CD fleet that gives every Kubernetes cluster the same platform. The platform
has:

- certificates, secrets from the cloud's secret manager, admission policies, progressive
  delivery and monitoring
- a production workload, [llm-gateway](https://github.com/MuhFawad1/llm-gateway),
  released by canary with automated analysis

A cluster joins by registering one labelled Secret. Its `cloud` label (aws, azure,
gcp, local) selects everything that differs between clouds. The manifests themselves
are the same everywhere.

The whole fleet runs end to end on a local cluster, and CI boots it on kind for every
pull request.

```mermaid
flowchart LR
    G[(this repo)] --> R[root app: fleet/]
    R --> P[AppProjects<br/>platform · workloads]
    R --> A[ApplicationSets]
    S[[cluster Secrets<br/>cloud=aws|azure|gcp|local<br/>fleet.gitops/revision]] --> A
    A --> ADD[add-ons<br/>cert-manager · external-secrets<br/>kyverno · argo-rollouts<br/>kube-prometheus-stack · metrics-server]
    A --> CFG[platform config<br/>policies · ClusterSecretStore]
    A --> W[llm-gateway<br/>chart from its repo @ v0.1.2<br/>+ Rollout · analysis · HPA]
    ADD & CFG & W --> K1[EKS] & K2[AKS] & K3[GKE] & K4[local]
```

## What every cluster gets

| Layer | Component | Version | Notes |
|---|---|---|---|
| Add-on | cert-manager | v1.21.3 | CRDs managed by the chart |
| Add-on | External Secrets Operator | 2.15.0 | cloud identity per cluster, no static credentials |
| Add-on | Kyverno | 3.10.0 (Kyverno 1.20) | CEL policies, cosign keyless verification |
| Add-on | Argo Rollouts | 2.43.12 | canary releases with Prometheus analysis |
| Add-on | kube-prometheus-stack | 94.2.2 | scrapes PodMonitors and ServiceMonitors from every namespace |
| Add-on | metrics-server | 3.14.0 | EKS and local only; AKS and GKE manage their own |
| Config | admission policies | | requests/limits, probes, no `:latest`, signed images only |
| Config | ClusterSecretStore `platform` | | Secrets Manager, Key Vault, Secret Manager, or a fake store |
| Workload | llm-gateway | v0.1.2 | canary 34% → 67% → 100%, gated on the canary's own 5xx ratio |

Two AppProjects limit the blast radius. `platform` may install cluster-scoped
resources from a fixed list of chart repositories. `workloads` may deploy only into
`llm-gateway`, and the only cluster-scoped kind it may create is Namespace.

## How the clouds differ

The objects are identical on every cloud. Only values files and overlays differ, and
the `cloud` label chooses them ([ADR 0005](docs/adr/0005-cloud-differences-in-values-only.md)).

| | AWS (EKS) | Azure (AKS) | GCP (GKE) |
|---|---|---|---|
| Pod credentials | EKS Pod Identity | Entra Workload ID | Workload Identity Federation for GKE |
| Secrets | Secrets Manager | Key Vault | Secret Manager |
| Gateway upstream | Claude on Bedrock, then Claude API | Azure OpenAI, then Claude API | Claude on Vertex AI, then Claude API |
| metrics-server | from this fleet | managed | managed |

## Run it locally

You need a local cluster (kind, OrbStack, Docker Desktop) and kubectl.

```bash
make bootstrap                    # Argo CD v3.6.3, the cluster Secret (cloud=local), the root app
make bootstrap REVISION=my-branch # run the whole fleet from a branch instead of main
make status                       # applications, the rollout and its analysis runs
```

Once Argo CD has synced everything, all nine applications are Synced and Healthy. To
give the canary analysis something to measure, start synthetic traffic:

```bash
kubectl apply -f examples/traffic.yaml   # 4 workers in a namespace the gateway's NetworkPolicy admits
```

Offline checks:

```bash
make validate          # kubeconform: fleet, every cloud overlay, the rollout objects
make policies          # kyverno test: 19 cases
make verify-signature  # the real llm-gateway:0.1.2 signature against the policy
```

## Verified end to end

These results come from a local run (OrbStack, Kubernetes 1.36), and CI repeats the
first three on kind:

- **Convergence.** All 9 generated applications reach Synced/Healthy from an empty
  cluster, with no manual step after `make bootstrap`. On a GitHub-hosted runner, the
  fleet goes from an empty kind cluster to all nine healthy in about four minutes.
- **Admission.** A `:latest` image in an enforced namespace is denied: `Policy
  disallow-latest-tag failed: The latest tag is not allowed; pin a version.`
- **Signatures.** The `ghcr.io/muhfawad1/llm-gateway:0.1.2` pods pass cosign keyless
  verification against the release workflow's identity. Kyverno then rewrites them to
  the verified digest.
- **Good canary.** A release under synthetic traffic passed both analysis runs, six
  measurements of its own pods' error ratio, all `[0]`, and was promoted to stable.
- **Bad canary.** A release whose upstreams fail every call measured `[1]` and was
  aborted at 34%, about two minutes after its pod started. The stable pods that scaled
  back up kept their own config and served only 200s.
- **Pod replacement.** Deleting a gateway pod under traffic failed no requests: 200 of
  200 succeeded while it drained.
- **Secrets.** On the local cluster, the ExternalSecret materialises the gateway's keys
  from the fake store. The same object reads from the cloud secret manager on EKS, AKS
  and GKE.

The first runs of these tests found four problems: a canary analysis that passed on no
data, a ConfigMap shared across ReplicaSets that undid rollbacks, an upgrade that briefly
rendered a mixed chart and image, and connections refused while pods shut down. The
fixes are in [ADR 0004](docs/adr/0004-canary-analysis-on-canary-pods.md),
[ADR 0002](docs/adr/0002-workload-chart-from-its-own-repository.md), and llm-gateway
[0.1.1](https://github.com/MuhFawad1/llm-gateway/releases/tag/v0.1.1) and
[0.1.2](https://github.com/MuhFawad1/llm-gateway/releases/tag/v0.1.2).

## What CI checks

| Workflow | Job | Proves |
|---|---|---|
| CI | Manifests | every fleet object, overlay and rollout object passes Kubernetes and CRD schemas (strict) |
| CI | Add-ons | each add-on's values render with its pinned chart, once per cloud |
| CI | Policies | 19 Kyverno test cases; the real release signature passes; the same image fails when a different signer is required |
| CI | Contract | the gateway chart at `v0.1.2`, rendered with each cloud's values, produces a config the released binary accepts (`-check`) |
| End-to-end | Fleet on kind | Argo CD runs the fleet at the commit under test; all applications become Healthy, the gateway pods only after their signatures verify; `:latest` is denied |

All actions are pinned to commit SHAs, and Dependabot keeps them current.

## Add a cluster

Register the cluster with Argo CD as a Secret with the fleet labels. Usually the
Terraform that creates the cluster writes this Secret: the `argocd-cluster` module in
[terraform-multicloud-modules](https://github.com/MuhFawad1/terraform-multicloud-modules)
does it for EKS, AKS and GKE. It also creates the workload identities and secret stores
this fleet expects. For EKS:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: eks-prod-use1
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    cloud: aws
    env: prod
  annotations:
    fleet.gitops/revision: v1.4.0     # optional: pin this cluster to a fleet release
type: Opaque
stringData:
  name: eks-prod-use1
  server: https://ABCD1234.gr7.us-east-1.eks.amazonaws.com
  config: |
    {"awsAuthConfig": {"clusterName": "prod-use1", "roleARN": "arn:aws:iam::111122223333:role/argocd-fleet"},
     "tlsClientConfig": {"caData": "<base64 CA>"}}
```

Every ApplicationSet picks the cluster up on its next reconcile. To move a cluster to
a new fleet release, change its annotation
([ADR 0001](docs/adr/0001-cluster-labels-and-revision-pinning.md)).

## Design decisions

| ADR | Decision |
|---|---|
| [0001](docs/adr/0001-cluster-labels-and-revision-pinning.md) | Select clusters by label; pin each cluster to a fleet revision |
| [0002](docs/adr/0002-workload-chart-from-its-own-repository.md) | Deploy the workload chart from its own repository; layer the Rollout on with `workloadRef` |
| [0003](docs/adr/0003-admission-policies-in-kyverno-cel.md) | Admission policies as Kyverno CEL policies, with keyless signature checks |
| [0004](docs/adr/0004-canary-analysis-on-canary-pods.md) | Judge a canary by its own pods' error ratio |
| [0005](docs/adr/0005-cloud-differences-in-values-only.md) | Keep cloud differences in values files and overlays |

## Layout

```text
bootstrap/            the root Application
clusters/             cluster registration for a local cluster (cloud=local)
fleet/                AppProjects and ApplicationSets: what runs where
platform/addons/      Helm values per add-on: values.yaml + values-<cloud>.yaml
platform/config/      Kyverno policies (base), ClusterSecretStore per cloud (overlays), policy tests
workloads/llm-gateway values per cloud; rollout/ holds the Rollout, analysis, HPA, secrets
docs/adr/             design decisions
```

## Related

- [terraform-multicloud-modules](https://github.com/MuhFawad1/terraform-multicloud-modules):
  the EKS, AKS and GKE clusters, identities and secret stores this fleet runs on
- [llm-gateway](https://github.com/MuhFawad1/llm-gateway): the workload and its chart
- [monitoring-observability-stack](https://github.com/MuhFawad1/monitoring-observability-stack):
  the SLO behind the canary threshold

## Roadmap

- Canary tests in CI: a healthy and a broken release on kind, asserting promotion and
  abort.
- A minimum request count per analysis measurement, so a quiet canary cannot pass
  unexamined.
- Argo CD notifications for sync failures and aborted rollouts.
- Traffic-router canaries (Gateway API) for exact weights independent of replica count.
- Fleet releases: tag this repository and move `env=prod` clusters by annotation only
  after `env=dev` has been healthy on the same tag.
- Kyverno policy reports exported to Prometheus, with an alert on new violations.

## License

[MIT](LICENSE)
