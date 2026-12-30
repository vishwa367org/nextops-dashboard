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
    admin_username       = string
    admin_ssh_public_key = string
    os_disk_name         = string
    os_disk_type         = string
    os_disk_size_gb      = number
    zone                 = optional(string)
    secure_boot_enabled  = bool
    vtpm_enabled         = bool
    tags                 = optional(map(string), {})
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

resource "azurerm_linux_virtual_machine" "this" {
  name                            = "vm-nextops-${var.environment}"
  resource_group_name             = var.resource_group_name
  location                        = var.location
  size                            = "Standard_D2alds_v6"
  network_interface_ids           = [azurerm_network_interface.this.id]
  admin_username                  = var.vm.admin_username
  disable_password_authentication = true
  zone                            = var.vm.zone
  secure_boot_enabled             = var.vm.secure_boot_enabled
  vtpm_enabled                    = var.vm.vtpm_enabled
  tags                            = var.vm.tags

  admin_ssh_key {
    username   = var.vm.admin_username
    public_key = var.vm.admin_ssh_public_key
  }

  os_disk {
    name                 = var.vm.os_disk_name
    caching              = "ReadWrite"
    storage_account_type = var.vm.os_disk_type
    disk_size_gb         = var.vm.os_disk_size_gb
  }

  source_image_reference {
    publisher = "canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  identity {
    type = "SystemAssigned"
  }

  boot_diagnostics {}

  lifecycle {
    prevent_destroy = true
  }
}
