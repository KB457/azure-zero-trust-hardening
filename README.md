# Azure Hardening with Terraform

A deliberately weak Azure setup (storage account, network security group, Key Vault) built with Terraform, then hardened and re-measured with Checkov and Microsoft Defender for Cloud (free tier). Every claim below links to a numbered screenshot in [`docs/screenshots`](docs/screenshots).

<p align="center">
  <img src="docs/architecture.png" alt="Architecture diagram" width="900">
</p>

## At a glance

| Measure | Before | After | Evidence |
|---|---|---|---|
| Defender for Cloud secure score | 41% | 69% | 10-04, 10-07 |
| Open Defender recommendations | 10 | 4 (explained [below](#recommendations-still-open)) | 10-05a, 10-05b, 10-08 |
| Checkov checks passed | 26 | 37 | 10-01, 10-06 |
| Checkov checks failed | 17 | 0 | 10-01, 10-02, 10-06 |
| Checkov checks skipped | 0 | 6, each with a written reason | [exceptions](#checkov-exceptions) |

Full Checkov output: [`checkov-before.txt`](checkov-before.txt) and [`checkov-after.txt`](checkov-after.txt).

## 1. Starting point

The baseline is weak on purpose. Hardening only means something if the starting point is measured, so the setup begins with common misconfigurations, and each fix is checked against the same two tools before and after. Each weak setting is marked in `main.tf` with a `WEAK` comment saying why it is weak and which control fixes it.

| Weak setting | Why it is a risk |
|---|---|
| Storage account allows public blob access | Anyone on the internet can read blobs if a container is made public. |
| Storage account allows shared keys | A leaked account key gives full access and cannot be limited to one person. |
| Network security group allows SSH from anywhere | Port 22 is exposed to constant scanning and brute-force attempts. |
| Key Vault uses access policies and has no purge protection | Permissions sit outside Azure roles, and a deleted vault or secret can be permanently destroyed. |
| No logging | Nobody can see who touched the vault or when. |

**10-01: Checkov before (26 passed, 17 failed)**

<img src="docs/screenshots/10-01-checkov-before.png" alt="Checkov before" width="700">

**10-02: The 17 failed checks**

<img src="docs/screenshots/10-02-checkov-failed-list.png" alt="Checkov failed checks" width="700">

**10-03: Baseline resources deployed**

<img src="docs/screenshots/10-03-baseline-resources.png" alt="Baseline resources" width="700">

**10-04: Secure score before (41%)**

<img src="docs/screenshots/10-04-secure-score-before.png" alt="Secure score before" width="500">

**10-05a and 10-05b: Open recommendations before (10)**

<img src="docs/screenshots/10-05a-recommendations-before.png" alt="Recommendations before, part 1" width="900">
<img src="docs/screenshots/10-05b-recommendations-before.png" alt="Recommendations before, part 2" width="900">

## 2. What changed

| Resource | Before | After |
|---|---|---|
| Storage account | Public blob access and shared keys allowed | Both off, HTTPS only, TLS 1.2, public network access disabled, SAS expiry policy, blob soft delete (7 days) |
| Network security group | SSH open to any source | SSH denied from the internet |
| Key Vault | Access policies, no purge protection | Azure RBAC, purge protection, public network access disabled, default network action Deny |
| Logging | None | Log Analytics workspace (30-day retention, 0.1 GB daily cap) receiving Key Vault audit logs |
| Azure Policy | None | Three audit assignments and one Deny assignment on the resource group |

## 3. Guardrails and logging

**10-13: The Deny policy refuses a storage account with anonymous access**

<img src="docs/screenshots/10-13-deny-policy-blocked.png" alt="Deny policy blocking a deployment" width="900">

**10-09: Audit policies report compliant**

<img src="docs/screenshots/10-09-policy-compliance.png" alt="Policy compliance" width="900">

**10-10: Key Vault rejects a request from the internet**

<img src="docs/screenshots/10-10-keyvault-blocked.png" alt="Key Vault blocked" width="900">

**10-11: The attempt is recorded in the audit logs (SecretList, Forbidden)**

<img src="docs/screenshots/10-11-keyvault-logs.png" alt="Key Vault audit logs" width="700">

**10-12: Role assignments (two roles, no leftovers)**

<img src="docs/screenshots/10-12-role-assignments.png" alt="Role assignments" width="900">

**10-14: Pull request check**

A GitHub Actions workflow runs Checkov on every pull request that changes a `.tf` file. It needs no Azure login and no secrets.

<img src="docs/screenshots/10-14-pr-check-passed.png" alt="Pull request check passed" width="700">

## 4. Results after

**10-06: Checkov after (37 passed, 0 failed, 6 skipped)**

<img src="docs/screenshots/10-06-checkov-after.png" alt="Checkov after" width="700">

**10-07: Secure score after (69%)**

<img src="docs/screenshots/10-07-secure-score-after.png" alt="Secure score after" width="500">

**10-08: Open recommendations after (4)**

<img src="docs/screenshots/10-08-recommendations-after.png" alt="Recommendations after" width="900">

## Checkov exceptions

Six checks are skipped in `main.tf`, each with its reason written next to the code.

| Check | Reason |
|---|---|
| CKV_AZURE_33 | The Queue service is not used, and its logging settings need shared keys, which are disabled. |
| CKV_AZURE_59 | Public network access is Disabled using the newer `public_network_access` setting. |
| CKV_AZURE_206 | Locally redundant storage is enough for a short-lived environment. |
| CKV2_AZURE_1 | Customer-managed keys are out of scope. |
| CKV2_AZURE_33 | Private endpoints are billed hourly, so they are not used. |
| CKV2_AZURE_32 | Private endpoints are billed hourly, so they are not used. |

## Recommendations still open

| Recommendation | Why it is open |
|---|---|
| Key Vault should use private link | Needs a private endpoint, which is billed hourly. |
| Storage account should use a private link connection | Same reason. |
| Microsoft Defender for Key Vault should be enabled | Paid plan. Only the free tier is used. |
| Storage accounts should restrict network access using virtual network rules | Public network access is already disabled. The recommendation looks for a firewall rule set instead. |

## Limitations

- One small environment, applied from a workstation with local Terraform state. For an automated deploy pipeline with OIDC sign-in, see [azure-oidc-terraform-pipeline](https://github.com/KB457/azure-oidc-terraform-pipeline).
- The secure score is subscription-wide and covers the free tier only.
- Conditional Access and Privileged Identity Management need paid licences and are not covered.
- This covers a subset of zero-trust principles: deny by default, least privilege and logging. It is not a full zero-trust implementation.

## Run it

```
az login
terraform init
terraform plan -out=tfplan
terraform apply "tfplan"
```

Create `terraform.tfvars` with your own `subscription_id`. It is excluded from Git. Resources sit in a dedicated resource group and were removed after the evidence was captured.

## Evidence index

| Number | Shows |
|---|---|
| 10-01 | Checkov before |
| 10-02 | The 17 failed checks |
| 10-03 | Baseline resources deployed |
| 10-04 | Secure score before |
| 10-05a, 10-05b | Open recommendations before |
| 10-06 | Checkov after |
| 10-07 | Secure score after |
| 10-08 | Open recommendations after |
| 10-09 | Policy compliance |
| 10-10 | Key Vault blocked from the internet |
| 10-11 | Key Vault audit logs |
| 10-12 | Role assignments |
| 10-13 | Deny policy blocking a deployment |
| 10-14 | Pull request check |