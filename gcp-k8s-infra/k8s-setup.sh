#!/usr/bin/env bash
#
# k8s-setup.sh - Bootstrap a Kubernetes cluster on Ubuntu 22.04 with kubeadm.
#
# Usage:
#   sudo ./k8s-setup.sh common   # Run on ALL nodes (master + workers)
#   sudo ./k8s-setup.sh master   # Run ONLY on the master/control-plane node
#
# The script is idempotent: re-running it is safe and will not duplicate config.

set -euo pipefail

# ----------------------------------------------------------------------------
# Configuration
# ----------------------------------------------------------------------------
KUBERNETES_VERSION="1.30"                 # Minor version track for the pkg repo
POD_NETWORK_CIDR="192.168.0.0/16"         # Must match the Calico default
CALICO_MANIFEST="https://raw.githubusercontent.com/projectcalico/calico/v3.28.0/manifests/calico.yaml"

# ----------------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------------
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

step()  { echo -e "\n${YELLOW}==> $*${NC}"; }
info()  { echo -e "    $*"; }
ok()    { echo -e "${GREEN}[OK] $*${NC}"; }
error() { echo -e "${RED}[ERROR] $*${NC}" >&2; }

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    error "This script must be run as root (use sudo)."
    exit 1
  fi
}

usage() {
  cat <<EOF
Usage: $0 <mode>

Modes:
  common   Prepare a node (run on ALL nodes: master and workers)
  master   Initialize the control plane (run ONLY on the master node)

Examples:
  sudo $0 common
  sudo $0 master
EOF
}

# ----------------------------------------------------------------------------
# COMMON mode - runs on every node
# ----------------------------------------------------------------------------
setup_common() {
  step "Disabling swap (immediately and permanently)"
  swapoff -a
  # Comment out any active swap entries in /etc/fstab so it stays off after reboot.
  sed -i.bak -E 's/^([^#].*\sswap\s.*)$/#\1/' /etc/fstab
  ok "Swap disabled"

  step "Loading required kernel modules (overlay, br_netfilter)"
  cat <<EOF >/etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF
  modprobe overlay
  modprobe br_netfilter
  ok "Kernel modules loaded"

  step "Configuring sysctl params for Kubernetes networking"
  cat <<EOF >/etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
  sysctl --system >/dev/null
  ok "Sysctl params applied"

  step "Installing prerequisite packages"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq apt-transport-https ca-certificates curl gnupg
  ok "Prerequisites installed"

  step "Installing containerd"
  apt-get install -y -qq containerd
  ok "containerd installed"

  step "Generating containerd config and enabling SystemdCgroup"
  mkdir -p /etc/containerd
  containerd config default >/etc/containerd/config.toml
  # Enable the systemd cgroup driver (required to match kubelet's default).
  sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
  systemctl restart containerd
  systemctl enable containerd >/dev/null 2>&1 || true
  ok "containerd configured with SystemdCgroup = true and restarted"

  step "Adding the Kubernetes ${KUBERNETES_VERSION} apt repository"
  mkdir -p /etc/apt/keyrings
  # -f/--force so re-running overwrites the key non-interactively (idempotent).
  curl -fsSL "https://pkgs.k8s.io/core:/stable:/v${KUBERNETES_VERSION}/deb/Release.key" \
    | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
  chmod 644 /etc/apt/keyrings/kubernetes-apt-keyring.gpg
  echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v${KUBERNETES_VERSION}/deb/ /" \
    >/etc/apt/sources.list.d/kubernetes.list
  ok "Kubernetes repository added"

  step "Installing kubelet, kubeadm and kubectl"
  apt-get update -qq
  apt-get install -y -qq kubelet kubeadm kubectl
  apt-mark hold kubelet kubeadm kubectl
  systemctl enable kubelet >/dev/null 2>&1 || true
  ok "kubelet, kubeadm, kubectl installed and held"

  ok "COMMON setup complete on $(hostname)"
}

# ----------------------------------------------------------------------------
# MASTER mode - runs only on the control-plane node
# ----------------------------------------------------------------------------
setup_master() {
  step "Initializing the Kubernetes control plane with kubeadm"
  if [[ -f /etc/kubernetes/admin.conf ]]; then
    info "Control plane already initialized (/etc/kubernetes/admin.conf exists) - skipping kubeadm init."
  else
    kubeadm init --pod-network-cidr="${POD_NETWORK_CIDR}"
    ok "kubeadm init complete"
  fi

  step "Configuring kubectl for the invoking user"
  # When run via sudo, target the original user's home; otherwise root's.
  local target_user target_home
  target_user="${SUDO_USER:-$(whoami)}"
  target_home="$(getent passwd "${target_user}" | cut -d: -f6)"
  mkdir -p "${target_home}/.kube"
  cp -f /etc/kubernetes/admin.conf "${target_home}/.kube/config"
  chown "$(id -u "${target_user}")":"$(id -g "${target_user}")" "${target_home}/.kube/config"
  ok "KUBECONFIG set up at ${target_home}/.kube/config"

  # Use admin.conf directly for the rest of this script's kubectl calls.
  export KUBECONFIG=/etc/kubernetes/admin.conf

  step "Installing the Calico CNI"
  if kubectl get daemonset calico-node -n kube-system >/dev/null 2>&1; then
    info "Calico already installed - skipping."
  else
    kubectl apply -f "${CALICO_MANIFEST}"
    ok "Calico CNI applied"
  fi

  step "Generating the cluster join command"
  local join_cmd
  join_cmd="$(kubeadm token create --print-join-command)"

  echo ""
  echo -e "${GREEN}============================================================${NC}"
  echo -e "${GREEN} Cluster is ready. Run the following on each worker node:${NC}"
  echo -e "${GREEN}============================================================${NC}"
  echo -e "${GREEN}sudo ${join_cmd}${NC}"
  echo -e "${GREEN}============================================================${NC}"
  echo ""

  ok "MASTER setup complete on $(hostname)"
}

# ----------------------------------------------------------------------------
# Entry point
# ----------------------------------------------------------------------------
main() {
  local mode="${1:-}"

  case "${mode}" in
    common)
      require_root
      setup_common
      ;;
    master)
      require_root
      setup_master
      ;;
    -h|--help|help|"")
      usage
      [[ -z "${mode}" ]] && exit 1 || exit 0
      ;;
    *)
      error "Unknown mode: '${mode}'"
      usage
      exit 1
      ;;
  esac
}

main "$@"
