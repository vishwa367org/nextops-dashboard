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
    os_disk_type                     = string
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

# Adopt the VM through ARM without supplying its write-only administrator password.
resource "azapi_resource" "vm" {
  type      = "Microsoft.Compute/virtualMachines@2024-11-01"
  name      = "vm-nextops-${var.environment}"
  parent_id = var.resource_group_id
  location  = var.location
  tags      = var.vm.tags

  identity {
    type = "SystemAssigned"
  }

  body = {
    properties = {
      hardwareProfile = {
        vmSize = "Standard_D2alds_v6"
      }
      networkProfile = {
        networkInterfaces = [{
          id = azurerm_network_interface.this.id
        }]
      }
      osProfile = {
        adminUsername = var.vm.admin_username
        linuxConfiguration = {
          disablePasswordAuthentication = var.vm.password_authentication_disabled
        }
      }
      storageProfile = {
        imageReference = {
          publisher = "canonical"
          offer     = "ubuntu-24_04-lts"
          sku       = "server"
          version   = "latest"
        }
        osDisk = {
          name         = var.vm.os_disk_name
          osType       = "Linux"
          caching      = "ReadWrite"
          createOption = "FromImage"
          diskSizeGB   = var.vm.os_disk_size_gb
          managedDisk = {
            storageAccountType = var.vm.os_disk_type
          }
        }
      }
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
  }
}
