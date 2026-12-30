terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

variable "subscription_id" {
  type = string
}

locals {
  location = "swedencentral"
  tags = {
    project   = "zerotrust"
    ephemeral = "true"
    expiry    = "2027-01-04"
  }
}

data "azurerm_resource_group" "rg" {
  name = "rg-zerotrust-demo"
}

data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}


resource "azurerm_storage_account" "weak" {
  name                     = "stzt${random_string.suffix.result}"
  resource_group_name      = data.azurerm_resource_group.rg.name
  location                 = local.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  tags                     = local.tags

  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false
  https_traffic_only_enabled      = true
  min_tls_version                 = "TLS1_2"
  public_network_access           = "Disabled"


  #checkov:skip=CKV_AZURE_33:Queue service is not used, and its logging needs shared keys which are disabled.
  #checkov:skip=CKV_AZURE_59:Public network access is Disabled using the newer public_network_access setting.
  #checkov:skip=CKV_AZURE_206:LRS is enough for a short-lived demo.
  #checkov:skip=CKV2_AZURE_1:Customer-managed keys are out of scope for this demo.
  #checkov:skip=CKV2_AZURE_33:Private endpoints are billed hourly, so they are skipped.

  sas_policy {
    expiration_period = "01.00:00:00"
  }

  blob_properties {
    delete_retention_policy {
      days = 7
    }
  }
}


resource "azurerm_network_security_group" "weak" {
  name                = "nsg-zerotrust-demo"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.rg.name
  tags                = local.tags

  security_rule {
    name                       = "deny-ssh-from-internet"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_key_vault" "weak" {
  name                       = "kv-zt-${random_string.suffix.result}"
  location                   = local.location
  resource_group_name        = data.azurerm_resource_group.rg.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  soft_delete_retention_days = 7
  purge_protection_enabled   = true
  rbac_authorization_enabled = true
  tags                       = local.tags

  public_network_access_enabled = false

  #checkov:skip=CKV2_AZURE_32:Private endpoints are billed hourly, so they are skipped.

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }
}

resource "azurerm_role_assignment" "kv_admin" {
  scope                = azurerm_key_vault.weak.id
  role_definition_name = "Key Vault Administrator"
  principal_id         = data.azurerm_client_config.current.object_id
}


resource "azurerm_log_analytics_workspace" "logs" {
  name                = "log-zerotrust-demo"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.rg.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  daily_quota_gb      = 0.1
  tags                = local.tags
}

resource "azurerm_monitor_diagnostic_setting" "kv_logs" {
  name                       = "kv-to-log-analytics"
  target_resource_id         = azurerm_key_vault.weak.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.logs.id

  enabled_log {
    category_group = "audit"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}


locals {
  audit_policies = {
    audit-storage-public = "Storage account public access should be disallowed"
    audit-storage-https  = "Secure transfer to storage accounts should be enabled"
    audit-kv-deletion    = "Key vaults should have deletion protection enabled"
  }
}

data "azurerm_policy_definition" "audit" {
  for_each     = local.audit_policies
  display_name = each.value
}

resource "azurerm_resource_group_policy_assignment" "audit" {
  for_each             = local.audit_policies
  name                 = each.key
  resource_group_id    = data.azurerm_resource_group.rg.id
  policy_definition_id = data.azurerm_policy_definition.audit[each.key].id
}

# Deny: blocks any storage account that allows public blob access.
resource "azurerm_resource_group_policy_assignment" "deny_public_blob" {
  name                 = "deny-storage-public"
  resource_group_id    = data.azurerm_resource_group.rg.id
  policy_definition_id = data.azurerm_policy_definition.audit["audit-storage-public"].id
  parameters = jsonencode({
    effect = { value = "Deny" }
  })
}