# Enterprise Bot Take-Home Submission

This repository contains the containerized Python service, Helm chart, local setup automation, and Part 4 debugging lab.

## Prerequisites

Install and configure:

- Docker with a running Linux engine
- kind
- kubectl
- Helm
- Bash (`./setup.sh` is a Bash script)

The setup script validates these commands and the Docker daemon before continuing.

## Quick start

From the repository root:

```bash
./setup.sh
```

The script:

1. Builds `enterprise-bot-part1:dev` from `service/Dockerfile`.
2. Creates or reuses kind cluster `demo`.
3. Loads the image into the cluster.
4. Installs or upgrades ingress-nginx.
5. Creates namespace `demo`.
6. Installs or upgrades Helm release `demo` with chart `chart/`.
7. Waits for the ingress controller and application Deployment.

The script is safe to run repeatedly.

## Verify the application

After setup:

```bash
curl --header "Host: demo.local" http://127.0.0.1/healthz
curl --header "Host: demo.local" http://127.0.0.1/
```

The health endpoint returns HTTP 200. The root endpoint returns the configured application name, version, and Pod hostname.

Runtime configuration can be overridden through Helm:

```bash
helm upgrade --install demo ./chart --namespace demo --set config.appName=test-app --set config.version=9.8.7
```

## Docker and service validation

Build the image:

```bash
docker build -t enterprise-bot-part1:dev ./service
```

Run it with custom values:

```bash
docker run --rm -d --name enterprise-bot-test \
  -e APP_NAME="Enterprise Bot Alpha" \
  -e VERSION="1.0.0" \
  -p 18080:8080 \
  enterprise-bot-part1:dev

curl --fail http://127.0.0.1:18080/
curl --fail --include http://127.0.0.1:18080/healthz
docker exec enterprise-bot-test id
docker rm -f enterprise-bot-test
```

The container runs as UID/GID `10001` and Gunicorn listens on port `8080`.

## Helm validation

Lint and render the chart:

```bash
helm lint ./chart
helm template demo ./chart
```

Render with overrides:

```bash
helm template demo ./chart \
  --set replicaCount=3 \
  --set config.appName=test-app \
  --set config.version=9.8.7 \
  --set ingress.host=test.local \
  --set image.repository=custom-service \
  --set image.tag=v2
```

The default chart uses two replicas, image `enterprise-bot-part1:dev`, ConfigMap values `enterprise-bot` and `1.0.0`, host `demo.local`, and port `8080`.

## Resource requests and limits

The chart uses:

- Requests: `100m` CPU and `128Mi` memory.
- Limits: `500m` CPU and `256Mi` memory.

These values are intentionally small for a local two-replica Flask/Gunicorn demo. They reserve enough scheduling capacity for startup while limiting burst usage. They have not been load-tested and should be revised after application profiling.

The lab chart's resources are separate and follow the lab namespace's `LimitRange` guardrails.

## Part 4 lab

Run and verify the lab:

```bash
cd lab
./scenario.sh up
./scenario.sh verify
```

Do not modify `lab/scenario.sh` or `lab/cluster-state/`.

## Current Part 4 status

The latest actual `./scenario.sh verify` run reports 9 passing and 2 failing checks:

Passing:

- Migration Job completed.
- Backend Deployment ready.
- Gateway Deployment ready.
- Worker Deployment ready.
- Metrics Deployment ready.
- No CrashLoopBackOff pods.
- Reporter ServiceAccount can list pods.
- Backend answers on `/healthz`.
- Gateway reports `"backend":"ok"`.

Remaining failures:

- Reporter Deployment: `0/1` ready.
- Reporter `/report` does not return a pod count.

The reporter currently returns HTTP 503 from `/healthz` and `/report` with `parse pod list: unexpected end of JSON input`. The chart and logs do not establish a confirmed chart or binary root cause. The repository therefore does not claim that Part 4 is complete.

## Deliberately skipped work

- A private container registry and immutable release tagging were skipped; the local setup uses `enterprise-bot-part1:dev`. The risk is that a mutable tag can make deployments less reproducible.
- TLS is skipped for the local Ingress and remains HTTP. The risk is insecure traffic outside a trusted local environment.
- Horizontal Pod Autoscaling, PodDisruptionBudgets, NetworkPolicies, and secrets management were skipped. The risks are limited burst scaling, reduced availability during disruption, less network isolation, and weaker secret controls.
- Dependency and image vulnerability scanning, signing, and CI/CD are skipped. The risk is that new vulnerable dependencies or images may ship without a gate.
- The unresolved reporter response must not be hidden or disabled. A submission must include honest evidence for this remaining lab failure.

## Production readiness changes

For production, add:

- Immutable image digests and a private registry.
- HTTPS/TLS and an appropriate ingress policy.
- Stronger resource sizing based on profiling and load tests.
- Liveness/readiness tuning based on measured startup behavior.
- HPA, PDB, topology spread constraints, and anti-affinity.
- NetworkPolicies and least-privilege identities.
- Secret management and image/dependency scanning.
- Structured logging, metrics, tracing, and alerting.
- CI/CD with chart linting and deterministic setup tests.

## How I used AI

GitHub Copilot was used to inspect the assignment, generate the initial Python/Docker/Helm/setup structures, and collect live validation evidence. It also assisted with Part 4 diagnosis and documentation. The work was corrected against actual command output, live Kubernetes state, and the supplied scenario; no validation result or recording was presented without real evidence. The unresolved reporter issue is documented explicitly rather than fabricated.
