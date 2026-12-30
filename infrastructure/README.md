# NextOps Azure infrastructure adoption

The Terraform roots in this directory adopt the existing NextOps Azure resources in `rg-nextops-gitflow` (East US 2). The shared, DEV, and QA roots use separate Azure Blob state keys and should be planned in that order.

| Root | Existing resources |
| --- | --- |
| `environment/shared` | Resource group, Standard ACR, `vnet-nextops` (`10.10.0.0/16`), `snet-dev` (`10.10.1.0/24`), `snet-qa` (`10.10.2.0/24`) |
| `environment/dev` | DEV subnet-to-NSG association, NSG, static public IPv4, NIC `vm-nextops-dev2`, and Linux VM with its OS disk and system-assigned identity |
| `environment/qa` | QA subnet-to-NSG association, NSG, static public IPv4, NIC `vm-nextops-qa611`, and Linux VM with its OS disk and system-assigned identity |

Azure showed both VMs deallocated at discovery. Each NSG is attached to its workload subnet. Both VMs use Ubuntu 24.04 and size `Standard_D2alds_v6`. The OS disks are configured within their respective VM resources.

| VM settings | DEV | QA |
| --- | --- | --- |
| OS disk name | `vm-nextops-dev_OsDisk_1_5885a19026a848b7bda2bbe9f9f1d665` | `vm-nextops-qa_OsDisk_1_f11bcf7acf81466287cec28209fbca44` |
| OS disk type and size | `StandardSSD_LRS`, 30 GiB | `StandardSSD_LRS`, 30 GiB |
| VM availability zone | None | None |
| Secure Boot | Enabled | Enabled |
| vTPM | Disabled | Enabled |

## State and first plan

Provide an approved Azure Storage account and existing blob container before initializing the backend. Use Microsoft Entra authentication with blob data access scoped to the state container. The repo's existing image publish and deployment identities have workload permissions. Configure a Terraform identity with access to the state container and Azure resources before enabling an authenticated workflow.

Set the subscription ID for every root. For DEV and QA, provide an untracked `terraform.tfvars` with the existing SSH source restriction, VM admin username and SSH public key, OS disk name/type/size, VM zone and security settings, and public IP zones if configured. Use the values from the live Azure resources. Keep private SSH keys out of Terraform inputs.

```sh
terraform -chdir=infrastructure/environment/shared init \
  -backend-config="resource_group_name=<approved-state-resource-group>" \
  -backend-config="storage_account_name=<approved-state-storage-account>" \
  -backend-config="container_name=<approved-state-container>"
terraform -chdir=infrastructure/environment/shared plan -out=adoption.tfplan
```

Repeat initialization and planning with each workload root after importing shared. For the initial adoption, expect five imports per root, with zero adds, changes, or destroys. Reconcile any drift before applying the saved plan. Run a second plan after each import to verify that Terraform reports no changes. Store plan files and state in access-controlled locations.

## Existing access and CI

Azure showed VM managed identities with ACR pull access, a GitHub publishing principal with ACR push access, and two deployment principals with the custom `NextOps VM Run Command Operator` role at their respective VM scopes. The current roots adopt the VM identities with the VMs. The existing role assignments, custom role definition, and Entra app registrations and federated credentials require their own verified import IDs before adoption.

GitHub Actions checks formatting and validates all three roots without an Azure connection. Live planning, import, and apply require the approved backend and authenticated access described above.
