output "master_private_ip" {
  description = "Internal IP of the master node."
  value       = google_compute_instance.master.network_interface[0].network_ip
}

output "master_public_ip" {
  description = "External IP of the master node."
  value       = google_compute_instance.master.network_interface[0].access_config[0].nat_ip
}

output "cpu_worker_private_ips" {
  description = "Internal IPs of the CPU worker nodes."
  value       = [for i in google_compute_instance.cpu_worker : i.network_interface[0].network_ip]
}

output "cpu_worker_public_ips" {
  description = "External IPs of the CPU worker nodes."
  value       = [for i in google_compute_instance.cpu_worker : i.network_interface[0].access_config[0].nat_ip]
}

output "gpu_worker_private_ip" {
  description = "Internal IP of the GPU worker node."
  value       = google_compute_instance.gpu_worker.network_interface[0].network_ip
}

output "gpu_worker_public_ip" {
  description = "External IP of the GPU worker node."
  value       = google_compute_instance.gpu_worker.network_interface[0].access_config[0].nat_ip
}

output "all_instances" {
  description = "Consolidated map of every instance with its private and public IPs."
  value = {
    "k8s-master" = {
      private_ip = google_compute_instance.master.network_interface[0].network_ip
      public_ip  = google_compute_instance.master.network_interface[0].access_config[0].nat_ip
    }
    "k8s-cpu-worker-1" = {
      private_ip = google_compute_instance.cpu_worker[0].network_interface[0].network_ip
      public_ip  = google_compute_instance.cpu_worker[0].network_interface[0].access_config[0].nat_ip
    }
    "k8s-cpu-worker-2" = {
      private_ip = google_compute_instance.cpu_worker[1].network_interface[0].network_ip
      public_ip  = google_compute_instance.cpu_worker[1].network_interface[0].access_config[0].nat_ip
    }
    "k8s-gpu-worker-1" = {
      private_ip = google_compute_instance.gpu_worker.network_interface[0].network_ip
      public_ip  = google_compute_instance.gpu_worker.network_interface[0].access_config[0].nat_ip
    }
  }
}
