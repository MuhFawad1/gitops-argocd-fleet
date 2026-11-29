# ADR 0002: Deploy the workload chart from its own repository; layer the Rollout on top

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

llm-gateway ships a Helm chart in its own repository, tested in that repository's CI
against the image it releases. Copying the chart here would give it two sources of
truth that drift apart. The fleet also needs progressive delivery, an HPA and secrets
wired in a way that the application chart does not, and should not, know about.

## Decision

- The `llm-gateway` ApplicationSet has three sources:
  1. The chart from `MuhFawad1/llm-gateway` at a release tag (`v0.1.2`), with value
     files from this repository (`$fleet/workloads/llm-gateway/values*.yaml`).
  2. This repository as a `ref` source, so those value files resolve.
  3. `workloads/llm-gateway/rollout`, a Kustomize directory owned by the platform:
     Namespace, ExternalSecret, Rollout, AnalysisTemplate, HPA and PodMonitor.
- The Rollout uses `workloadRef` to the chart's Deployment, and the fleet values set the
  Deployment to `replicaCount: 0` with the chart's own HPA turned off. The chart keeps
  owning the pod template; Argo Rollouts owns the replicas and the release strategy.
- The HPA targets the Rollout, not the Deployment.

## Consequences

- Upgrading the gateway is one line: the chart's `targetRevision`. The fleet values set
  no image tag, so the chart's `appVersion` picks the image and both move together.
  An earlier layout also pinned the tag in `values.yaml`. Argo CD resolved the two
  sources at different moments, and one upgrade briefly rendered the new image with
  the old chart, an extra ReplicaSet that matched no release.
- CI renders the chart at that tag with each cloud's values and runs the released
  binary's `-check` against the result. A fleet value the gateway no longer accepts
  fails the pull request, not the sync.
- Argo CD shows the Deployment at zero replicas. That is expected, and the Deployment
  stays the place to read the pod template from.
- The `workloads` AppProject may deploy only into the `llm-gateway` namespace and may
  create only one cluster-scoped kind, Namespace.
