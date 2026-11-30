# azure-soc2-terraform

![terraform-ci](https://github.com/Seif-Abdelhamid/azure-soc2-terraform/actions/workflows/terraform-ci.yml/badge.svg)

A small Azure environment defined entirely in Terraform, deployed for real, and assessed with
open-source [Prowler](https://github.com/prowler-cloud/prowler) against its Azure SOC 2 framework.
I scanned it, fixed what the scan found in Terraform, and scanned again, three times.

| Scan | What changed before it                                                                       | Checks | Pass   | Fail   |
| ---- | -------------------------------------------------------------------------------------------- | ------ | ------ | ------ |
| 1    | Baseline: network, VM, storage, identity, activity-log export                                | 46     | 15     | 31     |
| 2    | + 10 activity-log alerts, VNet flow logs with 90-day retention                               | 46     | 26     | 20     |
| 3    | + Key Vault customer-managed keys (storage + disk), blob private endpoint, Traffic Analytics | 51     | **35** | **16** |

**Every lab resource now passes every check that applies to it**, except one: the Key Vault has no private endpoint.
The other 15 failures are subscription-wide Microsoft Defender for Cloud plans, which are paid and explained below.

- [`soc2-report.html`](soc2-report.html): Prowler's HTML report from the final scan (redacted)
- [`reports/soc2-report-before-remediation.html`](reports/soc2-report-before-remediation.html) and [`reports/soc2-report-scan2.html`](reports/soc2-report-scan2.html): the earlier scans
- [`reports/soc2-findings.csv`](reports/soc2-findings.csv): every final finding with its SOC 2 criteria mapping (e.g. CC6.1, CC7.2)

> These are automated configuration checks that support SOC 2 readiness. They are not a SOC 2
> audit or attestation: SOC 2 also covers policies, processes and evidence over time that no
> scanner can check.

## What it builds

```
Subscription
├── Activity Log ──────────────────────────────► exported to the log storage account
└── rg-soc2lab-<suffix>   (North Central US)
    ├── vnet  10.20.0.0/16
    │   └── snet-private 10.20.1.0/24   no default outbound internet · NSG · Storage service endpoint
    │       ├── vm  Ubuntu 24.04         no public IP · SSH key only · Secure Boot + vTPM · auto-patching
    │       │                            OS disk encrypted with a customer-managed key (Disk Encryption Set)
    │       └── private endpoint ──────► log storage (blob), resolved via privatelink.blob.core.windows.net
    ├── log storage account              CMK-encrypted · TLS 1.2 · HTTPS only · no public blobs · no shared keys
    │                                    firewall default-deny · versioning + soft delete · lifecycle expiry
    ├── key vault                        RBAC only · purge protection · firewall default-deny
    │   ├── cmk-storage, cmk-disk        RSA 3072 · 1-year expiry · automatic rotation
    │   └── AuditEvent logs ───────────► log storage
    ├── managed identities               VM → blob writer on the log account only; storage → key unwrap only
    ├── 10 activity-log alerts           NSG / public IP / policy / security solution / SQL firewall changes
    ├── Log Analytics workspace          Traffic Analytics, 1 GB/day cap
    └── VNet flow log ─────────────────► log storage (90 days) + Traffic Analytics
```

| Module     | Path                 | What it creates                                                                                        |
| ---------- | -------------------- | ------------------------------------------------------------------------------------------------------ |
| network    | `modules/network`    | VNet, private subnet, NSG + association                                                                |
| compute    | `modules/compute`    | NIC (no public IP), Linux VM with CMK disk                                                             |
| storage    | `modules/storage`    | log storage account (CMK), container, lifecycle policy, role assignment, blob private endpoint + DNS   |
| identity   | `modules/identity`   | user-assigned managed identity for the VM                                                              |
| security   | `modules/security`   | Key Vault, two CMKs with rotation, Disk Encryption Set, storage-CMK identity, RBAC                     |
| monitoring | `modules/monitoring` | 10 activity-log alerts, optional e-mail action group, VNet flow log, Log Analytics + Traffic Analytics |
| root       | `main.tf`            | resource group, module wiring, Activity Log export, Key Vault audit logging                            |

Design notes:

- **No secrets in state or code.** The VM gets only an SSH public key from a file, and storage uses Entra ID auth (shared keys disabled).
- **Least privilege.** Each identity gets one role on one resource.
- **No drift.** After every apply, `terraform plan -detailed-exitcode` returns 0, so the code matches what's running.
- **CI.** The GitHub Actions workflow checks `terraform fmt` and `terraform validate`, and re-runs the redaction check on every published report.

## Reproduce it

Requirements: an Azure subscription (I used Azure for Students), Terraform ≥ 1.6, Azure CLI, Python 3.10–3.12 for Prowler.

```bash
az login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
export TF_VAR_operator_ip=$(curl -s https://api.ipify.org) # lets Terraform create keys through the vault firewall

ssh-keygen -t ed25519 -N "" -f ~/.ssh/soc2lab_ed25519 # lab-only SSH key

terraform init
terraform plan -out lab.tfplan # 41 resources
terraform apply lab.tfplan
terraform plan -detailed-exitcode # 0 = no drift
```

Things I hit while deploying:

- **Region policy.** My subscription only allowed five regions, so the default is `northcentralus` (`az policy assignment list` shows yours).
- **Capacity.** `Standard_B1s` returned `SkuNotAvailable` there. `Standard_B2ats_v2` was available and cheaper ($0.0094/h).
- **Azure edits the lifecycle policy.** Enabling flow-log retention makes Azure add its own rule to the storage lifecycle policy, which Terraform then tried to delete. The storage module ignores rule changes after creation, with a comment explaining why.
- **RBAC propagation.** Key Vault data-plane calls fail for about a minute after a role assignment, so the security module waits with `time_sleep` before creating keys and before storage and disk use them.

**Cost** (list prices, North Central US): about $0.50/day while running. That's the VM at $0.0094/h, the private endpoint at $0.01/h, the HDD disk, and pennies for Key Vault, storage and Log Analytics. A build–scan–destroy cycle costs under $1.

## How I ran the scan

```bash
uv tool install --python 3.12 prowler # Prowler 5.53.0
prowler azure --az-cli-auth \
  --compliance soc2_azure \
  --excluded-service entra \
  --output-formats csv json-ocsf html \
  --output-directory reports/scan-final
python3 scripts/redact_report.py reports/scan-final/prowler-soc2.html soc2-report.html
```

**Scope.** Prowler assesses the whole subscription, not just the resource group. Besides this lab, the subscription held
only `NetworkWatcherRG`, which Azure creates automatically. I excluded the `entra` (Entra ID) checks: the subscription
lives in my university's directory, which I don't administer, so those checks would assess the university's users,
not my environment.

**Redaction.** `scripts/redact_report.py` replaces every GUID (subscription, tenant, object and role-assignment IDs),
e-mail address and `*.onmicrosoft.com` domain with visible `[REDACTED-…]` markers, then fails if anything identifying
survives. Check IDs, statuses, severities, resource types and resource names are untouched.

## Results (final scan)

| Scope                                      | What was assessed                                     | Pass   | Fail   |
| ------------------------------------------ | ----------------------------------------------------- | ------ | ------ |
| Lab resources                              | storage account, NSG, subnet, OS disk                 | 13     | 0      |
| Lab: Key Vault                             | vault + 2 keys                                        | 4      | 1      |
| Subscription: activity-log alerts          | 10 alert rules                                        | 10     | 0      |
| Subscription: Activity Log export          | diagnostic setting, categories, storage privacy + CMK | 4      | 0      |
| Region: Network Watcher flow logs          | `NetworkWatcher_northcentralus`                       | 2      | 0      |
| Subscription: Microsoft Defender for Cloud | 17 plan / integration settings                        | 2      | 15     |
| **Total**                                  |                                                       | **35** | **16** |

### What changed between scans

- **Scan 1 → 2 (11 fixes).** All 10 activity-log alert checks failed: nobody would be told if a firewall rule or policy changed.
  `modules/monitoring` added the 10 alerts and a VNet flow log kept for 90 days.
- **Scan 2 → 3 (5 fixes, 4 new passes).**
  - Storage, the activity-log storage and the VM disk were encrypted with Microsoft-managed keys. They now use my own
    Key Vault keys, which I can rotate or revoke, and rotation is automatic.
  - Storage had only a firewall-restricted public endpoint. It now also has a private endpoint.
  - Flow logs weren't analyzed centrally. They now feed Traffic Analytics.
  - The new Key Vault brought 5 checks of its own: rotation on both keys, audit logging and recoverability pass; the private endpoint fails.

### What still fails, and why

| Finding                                                                                                                                                                                | Severity | Scope        | Risk                                                                                                                     | Fix / why not applied here                                                                                                                                                                                                                                       |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------- | ------------ | ------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 12 Defender for Cloud plans off (Servers, Storage, ARM, Key Vault, DNS, App Service, SQL ×4, Cosmos DB, Containers) + container image scanning + Log Analytics agent auto-provisioning | high     | subscription | No threat detection or vulnerability assessment on workloads; an attack on the VM or storage would go unnoticed          | Enable the plans for services you run (`azurerm_security_center_subscription_pricing`). Servers P1 is ~$5/server/month and Storage ~$10/account/month. Enabling 12 paid plans for services this lab doesn't use would raise the score without improving security |
| IoT Hub Defender                                                                                                                                                                       | high     | subscription | Not applicable: there is no IoT Hub                                                                                      | Expected fail                                                                                                                                                                                                                                                    |
| Key Vault without a private endpoint                                                                                                                                                   | high     | lab          | The vault has a public endpoint, though its firewall denies everything except trusted Azure services and the operator IP | `azurerm_private_endpoint` for `vault` + `privatelink.vaultcore.azure.net` zone (~$7.30/month); Terraform would then need to run from inside the VNet                                                                                                            |

What I took from this: the first scan's failures were almost all **detection and key management**, not exposure.
The network and storage controls passed from the start. A real environment would close the gaps in that order:
alerting and flow logs (free), then customer-managed keys and private endpoints (cheap), then the Defender plans
that match its workloads.

## Tear down

```bash
terraform destroy
```

This removes every resource above, including the subscription Activity Log export, the alerts and the flow log.

- **Key Vault name:** because purge protection is on (required for customer-managed keys), the vault stays soft-deleted for 7 days. Its name can't be reused until then. It costs nothing.
- **NetworkWatcherRG:** created by Azure, not Terraform. It's free; delete it with `az group delete -n NetworkWatcherRG` if nothing else uses it.

## Files

```
main.tf  variables.tf  outputs.tf  versions.tf
modules/{network,compute,storage,identity,security,monitoring}/
scripts/redact_report.py
.github/workflows/terraform-ci.yml
soc2-report.html                               final scan (redacted)
reports/soc2-report-before-remediation.html    scan 1
reports/soc2-report-scan2.html                 scan 2
reports/soc2-findings.csv                      final findings + SOC 2 criteria mapping
```

Raw, unredacted scan output stays in the git-ignored `reports/raw`, `reports/scan*` directories.
