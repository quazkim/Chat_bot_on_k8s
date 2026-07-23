# ---------------------------------------------------------------------------
# Allow all internal traffic within the VPC (node-to-node, pod control plane)
# ---------------------------------------------------------------------------

resource "google_compute_firewall" "allow_internal" {
  name    = "${var.network_name}-allow-internal"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["0-65535"]
  }

  allow {
    protocol = "udp"
    ports    = ["0-65535"]
  }

  allow {
    protocol = "icmp"
  }

  # Protocol 4 (IP-in-IP) for the Calico IPIP overlay between nodes.
  allow {
    protocol = "4"
  }

  source_ranges = [var.subnet_cidr]
}

# ---------------------------------------------------------------------------
# Allow external ingress: SSH (22), K8s API (6443), HTTP (80), HTTPS (443)
# ---------------------------------------------------------------------------

resource "google_compute_firewall" "allow_external" {
  name    = "${var.network_name}-allow-external"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["22", "6443", "80", "443"]
  }

  source_ranges = var.ssh_source_ranges
  target_tags   = ["k8s"]
}

# ---------------------------------------------------------------------------
# Allow external ingress to the Kubernetes NodePort range (30000-32767).
# Needed so the ingress-nginx controller (baremetal/NodePort) is reachable
# from the internet via any worker node's external IP.
# ---------------------------------------------------------------------------

resource "google_compute_firewall" "allow_nodeport" {
  name    = "${var.network_name}-allow-nodeport"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["30000-32767"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["k8s-worker"]
}
