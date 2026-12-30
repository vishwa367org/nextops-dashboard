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

## State and ongoing plans

The dedicated state account is `stnextopstf1f40f95c` in `rg-nextops-gitflow`, with a private `tfstate` container. The account uses Microsoft Entra authorization, blob versioning, and soft delete. Initialize each Terraform root with [`backend.hcl`](backend.hcl) and grant its planning identity blob data access scoped to the state container. The repo's existing image publish and deployment identities have workload permissions. The dedicated planning identity (`mi-nextops-terraform-plan`) holds Reader on the workload resource group and Storage Blob Data Contributor on the private state container. Its GitHub OIDC trust is bound to the immutable repository IDs and adoption branch. The storage account, state container, and planning identity are in `rg-nextops-gitflow`.

Set the subscription ID for every root. For DEV and QA, provide an untracked `terraform.tfvars` with the existing SSH source restriction on the NSG, VM admin username, password-authentication setting, OS disk name/type/size, VM security settings, and public IP zones if configured. Both existing VMs use password authentication. The AzAPI VM resource imports the current Azure configuration without taking an administrator password as a Terraform input. GitHub Actions reads the required workload settings from Azure.

```sh
terraform -chdir=infrastructure/environment/shared init -backend-config=../../backend.hcl
terraform -chdir=infrastructure/environment/shared plan -out=adoption.tfplan
```

The [adoption run](https://github.com/vishwa367org/nextops-dashboard/actions/runs/52705815111) imported five Terraform objects into each state key (15 total). Every import completed with zero Azure resources added, changed, or destroyed, and the follow-up plans for shared, DEV, and QA reported no changes. The one-time import approval variable was removed after the run. Repeat initialization and planning for any root you are checking, and keep plan files and state in access-controlled locations.

## Existing access and CI

Azure showed VM managed identities with ACR pull access, a GitHub publishing principal with ACR push access, and two deployment principals with the custom `NextOps VM Run Command Operator` role at their respective VM scopes. The current roots adopt the VM identities with the VMs. The existing role assignments, custom role definition, and Entra app registrations and federated credentials require their own verified import IDs before adoption.

GitHub Actions checks formatting and validates all three roots without an Azure connection. The separate import-plan workflow uses the planning identity on the adoption branch and rejects plans that propose Azure resource changes.

## Recreate missing DEV or QA infrastructure

Open [Recreate NextOps DEV or QA](https://github.com/vishwa367org/nextops-dashboard/actions/workflows/terraform-recover.yml) in GitHub Actions. Select **Run workflow** from `main`. The default target is **both**. Choose **dev** or **qa** for a single environment. Leave **Verify the recovery plan without creating resources** unchecked for recovery.

Recovery uses the existing shared resource group, subnets, ACR, and Azure Blob state. It checks for the selected VM and applies only a saved plan that creates missing workload resources. The recovery workflow uses the existing DEV and QA state keys and checks out the separately validated Terraform source at commit `c226ba2b6851198bbf5388b7e33a32453f28eae1`. Run a fresh validation before updating that pin in the main-branch workflow.

The `terraform-recovery-dev` and `terraform-recovery-qa` GitHub environments restrict deployments to `main`. Each stores its recovery settings in `NEXTOPS_RECOVERY_CONFIG`, Azure OIDC identifiers in `NEXTOPS_RECOVERY_AZURE`, and its VM password in the encrypted `NEXTOPS_VM_ADMIN_PASSWORD` secret. Terraform passes the password to Azure as a write-only value. The recovery identity is separate from the read-only planning identity.

The workflow restores ACR pull for the new VM identity and the Run Command role for the existing environment deployment principal. It checks cloud-init, Docker and Azure CLI readiness. Use the frontend deployment workflow to deploy an application image. A rebuilt OS disk starts with the configured base image, and Azure can allocate a different public IP. Preserve or restore workload data separately when needed.
