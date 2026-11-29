# ADR 0005: Keep cloud differences in values files and overlays

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

EKS, AKS and GKE differ in how pods get cloud credentials, where secrets live, which
model platform the gateway calls first, and which cluster components are already
managed. If those differences leak into templates or per-cloud copies of manifests,
the clouds drift apart and a fix on one never reaches the others.

## Decision

The objects are the same on every cloud. Only values files and Kustomize overlays,
chosen by the `cloud` label (ADR 0001), differ:

| Concern | AWS (EKS) | Azure (AKS) | GCP (GKE) | Local |
|---|---|---|---|---|
| Pod credentials | EKS Pod Identity, no annotation | Entra Workload ID: client-id annotation and pod label | Workload Identity Federation: GSA annotation | none |
| Secret store | Secrets Manager | Key Vault | Secret Manager | fake provider |
| Gateway primary upstream | Claude on Bedrock | Azure OpenAI | Claude on Vertex AI | mock |
| Gateway fallback | Claude API | Claude API | Claude API | mock |
| metrics-server | installed by the fleet | managed by AKS | managed by GKE | installed by the fleet |

- One ExternalSecret reads one secret named `llm-gateway`, a JSON object of environment
  variables. Each cloud's secret holds exactly the keys its gateway config needs (Azure
  adds `AZURE_OPENAI_API_KEY`). A flat name works on Key Vault and Secret Manager, which
  do not allow `/` in secret names.
- metrics-server has its own ApplicationSet, selected on `cloud In [aws, local]`.
  Installing it on AKS or GKE would conflict with the managed component.

## Consequences

- The cloud identities (IAM roles, managed identities, Google service accounts) and the
  secret stores are created by the Terraform that builds each cluster, not here:
  [terraform-multicloud-modules](https://github.com/MuhFawad1/terraform-multicloud-modules),
  whose tests pin the service-account names and the `llm-gateway` secret name this
  fleet depends on. The secret values are set outside Terraform.
  The client IDs and project names in the values files are placeholders for that output.
- CI renders every add-on and the gateway chart once per cloud, so a values file that a
  chart rejects fails before it reaches a cluster.
