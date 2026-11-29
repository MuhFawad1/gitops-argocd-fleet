# ADR 0004: Judge a canary by its own pods' error ratio

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

A canary analysis that looks at the whole service averages the canary with the stable
pods. At 34% weight, a canary failing every request shows up as a 34% error rate, but at
lower weights a bad release can hide below the threshold. The analysis needs the
canary's own numbers.

## Decision

- A PodMonitor scrapes the gateway's admin port and copies the
  `rollouts-pod-template-hash` pod label onto every series. Argo Rollouts sets that
  label, and it differs between stable and canary pods.
- The AnalysisTemplate takes the canary hash as an argument (`podTemplateHashValue:
  Latest`) and measures the 5xx ratio of those pods only:

  ```promql
  (sum(rate(llm_gateway_requests_total{status=~"5..", rollouts_pod_template_hash="{{args.canary-hash}}"}[2m])) or vector(0))
  /
  sum(rate(llm_gateway_requests_total{rollouts_pod_template_hash="{{args.canary-hash}}"}[2m]))
  ```

  `or vector(0)` makes a canary with no errors read as 0. Only a canary with no
  traffic at all returns an empty result.

- Steps: 34% weight, analysis, 67%, a two-minute pause, analysis, then promotion. Each
  analysis waits one minute (`initialDelay`, two 15-second scrapes plus margin), then
  takes three one-minute measurements; two failures abort and roll back.
- After the delay, an empty result (no traffic) passes. A canary with no traffic has
  produced no evidence that it is broken, and blocking on "no data" would stop every
  deploy to a quiet cluster.

## Consequences

The first end-to-end runs on a local cluster, under synthetic traffic, found three
problems. Each is fixed and covered here or in llm-gateway:

| Found | Effect | Fix |
|---|---|---|
| Without `or vector(0)`, a healthy canary has no 5xx series and the ratio is empty | every healthy canary passed on "no data", so the analysis checked nothing | `or vector(0)` on the numerator |
| The analysis starts as soon as the canary pods are ready, before Prometheus has scraped them twice | a broken release passed its first analysis on empty results and reached 67% of pods | `initialDelay: 1m` |
| Every ReplicaSet mounted the same ConfigMap | after a correct abort, the stable pods that scaled back up read the broken config and served 503s | llm-gateway 0.1.1: one immutable ConfigMap per config (its ADR 0005) |

With the fixes in place, on the same cluster:

- A healthy release: six measurements, all `[0]`, then promotion to stable.
- A release whose upstreams fail every call: `[1]` on both of its first measurements,
  aborted at 34% about two minutes after its pod started. The stable pods that scaled
  back up served only 200s.

Further consequences:

- The 1% threshold is a burn rate of 2 against the gateway's 99.5% availability SLO
  (see monitoring-observability-stack). A release that would spend the error budget
  twice as fast as allowed never reaches all pods.
- Passing on no traffic means a canary that receives none is promoted unexamined.
  A minimum request count per measurement is on the roadmap for low-traffic clusters.
