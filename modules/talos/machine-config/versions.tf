terraform {
  required_providers {
    talos = {
      source = "siderolabs/talos"
      version = ">= 0.7.1"
    }
    local = {
      source = "hashicorp/local"
    }
    external = {
      source = "hashicorp/external"
    }
    helm = {
      source = "hashicorp/helm"
      version = ">= 3.0.0"
    }
  }
}
