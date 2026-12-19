# Findings — Part 4 debug lab

Session recording: `lab/part4-session.log`.

## Defect 1 — Named image user

**Symptom:** All workloads initially remained in `CreateContainerConfigError`.

Actual output:

```text
Warning Failed ... container has runAsNonRoot and image has non-numeric user (nonroot), cannot verify user is non-root
```

**Cause:** The image declares `User="nonroot"`, which Kubernetes cannot verify when `runAsNonRoot: true` is combined with a named, non-numeric user.

**Fix:** Set `runAsUser: 65532` on affected workloads and the migration Job. The supplied image repository/tag was not changed.

**How found:** `kubectl get/describe` showed `CreateContainerConfigError`; `docker image inspect` showed `Config.User="nonroot"`.

## Defect 2 — Invalid migration Job restart policy

**Symptom:**

```text
Job.batch "migrate" is invalid: spec.template.spec.restartPolicy: Required value: valid values: "OnFailure", "Never"
```

**Cause:** The migration Job used `restartPolicy: Always`, which is invalid for Jobs.

**Fix:** Set `restartPolicy: Never`.

**How found:** The initial `./scenario.sh up` returned the Helm server-side validation error directly.

## Defect 3 — Metrics exceeded the namespace CPU ceiling

**Symptom:** The metrics pod used `cpu: 2` requests and `cpu: 4` limits while the namespace LimitRange allowed at most `1` CPU per container.

**Cause:** Metrics resource values violated `debug-lab-guardrails`.

**Fix:** Changed metrics resources to `50m` request and `200m` limit, with `64Mi`/`128Mi` memory.

**How found:** Compared `cluster-state/limits.yaml` with the metrics values and live pod configuration.

## Defect 4 — Gateway used the wrong namespace

**Symptom:**

```text
BACKEND_URL: "http://backend.default.svc:8080"
```

**Cause:** The backend Service is in `debug-lab`, not `default`.

**Fix:** Changed `BACKEND_URL` to `http://backend.debug-lab.svc:8080`.

**How found:** Compared the gateway environment with the live Service name and namespace. Direct gateway response later confirmed:

```json
{"app":"gateway","backend":"ok","backend_url":"http://backend.debug-lab.svc:8080","self":"ok","version":"2.0.0"}
```

## Defect 5 — Reporter RoleBinding granted the wrong ServiceAccount

**Symptom:**

```text
kubectl auth can-i list pods --as=system:serviceaccount:debug-lab:reporter
no
```

**Cause:** The RoleBinding subject was `default`, while the reporter pod uses ServiceAccount `reporter`.

**Fix:** Changed the subject to `reporter` and retained pod `get`, `list`, and `watch` permissions.

**How found:** Combined `auth can-i` with inspection of the `reporter-read` RoleBinding.

## Defect 6 — Supplied image runtime assumptions differed from the chart

**Symptom:**

```text
listening on :8081 (image default is 8081; set PORT to override)
FATAL: worker could not initialise its cache: mkdir /tmp/app-cache: read-only file system
```

**Cause:** The image defaults to port `8081`, while the chart uses port `8080`. The worker also needs writable cache storage despite `readOnlyRootFilesystem: true`.

**Fix:** Set `PORT=8080` for workload environments and added a writable `emptyDir` at `/tmp/app-cache` for the worker.

**How found:** Compared live application logs with chart ports and the worker security-context read-only filesystem.

---

## Confirmed investigation results

### Backend and gateway

Independent curl probes returned HTTP 200:

```text
{"status":"ok"}
HTTP_STATUS=200
CURL_EXIT=0
```

```text
{"app":"gateway","backend":"ok","backend_url":"http://backend.debug-lab.svc:8080","self":"ok","version":"2.0.0"}
HTTP_STATUS=200
CURL_EXIT=0
```

The scenario's exact conditional probe produced:

```text
PROBE_BACKEND=ok
PROBE_GATEWAY_BODY={"app":"gateway","backend":"ok","backend_url":"http://backend.debug-lab.svc:8080","pod":"gateway-5c84df6b8-9blwj","self":"ok","version":"2.0.0"}
PROBE_DNS=fail
```

The DNS result only concerns the `nslookup backend` probe; backend and gateway HTTP connectivity are established independently.

### Reporter Kubernetes API access

The reporter Deployment uses ServiceAccount `reporter`, namespace `debug-lab`, port `8080`, and the projected token/CA volume.

Authorization evidence:

```text
kubectl auth can-i get pods --as=system:serviceaccount:debug-lab:reporter
yes

kubectl auth can-i list pods --as=system:serviceaccount:debug-lab:reporter
yes
```

A separate pod using the reporter ServiceAccount and CA returned HTTP 200 and a valid PodList JSON response:

```text
HTTP_STATUS=200
namespace=debug-lab
token_bytes=1185
ca_bytes=1107
```

The reporter application's own response remains unresolved:

```text
pod list failed: parse pod list: unexpected end of JSON input
GET /healthz -> 503
```

Port-forwarding the existing reporter Pod reproduced:

```text
HTTP/1.1 503 Service Unavailable
{"error":"parse pod list: unexpected end of JSON input","status":"unhealthy"}
```

### Binary investigation

Image metadata shows the Go binary entrypoint and default environment:

```text
Entrypoint=["/eb-debug-app"]
User="nonroot"
SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
```

Binary strings confirm the reporter constructs:

```text
https://kubernetes.default.svc/api/v1/namespaces/debug-lab/pods?limit=100
pod list failed: %v
unexpected end of JSON input
```

The binary uses Go HTTP/TLS and `encoding/json.Unmarshal`, but available evidence does not establish the HTTP status or body received by the process. Therefore, a Go HTTP/TLS defect is not confirmed.

### Rejected or inconclusive investigation changes

The following attempted chart changes did not change reporter readiness or pod-list parsing and were removed:

- Reporter host aliases for `kubernetes.default.svc`
- Extra reporter Kubernetes API environment variables
- Reporter cache environment and cache volume additions

Ephemeral debug containers were also tested. The containers could confirm network/DNS/TCP capability, but they did not inherit the reporter Pod's projected token/CA mount and therefore could not capture an authenticated API response.

No chart fix has been established for the reporter parsing issue from available evidence.

## Latest `scenario.sh verify` result

```text
PASS migrate Job completed
PASS deployment backend: 1/1 ready
PASS deployment gateway: 1/1 ready
PASS deployment worker: 1/1 ready
FAIL deployment reporter: 0/1 ready
PASS deployment metrics: 1/1 ready
PASS no pods in CrashLoopBackOff
PASS ServiceAccount debug-lab/reporter can list pods
PASS backend answers on http://backend:8080/healthz
PASS gateway /status reports backend=ok
FAIL reporter /report does not return a pod count

9 checks passing, 2 checks failing
```

The two remaining failures are:

1. Reporter Deployment readiness: `0/1`.
2. Reporter `/report` does not return a pod count.

## Submission status

Part 4 is not complete until the supplied verifier is all-green.

The reporter PodList parsing issue remains unresolved. The evidence does not justify claiming a reporter chart root cause, a binary defect, or an invented HTTP response.
