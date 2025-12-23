terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~>4.47.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~>4.0.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~>3.7.2"
    }
  }

  backend "azurerm" {
    resource_group_name  = "tfstate-rg"
    storage_account_name = "tfstateaccountname"
    container_name       = "tfstate"
    key                  = "confidential-vm.tfstate"
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

data "azurerm_client_config" "current" {}

# resource "azurerm_resource_provider_registration" "attestation" {
#   name = "Microsoft.Attestation"
# }

resource "azurerm_resource_group" "rg" {
  name     = var.resource_group_name
  location = var.location
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.0.0.0/16"]
}

resource "azurerm_subnet" "subnet" {
  name                 = "subnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.0.1.0/24"]
}

resource "azurerm_public_ip" "vm_public_ip" {
  name                = "vm-public-ip"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_interface" "nic" {
  name                = "nic"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.vm_public_ip.id
  }
}

resource "azurerm_network_security_group" "nsg" {
  name                = "vm-nsg"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "SSH"
    priority                   = 1001
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "AllowAzureWireServer"
    priority                   = 100
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "168.63.129.16"
  }
}

resource "azurerm_network_interface_security_group_association" "nic_nsg" {
  network_interface_id      = azurerm_network_interface.nic.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

resource "tls_private_key" "ssh_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "random_integer" "suffix" {
  min = 10000
  max = 99999
}

resource "azurerm_storage_account" "diag" {
  name                     = "diagstorage${random_integer.suffix.result}"
  resource_group_name      = azurerm_resource_group.rg.name
  location                 = azurerm_resource_group.rg.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
}

# Azure Attestation Provider for remote attestation
resource "azurerm_attestation_provider" "attestation" {
  name                = "attest${random_integer.suffix.result}"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location

  lifecycle {
    ignore_changes = [
      open_enclave_policy_base64,
      sgx_enclave_policy_base64,
      tpm_policy_base64,
      sev_snp_policy_base64
    ]
  }

  #  depends_on = [azurerm_resource_provider_registration.attestation]
}

# User-assigned managed identity for VM to access attestation service
resource "azurerm_user_assigned_identity" "vm_identity" {
  name                = "vm-attestation-identity"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
}

# Role assignment to allow VM identity to use attestation service
resource "azurerm_role_assignment" "attestation_reader" {
  scope                = azurerm_attestation_provider.attestation.id
  role_definition_name = "Attestation Reader"
  principal_id         = azurerm_user_assigned_identity.vm_identity.principal_id
}

# Confidential Linux VM with Platform-Managed Encryption
resource "azurerm_linux_virtual_machine" "vm-gpu" {
  count = var.enclave_type == "gpu" ? 1 : 0

  name                            = "vm"
  resource_group_name             = azurerm_resource_group.rg.name
  location                        = azurerm_resource_group.rg.location
  size                            = "Standard_NCC40ads_H100_v5"
  network_interface_ids           = [azurerm_network_interface.nic.id]
  admin_username                  = var.admin_username
  disable_password_authentication = true
  secure_boot_enabled             = true
  vtpm_enabled                    = true

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.vm_identity.id]
  }

  boot_diagnostics {
    storage_account_uri = azurerm_storage_account.diag.primary_blob_endpoint
  }

  os_disk {
    name                     = "osdisk"
    caching                  = "ReadWrite"
    storage_account_type     = "Premium_LRS"
    security_encryption_type = "DiskWithVMGuestState"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "ubuntu-pro-cvm"
    version   = "latest"
  }

  admin_ssh_key {
    username   = var.admin_username
    public_key = tls_private_key.ssh_key.public_key_openssh
  }
}


