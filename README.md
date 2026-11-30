# azure-soc2-terraform

A small Azure environment defined entirely in Terraform, deployed for real, and assessed with
open-source [Prowler](https://github.com/prowler-cloud/prowler) against its Azure SOC 2 framework.
The first scan found gaps; I fixed the low-cost ones in Terraform and scanned again.

**Result:** 46 automated checks. Before remediation **15 pass / 31 fail**; after remediation **26 pass / 20 fail**.
Every remaining failure is either a paid Azure feature (Defender plans, customer-managed keys,
private endpoints, Traffic Analytics) or a subscription-wide setting, and each one is explained below.

- [`soc2-report.html`](soc2-report.html): Prowler's HTML report from the final scan (redacted)
- [`reports/soc2-report-before-remediation.html`](reports/soc2-report-before-remediation.html): the first scan (redacted)
- [`reports/soc2-findings-after.csv`](reports/soc2-findings-after.csv): every finding with its SOC 2 criteria mapping (redacted)

> These are automated configuration checks that support SOC 2 readiness. They are not a SOC 2
> audit or attestation: SOC 2 also covers policies, processes and evidence over time that no
> scanner can check.

## What it builds

```
Subscription
└── rg-soc2lab-<suffix>                 (North Central US)
    ├── vnet-…  10.20.0.0/16
    │   └── snet-private 10.20.1.0/24   no default outbound internet, Storage service endpoint
    │       └── nsg-…-private           SSH only from inside the VNet; explicit deny from Internet
    ├── vm-…  Ubuntu 24.04, Standard_B2ats_v2
    │       no public IP · SSH key only · Secure Boot + vTPM · platform patching
    ├── id-…-vm  user-assigned managed identity
    │       └── Storage Blob Data Contributor on the log account only
    ├── <prefix><suffix>logs  storage account for logs
    │       HTTPS + TLS 1.2 only · no public blobs · no shared keys (Entra ID auth only)
    │       firewall default-deny (lab subnet + trusted Azure services) · infrastructure encryption
    │       versioning + 7-day soft delete · lifecycle expiry of old logs
    ├── 10 activity-log alerts           security-relevant changes anywhere in the subscription
    └── VNet flow log (90-day retention) via the regional Network Watcher
Subscription Activity Log → exported to the log storage account
```

| Module     | File                 | Resources                                                                 |
| ---------- | -------------------- | ------------------------------------------------------------------------- |
| network    | `modules/network`    | VNet, private subnet, NSG + association                                   |
| compute    | `modules/compute`    | NIC (no public IP), Linux VM                                              |
| storage    | `modules/storage`    | log storage account, private container, lifecycle policy, role assignment |
| identity   | `modules/identity`   | user-assigned managed identity for the VM                                 |
| monitoring | `modules/monitoring` | 10 activity-log alerts, optional e-mail action group, VNet flow log       |
| root       | `main.tf`            | resource group, module wiring, subscription Activity Log export           |

The SSH private key never enters Terraform state: the VM gets only the public key from a file.

## Reproduce it

Requirements: an Azure subscription (I used Azure for Students), [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.6,
[Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), Python 3.10–3.12 for Prowler.

```bash
az login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)

# SSH key used only for this lab
ssh-keygen -t ed25519 -N "" -f ~/.ssh/soc2lab_ed25519

terraform init
terraform plan -out lab.tfplan # 25 resources
terraform apply lab.tfplan

# optional: e-mail alerts
terraform apply -var alert_email=you@example.com
```

Notes from my deployment:

- **Region:** my subscription had an Azure Policy allowing only five regions, so the default is `northcentralus`. Check yours with `az policy assignment list`.
- **VM size:** `Standard_B1s` had no capacity in that region (`SkuNotAvailable`). `Standard_B2ats_v2` did and costs slightly less ($0.0094/h). Check with `az vm list-skus --location <region> --size Standard_B`.
- **Drift:** after apply, `terraform plan -detailed-exitcode` returns 0. The code matches what is running.
- **Cost:** about $7/month if left running (VM + 30 GB HDD); a build–scan–destroy cycle costs well under $1.

## How I ran the scan

```bash
uv tool install --python 3.12 prowler # Prowler 5.53.0
prowler azure --az-cli-auth \
  --compliance soc2_azure \
  --excluded-service entra \
  --output-formats csv json-ocsf html \
  --output-directory reports/scan
python3 scripts/redact_report.py reports/scan/prowler-soc2.html soc2-report.html
```

**Scope.** Prowler assesses the whole subscription, not just the resource group. The subscription contained
only this lab plus `NetworkWatcherRG`, which Azure creates automatically. I excluded the `entra` (Entra ID)
checks: my subscription lives in my university's directory, which I don't administer, so those checks would
assess the university's users and settings, not my environment.

**Redaction.** `scripts/redact_report.py` replaces every GUID (subscription, tenant, object and role-assignment IDs),
e-mail address and `*.onmicrosoft.com` domain, and fails if anything identifying survives. Check IDs, statuses,
severities, resource types and resource names are untouched.

## Results

### What the scan assessed

| Scope                                      | Resources / settings                                      | Pass   | Fail   |
| ------------------------------------------ | --------------------------------------------------------- | ------ | ------ |
| Lab resources                              | storage account, NSG, subnet, OS disk                     | 10     | 3      |
| Subscription: activity-log alerts          | 10 alert rules                                            | 10     | 0      |
| Region: Network Watcher flow logs          | `NetworkWatcher_northcentralus`                           | 1      | 1      |
| Subscription: Microsoft Defender for Cloud | 17 plan / integration settings                            | 2      | 15     |
| Subscription: Activity Log export          | diagnostic setting, categories, storage privacy + CMK     | 3      | 1      |
| **Total (final scan)**                     |                                                           | **26** | **20** |

### What passed (examples)

- SSH, RDP, UDP and HTTP are not open to the internet (`network_*_internet_access_restricted`), and the subnet has an NSG.
- Log storage: secure transfer required, TLS 1.2 minimum, public blob access disabled, soft delete on, infrastructure encryption on.
- Activity Log is exported with the Administrative, Security, Policy and Alert categories, and the storage holding it isn't public.

### Remediation between the two scans

The first scan failed all **10 activity-log alert** checks and the **flow-log retention** check. I added
`modules/monitoring` (10 `azurerm_monitor_activity_log_alert` rules plus a VNet flow log with 90-day retention),
re-applied and re-scanned. **11 checks moved from FAIL to PASS** and nothing regressed.

One thing I learned here: enabling flow-log retention makes Azure add its own rule to the storage account's
lifecycle policy, which Terraform then wanted to delete on the next apply. The storage module now ignores
lifecycle-rule changes after creation, with a comment explaining why.

### What still fails, and why

| Finding                                                                                                                                                                                | Severity | Scope        | Risk                                                                                                          | Fix / why not applied here                                                                                                                                                                      |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------- | ------------ | ------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 12 Defender for Cloud plans off (Servers, Storage, ARM, Key Vault, DNS, SQL, Cosmos DB, Containers, App Service, …) + container image scanning + Log Analytics agent auto-provisioning | high     | subscription | No threat detection or vulnerability assessment on workloads; attacks on the VM or storage would go unnoticed | Enable the plans you actually use (`azurerm_security_center_subscription_pricing`). Defender for Servers P1 is ~$5/server/month and Storage ~$10/account/month, so not enabled on a student lab |
| IoT Hub Defender                                                                                                                                                                       | high     | subscription | Not applicable: there is no IoT Hub                                                                           | Expected fail; no IoT resources                                                                                                                                                                 |
| Storage not encrypted with a customer-managed key                                                                                                                                      | high     | lab          | Microsoft-managed keys can't be rotated or revoked by you, so there's no crypto-shredding                     | Key Vault + key + `customer_managed_key` block (Key Vault ~$0.03/10k ops; needs a purge-protected vault)                                                                                        |
| Activity-log storage not CMK-encrypted                                                                                                                                                 | medium   | lab          | Same as above, for the audit trail                                                                            | Same fix                                                                                                                                                                                        |
| OS disk not encrypted with CMK                                                                                                                                                         | medium   | lab          | Same as above, for VM data                                                                                    | Disk Encryption Set backed by Key Vault                                                                                                                                                         |
| No private endpoint on storage                                                                                                                                                         | medium   | lab          | Storage still has a public endpoint (locked to the subnet by firewall)                                        | `azurerm_private_endpoint` + private DNS zone (~$7.30/month)                                                                                                                                    |
| Flow logs not sent to Traffic Analytics                                                                                                                                                | high     | region       | Flow logs sit in storage and aren't centrally analyzed                                                        | Log Analytics workspace + Traffic Analytics (~$2.30/GB processed)                                                                                                                               |

What I took from this: the network and storage hardening in the code passed every check it touches. The
remaining gaps are mostly **detection and key management**, which cost money, and a real environment
would close them in that order: Defender for Servers and Storage, then CMK, then private endpoints.

## Tear down

```bash
terraform destroy
```

This removes every resource above, including the subscription Activity Log export and the flow log.
`NetworkWatcherRG` was created by Azure, not Terraform, so it stays. It's free, and you can delete it with
`az group delete -n NetworkWatcherRG` if nothing else uses it.

## Files

```
main.tf  variables.tf  outputs.tf  versions.tf
modules/{network,compute,storage,identity,monitoring}/
scripts/redact_report.py
soc2-report.html                              final scan (redacted)
reports/soc2-report-before-remediation.html   first scan (redacted)
reports/soc2-findings-after.csv               final findings, SOC 2 criteria mapping (redacted)
```

Raw, unredacted scan output stays in `reports/raw`, `reports/scan` and `reports/scan-after`, which are git-ignored.
