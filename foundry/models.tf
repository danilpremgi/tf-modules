# Build stage 4: the guardrail policy, and model deployments.
#
# The guardrail policy is created at build and kept. Filter values are proposed, for Security to confirm.
#
# Model deployments: version pinned, no auto-upgrade, the guardrail policy on every one. New
# deployments are added ONE AT A TIME (one per pipeline run), because Foundry rejects concurrent
# deployments. Model version changes are made side by side, never in place.

locals {
  # azurerm requires a severity_threshold on every filter. Jailbreak, indirect attack and protected
  # material have no severity in Azure, so they get "Medium" too. Confirm on the first build that
  # Azure accepts this, by reading the policy back with az rest.
  rai_filters = concat(
    flatten([
      for f in ["Hate", "Sexual", "Violence", "Selfharm"] : [
        for s in ["Prompt", "Completion"] : { name = f, source = s }
      ]
    ]),
    [
      { name = "Jailbreak", source = "Prompt" },
      { name = "Indirect Attack", source = "Prompt" },
      { name = "Protected Material Text", source = "Completion" },
      { name = "Protected Material Code", source = "Completion" },
    ]
  )
}

resource "azurerm_cognitive_account_rai_policy" "guardrail" {
  count = local.stage_post_cap ? 1 : 0

  name                 = var.guardrail_policy_name
  cognitive_account_id = azurerm_cognitive_account.foundry[0].id
  base_policy_name     = "Microsoft.DefaultV2"
  mode                 = "Default" # Synchronous filtering: blocked content never reaches the caller
  tags                 = var.tags

  dynamic "content_filter" {
    for_each = local.rai_filters
    content {
      name               = content_filter.value.name
      source             = content_filter.value.source
      filter_enabled     = true
      block_enabled      = true
      severity_threshold = "Medium"
    }
  }
}

resource "azurerm_cognitive_deployment" "this" {
  for_each = local.stage_post_cap ? var.model_deployments : {}

  name                   = each.key
  cognitive_account_id   = azurerm_cognitive_account.foundry[0].id
  rai_policy_name        = azurerm_cognitive_account_rai_policy.guardrail[0].name
  version_upgrade_option = "NoAutoUpgrade"

  model {
    format  = "OpenAI"
    name    = each.value.model
    version = each.value.version
  }

  sku {
    name     = each.value.sku_name
    capacity = each.value.capacity
  }
}
