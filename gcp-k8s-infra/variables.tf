variable "project_id" {
  description = "The GCP project ID to deploy resources into."
  type        = string
}

variable "region" {
  description = "The GCP region for the subnet and regional resources."
  type        = string
  default     = "asia-southeast1"
}

variable "zone" {
  description = "The GCP zone for the compute instances (Singapore)."
  type        = string
  default     = "asia-southeast1-a"
}

variable "network_name" {
  description = "Name of the custom VPC network."
  type        = string
  default     = "k8s-vpc"
}

variable "subnet_name" {
  description = "Name of the subnet."
  type        = string
  default     = "k8s-subnet"
}

variable "subnet_cidr" {
  description = "Primary CIDR range for the subnet."
  type        = string
  default     = "10.10.0.0/24"
}

variable "ssh_source_ranges" {
  description = "Source CIDR ranges permitted to reach the external firewall ports (SSH, K8s API, HTTP/S). Restrict this in production."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "ubuntu_image" {
  description = "Ubuntu 22.04 LTS boot image family."
  type        = string
  default     = "ubuntu-os-cloud/ubuntu-2204-lts"
}

variable "ssh_user" {
  description = "Username for SSH key-based access injected via metadata."
  type        = string
  default     = "k8sadmin"
}

variable "ssh_public_key_path" {
  description = "Path to the SSH public key file to inject into instance metadata. Leave empty to skip key injection (rely on OS Login)."
  type        = string
  default     = ""
}
