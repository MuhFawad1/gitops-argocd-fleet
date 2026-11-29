# ADR 0003: Admission policies as Kyverno CEL policies, with keyless signature checks

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

Every cluster must enforce the same baseline for workloads: resource requests and limits,
probes, no `:latest` images, and only images built by this portfolio's release
pipelines. Kyverno 1.20 serves the CEL-based `policies.kyverno.io/v1` types and no
longer accepts the older `ClusterPolicy` objects this repository started with.

## Decision

- `ValidatingPolicy` for requests and limits, probes, and image tags.
  `ImageValidatingPolicy` for signatures. All of them deny, and all of them apply only
  to namespaces labelled `policy.fleet.gitops/enforce: "true"`. Platform namespaces opt
  in deliberately rather than by default.
- Signature verification is cosign keyless against the public Sigstore instance. The
  certificate identity must be a `release.yml` workflow in a `MuhFawad1` repository,
  running on a semantic-version tag:

  ```text
  ^https://github\.com/MuhFawad1/[a-z0-9-]+/\.github/workflows/release\.yml@refs/tags/v[0-9]+\.[0-9]+\.[0-9]+$
  ```

  An image pushed by hand, or built on a branch, is rejected even though it sits in the
  same registry.
- `mutateDigest` rewrites admitted images to their digest, so the image that runs is the
  image that was verified.

## Consequences

- Policies are unit-tested with `kyverno test`, including a namespace without the
  enforce label. CI also verifies the real `llm-gateway:0.1.2` signature, and checks
  that the same image is rejected when a different repository is the required signer.
- The end-to-end run found an interaction between two policies. After `mutateDigest`, an
  image written as `name:latest` reaches validation as `name:latest@sha256:...`. A
  check for "ends with `:latest`" then passes it. The tag rule now also rejects
  `:latest@`, and a test case covers it.
- Signature checks call out to Rekor and the registry. The webhook timeout is 30
  seconds, and an outage of either service blocks new pods in enforced namespaces. That
  failure mode is intended for a supply-chain control.
