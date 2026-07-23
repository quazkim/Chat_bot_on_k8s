#!/usr/bin/env bash
#
# deploy-frontend.sh - Build/push the chatbot image and deploy Module 3
# (frontend + ingress-nginx) onto the existing kubeadm cluster.
#
# Usage:
#   export DOCKERHUB_USERNAME=youruser
#   ./deploy-frontend.sh
#   # or
#   ./deploy-frontend.sh youruser
#   # skip the docker build if the image already exists locally:
#   ./deploy-frontend.sh youruser --skip-build
#
# Assumes KUBECONFIG is already set (run on k8s-master, same as k8s-setup.sh).
# Idempotent: safe to re-run.

set -euo pipefail

# ----------------------------------------------------------------------------
# Configuration
# ----------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_REPO="genai-frontend"
IMAGE_TAG="latest"
INGRESS_NS="ingress-nginx"
INGRESS_MANIFEST="https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.9.5/deploy/static/provider/baremetal/deploy.yaml"

# ----------------------------------------------------------------------------
# Helpers (English code, Vietnamese status messages)
# ----------------------------------------------------------------------------
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

step()  { echo -e "\n${YELLOW}==> $*${NC}"; }
info()  { echo -e "    $*"; }
ok()    { echo -e "${GREEN}[OK] $*${NC}"; }
error() { echo -e "${RED}[LỖI] $*${NC}" >&2; }

# ----------------------------------------------------------------------------
# Argument parsing: positional username + optional --skip-build
# ----------------------------------------------------------------------------
SKIP_BUILD=false
for arg in "$@"; do
  case "${arg}" in
    --skip-build) SKIP_BUILD=true ;;
    -h|--help)
      grep '^#' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    -*) error "Tham số không hợp lệ: ${arg}"; exit 1 ;;
    *)  DOCKERHUB_USERNAME="${arg}" ;;
  esac
done

# Fall back to the env var if no positional username was given.
DOCKERHUB_USERNAME="${DOCKERHUB_USERNAME:-}"
if [[ -z "${DOCKERHUB_USERNAME}" ]]; then
  error "Chưa có DOCKERHUB_USERNAME. Đặt biến môi trường hoặc truyền qua tham số."
  info  "Ví dụ: DOCKERHUB_USERNAME=youruser ./deploy-frontend.sh"
  info  "Hoặc:  ./deploy-frontend.sh youruser"
  exit 1
fi

IMAGE="${DOCKERHUB_USERNAME}/${IMAGE_REPO}:${IMAGE_TAG}"

# ----------------------------------------------------------------------------
# Step a) Build and push the Docker image
# ----------------------------------------------------------------------------
build_and_push() {
  if [[ "${SKIP_BUILD}" == true ]] && docker image inspect "${IMAGE}" >/dev/null 2>&1; then
    info "Đã có image ${IMAGE} ở local và bật --skip-build → bỏ qua bước build."
  else
    step "Build Docker image ${IMAGE}"
    docker build -t "${IMAGE}" "${SCRIPT_DIR}/frontend"
    ok "Build image thành công"
  fi

  step "Push image lên Docker Hub: ${IMAGE}"
  docker push "${IMAGE}"
  ok "Push image thành công"
}

# ----------------------------------------------------------------------------
# Step b) Apply the frontend Deployment + Service
# ----------------------------------------------------------------------------
apply_frontend() {
  step "Triển khai frontend (Deployment + Service)"
  # Substitute the image placeholder on the fly so k8s/frontend.yaml stays generic.
  sed "s|<DOCKERHUB_USERNAME>/${IMAGE_REPO}:${IMAGE_TAG}|${IMAGE}|g" \
    "${SCRIPT_DIR}/k8s/frontend.yaml" | kubectl apply -f -
  ok "Đã apply chatbot-frontend"
}

# ----------------------------------------------------------------------------
# Step c) Install ingress-nginx only if not already present
# ----------------------------------------------------------------------------
install_ingress() {
  step "Cài đặt ingress-nginx (baremetal provider)"
  if kubectl get namespace "${INGRESS_NS}" >/dev/null 2>&1; then
    info "Namespace ${INGRESS_NS} đã tồn tại → bỏ qua cài đặt ingress-nginx."
  else
    kubectl apply -f "${INGRESS_MANIFEST}"
    ok "Đã apply manifest ingress-nginx"
  fi
}

# ----------------------------------------------------------------------------
# Step d) Wait for the controller pod to be Running/Ready
# ----------------------------------------------------------------------------
wait_for_ingress() {
  step "Chờ pod ingress-nginx-controller sẵn sàng (Running)"
  # The controller pod is created a moment after the namespace; retry the wait.
  kubectl wait --namespace "${INGRESS_NS}" \
    --for=condition=ready pod \
    --selector=app.kubernetes.io/component=controller \
    --timeout=180s
  ok "ingress-nginx-controller đã Running"
}

# ----------------------------------------------------------------------------
# Step e) Apply the Ingress resource
# ----------------------------------------------------------------------------
apply_ingress_rule() {
  step "Triển khai Ingress route (path / → chatbot-frontend-service:8501)"
  kubectl apply -f "${SCRIPT_DIR}/k8s/ingress.yaml"
  ok "Đã apply chatbot-ingress"
}

# ----------------------------------------------------------------------------
# Step f) Read the NodePort and print access instructions
# ----------------------------------------------------------------------------
print_access_info() {
  step "Lấy NodePort của ingress-nginx-controller (port 80)"
  local node_port
  node_port="$(kubectl -n "${INGRESS_NS}" get svc ingress-nginx-controller \
    -o jsonpath='{.spec.ports[?(@.port==80)].nodePort}')"

  if [[ -z "${node_port}" ]]; then
    error "Không đọc được NodePort của ingress-nginx-controller."
    exit 1
  fi

  echo ""
  echo -e "${GREEN}============================================================${NC}"
  echo -e "${GREEN} Triển khai hoàn tất! Chatbot đang chạy sau ingress-nginx.${NC}"
  echo -e "${GREEN}============================================================${NC}"
  echo -e "${GREEN} NodePort (HTTP/80) = ${node_port}${NC}"
  echo ""
  echo -e "${GREEN} Để truy cập từ bên ngoài:${NC}"
  echo -e "${GREEN} 1) Mở firewall GCP cho dải NodePort 30000-32767:${NC}"
  echo -e "    (đã có sẵn trong firewall.tf → chạy 'terraform apply')"
  echo -e "${GREEN} 2) Lấy external IP của bất kỳ node worker nào:${NC}"
  echo -e "    gcloud compute instances list"
  echo -e "${GREEN} 3) Mở trình duyệt:${NC}"
  echo -e "${GREEN}    http://<EXTERNAL_IP_NODE>:${node_port}/${NC}"
  echo -e "${GREEN}============================================================${NC}"
  echo ""
}

# ----------------------------------------------------------------------------
# Entry point
# ----------------------------------------------------------------------------
main() {
  build_and_push
  apply_frontend
  install_ingress
  wait_for_ingress
  apply_ingress_rule
  print_access_info
  ok "deploy-frontend.sh chạy xong."
}

main
