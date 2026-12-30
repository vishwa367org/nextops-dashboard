mock_provider "azurerm" {}
mock_provider "azapi" {}

run "plan_recreation_without_a_live_vm" {
  command = plan

  variables {
    subscription_id   = "00000000-0000-4000-8000-000000000001"
    recovery_mode     = true
    vm_admin_password = "TestOnly-Password-Not-Deployed"
    ssh_source_prefix = "192.0.2.10/32"
    vm = {
      admin_username                   = "azureuser"
      password_authentication_disabled = false
      os_disk_name                     = "vm-nextops-dev-os"
      os_disk_type                     = "StandardSSD_LRS"
      os_disk_size_gb                  = 30
      secure_boot_enabled              = true
      vtpm_enabled                     = false
    }
  }
}
