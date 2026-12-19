#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLUSTER_NAME="demo"
NAMESPACE="demo"
RELEASE_NAME="demo"
IMAGE_REPOSITORY="enterprise-bot-part1"
IMAGE_TAG="dev"
INGRESS_RELEASE="ingress-nginx"
INGRESS_NAMESPACE="ingress-nginx"

fail() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "Required command '$1' was not found in PATH"
}

printf '==> Checking required commands\n'
require_command docker
require_command kind
require_command kubectl
require_command helm

printf '==> Checking Docker daemon\n'
docker info >/dev/null 2>&1 || fail "Docker daemon is unavailable"

printf '==> Building service image %s:%s\n' "$IMAGE_REPOSITORY" "$IMAGE_TAG"
docker build --tag "${IMAGE_REPOSITORY}:${IMAGE_TAG}" "$REPO_ROOT/service"

printf '==> Ensuring kind cluster '%s' exists\n' "$CLUSTER_NAME"
if kind get clusters | grep -Fxq "$CLUSTER_NAME"; then
  printf 'Reusing existing kind cluster %s\n' "$CLUSTER_NAME"
else
  cat <<'EOF' | kind create cluster --name demo --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    image: kindest/node:v1.31.4
    extraPortMappings:
      - containerPort: 80
        hostPort: 80
        protocol: TCP
      - containerPort: 443
        hostPort: 443
        protocol: TCP
EOF
fi

kubectl cluster-info >/dev/null 2>&1 || fail "Kind cluster '$CLUSTER_NAME' is not reachable"

printf '==> Loading image into kind cluster\n'
kind load docker-image "${IMAGE_REPOSITORY}:${IMAGE_TAG}" --name "$CLUSTER_NAME"

printf '==> Ensuring ingress-nginx is installed\n'
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx >/dev/null 2>&1 || true
helm repo update ingress-nginx
helm upgrade --install "$INGRESS_RELEASE" ingress-nginx/ingress-nginx \
  --namespace "$INGRESS_NAMESPACE" \
  --create-namespace \
  --set controller.service.type=NodePort \
  --set controller.hostPort.enabled=true \
  --set controller.hostPort.ports.http=80 \
  --set controller.hostPort.ports.https=443 \
  --set controller.ingressClassResource.name=nginx \
  --set controller.ingressClassResource.default=true \
  --wait \
  --timeout 5m

kubectl wait --namespace "$INGRESS_NAMESPACE" \
  --for=condition=Available deployment/ingress-nginx-controller \
  --timeout=5m

printf '==> Creating namespace %s\n' "$NAMESPACE"
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

printf '==> Installing or upgrading Helm release %s\n' "$RELEASE_NAME"
helm upgrade --install "$RELEASE_NAME" "$REPO_ROOT/chart" \
  --namespace "$NAMESPACE" \
  --create-namespace \
  --set "image.repository=${IMAGE_REPOSITORY}" \
  --set "image.tag=${IMAGE_TAG}" \
  --set "image.pullPolicy=IfNotPresent" \
  --set "ingress.className=nginx" \
  --wait \
  --atomic \
  --timeout 5m

printf '==> Waiting for application resources\n'
kubectl wait --namespace "$NAMESPACE" \
  --for=condition=Available deployment/demo-enterprise-bot \
  --timeout=5m

kubectl rollout status --namespace "$NAMESPACE" deployment/demo-enterprise-bot --timeout=5m
kubectl get --namespace "$NAMESPACE" configmap,service,deployment,ingress

printf '\nSetup complete. Verify the service with:\n'
printf '  curl --header "Host: demo.local" http://127.0.0.1/healthz\n'
printf '  curl --header "Host: demo.local" http://127.0.0.1/\n'
