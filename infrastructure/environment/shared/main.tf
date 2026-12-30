terraform {
  required_version = ">= 1.7.0, < 2.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "5.16.0"
    }
  }

  backend "azurerm" {
    key              = "nextops/shared.tfstate"
    use_azuread_auth = true
  }
}

variable "subscription_id" {
  type        = string
  description = "Azure subscription containing rg-nextops-gitflow."
}

provider "azurerm" {
  features {}

  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

locals {
  group_id = "/subscriptions/${var.subscription_id}/resourceGroups/rg-nextops-gitflow"
  vnet_id  = "${local.group_id}/providers/Microsoft.Network/virtualNetworks/vnet-nextops"

  subnets = {
    snet-dev = "10.10.1.0/24"
    snet-qa  = "10.10.2.0/24"
  }
}

resource "azurerm_resource_group" "nextops" {
  name     = "rg-nextops-gitflow"
  location = "eastus2"

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_container_registry" "nextops" {
  name                = "acrnextopsgitflow"
  resource_group_name = azurerm_resource_group.nextops.name
  location            = azurerm_resource_group.nextops.location
  sku                 = "Standard"
  admin_enabled       = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_virtual_network" "nextops" {
  name                = "vnet-nextops"
  resource_group_name = azurerm_resource_group.nextops.name
  location            = azurerm_resource_group.nextops.location
  address_space       = ["10.10.0.0/16"]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_subnet" "nextops" {
  for_each                        = local.subnets
  name                            = each.key
  resource_group_name             = azurerm_resource_group.nextops.name
  virtual_network_name            = azurerm_virtual_network.nextops.name
  address_prefixes                = [each.value]
  default_outbound_access_enabled = false

  lifecycle {
    prevent_destroy = true
  }
}

import {
  to = azurerm_resource_group.nextops
  id = local.group_id
}

import {
  to = azurerm_container_registry.nextops
  id = "${local.group_id}/providers/Microsoft.ContainerRegistry/registries/acrnextopsgitflow"
}

import {
  to = azurerm_virtual_network.nextops
  id = local.vnet_id
}

import {
  for_each = local.subnets
  to       = azurerm_subnet.nextops[each.key]
  id       = "${local.vnet_id}/subnets/${each.key}"
}
