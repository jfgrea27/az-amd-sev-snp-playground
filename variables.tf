variable "resource_group_name" {
  type        = string
  description = "Name of the resource group"
  default     = "rg-enclave-playground"
}


variable "location" {
  type        = string
  description = "Azure region to deploy resources"
  default     = "West Europe"
}


variable "admin_username" {
  type        = string
  description = "Admin username for the VM"
  default     = "adminuser"
}

variable "subscription_id" {
  type        = string
  description = "Azure subscription ID"
}

variable "enclave_type" {
  type        = string
  description = "Whether to deploy the CPU or GPU encrypted VM"
  default     = "cpu"
  validation {
    condition     = contains(["cpu", "gpu"], var.enclave_type)
    error_message = "enclave_type must be either cpu or gpu"
  }
}
