# ADR 0001: Select clusters by label and pin each cluster to a revision

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The same platform has to run on EKS, AKS, GKE and local clusters. One Application per
cluster per component, written by hand, grows with the product of the two. It drifts
quickly, and nobody can say which version of the platform a given cluster is running.

Changes to the platform itself also need a way to reach one cluster before the rest.
That covers a dev cluster, a canary region, or a CI cluster testing a pull request.

## Decision

- A cluster joins the fleet by registering an Argo CD cluster Secret with two labels:
  `cloud` (aws, azure, gcp, local) and `env`. Nothing else in the repository changes.
- Every ApplicationSet uses the clusters generator with a label selector. Per-cloud
  behaviour comes from `values-<cloud>.yaml` files and `overlays/<cloud>` directories,
  chosen by the `cloud` label, never from per-cluster copies.
- The cluster Secret carries an annotation, `fleet.gitops/revision`. Every generated
  Application reads this repository at that revision, and falls back to `main`:

  ```yaml
  targetRevision: '{{ default "main" (index .metadata.annotations "fleet.gitops/revision") }}'
  ```

- `goTemplateOptions: ["missingkey=error"]` turns a missing label into a generation
  error rather than an Application pointing at a path that does not exist.

## Consequences

- Adding a cluster is one Secret, usually created by the Terraform that builds the
  cluster. A cluster is removed by deleting the Secret, and its Applications are pruned.
- A platform change can be rolled out cluster by cluster by moving the annotation from
  a branch or tag to the next one. CI uses the same mechanism: the end-to-end workflow
  annotates a kind cluster with the commit under test, so the whole fleet runs that
  commit and nothing from `main`.
- Third-party charts are still pinned by version in the ApplicationSets. The annotation
  pins only this repository's values and manifests.
