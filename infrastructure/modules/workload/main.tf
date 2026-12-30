terraform {
  required_providers {
    azapi = {
      source = "Azure/azapi"
    }
    azurerm = {
      source = "hashicorp/azurerm"
    }
  }
}

variable "resource_group_id" {
  type = string
}

variable "environment" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "nic_name" {
  type = string
}

variable "ssh_source_prefix" {
  type        = string
  description = "Source address or CIDR already configured on Allow-SSH-MyIP."
}

variable "vm" {
  type = object({
    admin_username                   = string
    password_authentication_disabled = bool
    os_disk_name                     = string
    os_disk_size_gb                  = number
    secure_boot_enabled              = bool
    vtpm_enabled                     = bool
    tags                             = optional(map(string), {})
  })
}

variable "public_ip_zones" {
  type     = list(string)
  default  = null
  nullable = true
}

resource "azurerm_network_security_group" "this" {
  name                = "nsg-nextops-${var.environment}"
  resource_group_name = var.resource_group_name
  location            = var.location

  security_rule {
    name                       = "Allow-SSH-MyIP"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.ssh_source_prefix
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "Allow-HTTP"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  subnet_id                 = var.subnet_id
  network_security_group_id = azurerm_network_security_group.this.id
}

resource "azurerm_public_ip" "this" {
  name                    = "pip-nextops-${var.environment}"
  resource_group_name     = var.resource_group_name
  location                = var.location
  sku                     = "Standard"
  sku_tier                = "Regional"
  allocation_method       = "Static"
  ip_version              = "IPv4"
  idle_timeout_in_minutes = 4
  zones                   = var.public_ip_zones

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_network_interface" "this" {
  name                           = var.nic_name
  resource_group_name            = var.resource_group_name
  location                       = var.location
  accelerated_networking_enabled = true

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.this.id
    primary                       = true
  }
}

locals {
  vm_type = "Microsoft.Compute/virtualMachines@2024-11-01"
  vm_name = "vm-nextops-${var.environment}"

  existing = data.azapi_resource.existing_vm.output.properties
  os_disk  = local.existing.storageProfile.osDisk
}

data "azapi_resource" "existing_vm" {
  type        = local.vm_type
  resource_id = "${var.resource_group_id}/providers/Microsoft.Compute/virtualMachines/${local.vm_name}"

  response_export_values = [
    "properties.additionalCapabilities",
    "properties.networkProfile",
    "properties.osProfile",
    "properties.storageProfile",
  ]
}

# Preserve the ARM defaults returned for the existing VM during adoption.
resource "azapi_resource" "vm" {
  type      = local.vm_type
  name      = local.vm_name
  parent_id = var.resource_group_id
  location  = var.location
  tags      = length(var.vm.tags) == 0 ? null : var.vm.tags

  identity {
    type         = "SystemAssigned"
    identity_ids = []
  }

  body = {
    properties = {
      additionalCapabilities = local.existing.additionalCapabilities
      hardwareProfile = {
        vmSize = "Standard_D2alds_v6"
      }
      networkProfile = merge(local.existing.networkProfile, {
        networkInterfaces = [merge(local.existing.networkProfile.networkInterfaces[0], {
          id = azurerm_network_interface.this.id
        })]
      })
      osProfile = merge(local.existing.osProfile, {
        adminUsername = var.vm.admin_username
        linuxConfiguration = merge(local.existing.osProfile.linuxConfiguration, {
          disablePasswordAuthentication = var.vm.password_authentication_disabled
        })
      })
      storageProfile = merge(local.existing.storageProfile, {
        imageReference = {
          publisher = "canonical"
          offer     = "ubuntu-24_04-lts"
          sku       = "server"
          version   = "latest"
        }
        osDisk = merge(local.os_disk, {
          name       = var.vm.os_disk_name
          caching    = "ReadWrite"
          diskSizeGB = var.vm.os_disk_size_gb
          # Manage the disk SKU on the disk itself, outside the VM body.
          managedDisk = {
            for key, value in local.os_disk.managedDisk : key => value
            if key != "storageAccountType"
          }
        })
      })
      securityProfile = {
        securityType = "TrustedLaunch"
        uefiSettings = {
          secureBootEnabled = var.vm.secure_boot_enabled
          vTpmEnabled       = var.vm.vtpm_enabled
        }
      }
      diagnosticsProfile = {
        bootDiagnostics = {
          enabled = true
        }
      }
    }
  }

  lifecycle {
    prevent_destroy = true

    # Azure owns the embedded managed-disk reference and its returned shape.
    ignore_changes = [body.properties.storageProfile.osDisk.managedDisk]
  }
}