# Confidential Linux VM with AMD SEV-SNP
resource "azurerm_linux_virtual_machine" "vm-cpu" {
  count = var.enclave_type == "cpu" ? 1 : 0

  name                            = "vm"
  resource_group_name             = azurerm_resource_group.rg.name
  location                        = azurerm_resource_group.rg.location
  size                            = "Standard_DC4ads_v5"
  network_interface_ids           = [azurerm_network_interface.nic.id]
  admin_username                  = var.admin_username
  disable_password_authentication = true
  secure_boot_enabled             = true
  vtpm_enabled                    = true

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.vm_identity.id]
  }

  boot_diagnostics {
    storage_account_uri = azurerm_storage_account.diag.primary_blob_endpoint
  }

  os_disk {
    name                     = "osdisk"
    caching                  = "ReadWrite"
    storage_account_type     = "Standard_LRS"
    security_encryption_type = "DiskWithVMGuestState"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "ubuntu-pro-cvm"
    version   = "latest"
  }

  admin_ssh_key {
    username   = var.admin_username
    public_key = tls_private_key.ssh_key.public_key_openssh
  }

  custom_data = base64encode(<<-EOF
    #!/bin/bash
    set -e
    apt-get update -qq
    apt-get install -y -qq jq curl xxd mokutil tpm2-tools
    systemctl enable tpm2-abrmd 2>/dev/null || true
    systemctl start tpm2-abrmd 2>/dev/null || true
    EOF
  )
}

# Guest Attestation extension for CPU VM
resource "azurerm_virtual_machine_extension" "guest_attestation_cpu" {
  count = var.enclave_type == "cpu" ? 1 : 0

  name                       = "GuestAttestation"
  virtual_machine_id         = azurerm_linux_virtual_machine.vm-cpu[0].id
  publisher                  = "Microsoft.Azure.Security.LinuxAttestation"
  type                       = "GuestAttestation"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true

  settings = jsonencode({
    AttestationConfig = {
      MaaSettings = {
        maaEndpoint          = azurerm_attestation_provider.attestation.attestation_uri
        maaTenantName        = azurerm_attestation_provider.attestation.name
        ascReportingEndpoint = ""
        useAlternateToken    = false
        disableAlerts        = false
      }
      AscSettings = {
        ascReportingEndpoint  = ""
        ascReportingFrequency = ""
      }
    }
  })
}

# Guest Attestation extension for GPU VM
resource "azurerm_virtual_machine_extension" "guest_attestation_gpu" {
  count = var.enclave_type == "gpu" ? 1 : 0

  name                       = "GuestAttestation"
  virtual_machine_id         = azurerm_linux_virtual_machine.vm-gpu[0].id
  publisher                  = "Microsoft.Azure.Security.LinuxAttestation"
  type                       = "GuestAttestation"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true

  settings = jsonencode({
    AttestationConfig = {
      MaaSettings = {
        maaEndpoint          = azurerm_attestation_provider.attestation.attestation_uri
        maaTenantName        = azurerm_attestation_provider.attestation.name
        ascReportingEndpoint = ""
        useAlternateToken    = false
        disableAlerts        = false
      }
      AscSettings = {
        ascReportingEndpoint  = ""
        ascReportingFrequency = ""
      }
    }
  })
}


# Outputs
output "ssh_private_key" {
  description = "Private SSH key to connect to the VM"
  value       = tls_private_key.ssh_key.private_key_pem
  sensitive   = true
}

output "public_ip" {
  description = "Public IP address of the VM"
  value       = azurerm_public_ip.vm_public_ip.ip_address
}

output "admin_username" {
  description = "Admin username for SSH"
  value       = var.admin_username
}

output "attestation_uri" {
  description = "Azure Attestation Provider URI for remote attestation"
  value       = azurerm_attestation_provider.attestation.attestation_uri
}

output "attestation_provider_name" {
  description = "Name of the Azure Attestation Provider"
  value       = azurerm_attestation_provider.attestation.name
}

output "vm_identity_client_id" {
  description = "Client ID of the VM's managed identity for attestation"
  value       = azurerm_user_assigned_identity.vm_identity.client_id
}
