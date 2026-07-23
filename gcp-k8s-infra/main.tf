terraform {
  required_version = ">= 1.3.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

# ---------------------------------------------------------------------------
# Networking: custom VPC + subnet (Singapore)
# ---------------------------------------------------------------------------

resource "google_compute_network" "vpc" {
  name                    = var.network_name
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

resource "google_compute_subnetwork" "subnet" {
  name          = var.subnet_name
  ip_cidr_range = var.subnet_cidr
  region        = var.region
  network       = google_compute_network.vpc.id

  private_ip_google_access = true
}

# ---------------------------------------------------------------------------
# Shared instance metadata (SSH key injection is optional)
# ---------------------------------------------------------------------------

locals {
  ssh_metadata = var.ssh_public_key_path == "" ? {} : {
    ssh-keys = "${var.ssh_user}:${file(var.ssh_public_key_path)}"
  }
}

# ---------------------------------------------------------------------------
# Master Node: e2-standard-2, 50GB, Ubuntu 22.04, standard (no spot)
# ---------------------------------------------------------------------------

resource "google_compute_instance" "master" {
  name         = "k8s-master"
  machine_type = "e2-standard-2"
  zone         = var.zone

  tags = ["k8s", "k8s-master"]

  boot_disk {
    initialize_params {
      image = var.ubuntu_image
      size  = 50
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id

    # Ephemeral public IP
    access_config {}
  }

  metadata = local.ssh_metadata
}

# ---------------------------------------------------------------------------
# CPU Worker Nodes x2: e2-standard-4, 50GB, Ubuntu 22.04, SPOT
# ---------------------------------------------------------------------------

resource "google_compute_instance" "cpu_worker" {
  count        = 2
  name         = "k8s-cpu-worker-${count.index + 1}"
  machine_type = "e2-standard-4"
  zone         = var.zone

  tags = ["k8s", "k8s-worker", "k8s-cpu-worker"]

  scheduling {
    provisioning_model          = "SPOT"
    preemptible                 = true
    automatic_restart           = false
    instance_termination_action = "STOP"
  }

  boot_disk {
    initialize_params {
      image = var.ubuntu_image
      size  = 50
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id
    access_config {}
  }

  metadata = local.ssh_metadata
}

# ---------------------------------------------------------------------------
# GPU Worker Node: n1-standard-4 + 1x nvidia-tesla-t4, 100GB, Ubuntu 22.04, SPOT
# ---------------------------------------------------------------------------

resource "google_compute_instance" "gpu_worker" {
  name         = "k8s-gpu-worker-1"
  machine_type = "n1-standard-4"
  zone         = var.zone

  tags = ["k8s", "k8s-worker", "k8s-gpu-worker"]

  guest_accelerator {
    type  = "nvidia-tesla-t4"
    count = 1
  }

  # GPUs require the instance to STOP (terminate) on host maintenance.
  # SPOT VMs also mandate a non-MIGRATE maintenance policy.
  scheduling {
    provisioning_model          = "SPOT"
    preemptible                 = true
    automatic_restart           = false
    on_host_maintenance         = "TERMINATE"
    instance_termination_action = "STOP"
  }

  boot_disk {
    initialize_params {
      image = var.ubuntu_image
      size  = 100
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id
    access_config {}
  }

  metadata = local.ssh_metadata
}
