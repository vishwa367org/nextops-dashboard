terraform {
  required_version = ">= 1.11.0, < 2.0.0"

  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = "2.14.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "5.16.0"
    }
  }

  backend "azurerm" {
    key              = "nextops/dev.tfstate"
    use_azuread_auth = true
  }
}

provider "azurerm" {
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"

  features {}
}

provider "azapi" {
  subscription_id = var.subscription_id
}

variable "subscription_id" {
  type = string
}

variable "ssh_source_prefix" {
  type        = string
  description = "Source address or CIDR already configured on Allow-SSH-MyIP."
}

variable "public_ip_zones" {
  type        = list(string)
  default     = null
  description = "Availability zones from the existing public IP."
}

variable "recovery_mode" {
  type    = bool
  default = false
}

variable "vm_admin_password" {
  type      = string
  default   = null
  sensitive = true
  ephemeral = true
}

variable "vm" {
  type = object({
    admin_username                   = string
    password_authentication_disabled = bool
    os_disk_name                     = string
    os_disk_type                     = string
    os_disk_size_gb                  = number
    os_disk_type                     = optional(string, "StandardSSD_LRS")
    admin_ssh_public_key             = optional(string)
    secure_boot_enabled              = bool
    vtpm_enabled                     = bool
    tags                             = optional(map(string), {})
  })
  description = "Existing VM settings to preserve during import."
}

locals {
  group_name = "rg-nextops-gitflow"
  group_id   = "/subscriptions/${var.subscription_id}/resourceGroups/${local.group_name}"
  subnet_id  = "${local.group_id}/providers/Microsoft.Network/virtualNetworks/vnet-nextops/subnets/snet-dev"
  nic_name   = "vm-nextops-dev2"
}

module "workload" {
  source              = "../../modules/workload"
  environment         = "dev"
  resource_group_name = local.group_name
  resource_group_id   = local.group_id
  location            = "eastus2"
  subnet_id           = local.subnet_id
  nic_name            = local.nic_name
  ssh_source_prefix   = var.ssh_source_prefix
  vm                  = var.vm
  public_ip_zones     = var.public_ip_zones
  recovery_mode      = var.recovery_mode
  vm_admin_password  = var.vm_admin_password
}

import {
  for_each = var.recovery_mode ? {} : { existing = "${local.group_id}/providers/Microsoft.Network/networkSecurityGroups/nsg-nextops-dev" }
  to       = module.workload.azurerm_network_security_group.this
  id       = each.value
}

import {
  for_each = var.recovery_mode ? {} : { existing = local.subnet_id }
  to       = module.workload.azurerm_subnet_network_security_group_association.this
  id       = each.value
}

import {
  for_each = var.recovery_mode ? {} : { existing = "${local.group_id}/providers/Microsoft.Network/publicIPAddresses/pip-nextops-dev" }
  to       = module.workload.azurerm_public_ip.this
  id       = each.value
}

import {
  for_each = var.recovery_mode ? {} : { existing = "${local.group_id}/providers/Microsoft.Network/networkInterfaces/${local.nic_name}" }
  to       = module.workload.azurerm_network_interface.this
  id       = each.value
}

import {
  for_each = var.recovery_mode ? {} : { existing = "${local.group_id}/providers/Microsoft.Compute/virtualMachines/vm-nextops-dev?api-version=2024-11-01" }
  to       = module.workload.azapi_resource.vm
  id       = each.value
}
