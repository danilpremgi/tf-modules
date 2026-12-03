# foundry-platform v2.0.1

> **v2.0.0** drops the `moved` blocks that v1.2.0 used to carry resources from their old names
> (`this`, `ai`, `foundry`, `guardrail`) to the Azure abbreviations (`cosno`, `st`, `srch`, `kv`,
> `aif`, `proj`, ...). **A caller still on v1.0.0 or v1.1.0 must upgrade through v1.2.0 first**
> (tag `foundry-v1.2.0`) and apply once, or its resources are destroyed and recreated. Inputs and
> outputs are the same as v1.2.0. See [Version history](#version-history).

A Terraform module that builds **one Microsoft Foundry resource** with the Standard agent setup on
private networking, in the same way for every team.

It uses **azurerm wherever the pinned version supports Foundry natively, and azapi only for what
azurerm can't do yet**. No Azure Verified Module.

| azurerm (native) | azapi (no azurerm resource below 4.60) |
|---|---|
| Foundry account, with the agent subnet injected (`azurerm_cognitive_account`) | The account's Key Vault connection |
| Projects (`azurerm_cognitive_account_project`) | Each project's connections to Cosmos DB, Storage and Search |
| Guardrail policy (`azurerm_cognitive_account_rai_policy`) | Each project's capability host |
| Model deployments (`azurerm_cognitive_deployment`) | The APIM connection |
| Data stores, private endpoints, diagnostics, every role assignment | Reading a project's `internalId`, and checking existing stores |

It works with **azurerm 4.55.0 up to (not including) 4.60**, so it fits every Clarion pin that
allows 4.55 or later: the IT Dev landing zone (`< 4.57`), IT Prod (`< 4.58`) and the Foundry
Terraform (`< 4.60`). 4.55.0 is the first version with Foundry projects. azapi is `~> 2.5`. Its tests pass on
azurerm 4.55.0 and 4.56.0 with azapi 2.5.0, and on azurerm 4.59.0 with the latest azapi 2.x.

As azurerm gains support (connections from 4.81.0, capability hosts not yet), each azapi resource
can move to azurerm once the pin allows it (Section 15).

It's the same design as the earlier all-azapi version, archived at `E:\Desktop\Foundry\archive\foundry-platform-azapi-only`: the
same inputs, outputs, build stages, roles and bring-your-own option. [Section 15](#15-how-the-two-versions-differ)
compares them.

- [1. What it's for](#1-what-its-for)
- [2. What it builds](#2-what-it-builds)
- [3. What it doesn't build](#3-what-it-doesnt-build)
- [4. Before you start](#4-before-you-start)
- [5. Quick start](#5-quick-start)
- [6. Inputs, in detail](#6-inputs-in-detail)
- [7. The parts of the module, file by file](#7-the-parts-of-the-module-file-by-file)
- [8. Building it: `build_stage`](#8-building-it-build_stage)
- [9. Day-to-day tasks](#9-day-to-day-tasks)
- [10. Outputs and where they go](#10-outputs-and-where-they-go)
- [11. Settings you can't change later](#11-settings-you-cant-change-later)
- [12. Troubleshooting](#12-troubleshooting)
- [13. Versioning and moving the module](#13-versioning-and-moving-the-module)
- [14. Still to confirm](#14-still-to-confirm)
- [15. How the two versions differ](#15-how-the-two-versions-differ)

---

## 1. What it's for

Each team (IT, Integrations, Software Engineering) gets its own Foundry
resources in its own subscriptions, created only when the team first needs them:

| Workload code | Where | What goes in it |
|---|---|---|
| `ai` | The team's **non-prod** subscription | A **Dev** and a **Test** project per use case. Synthetic or anonymised data only |
| `aiint` | The team's **Prod** subscription | Prod projects for use cases with **internal** data, and only those with agents |
| `aires` | The team's **Prod** subscription | Prod projects for use cases with **resident** data. Built only when the first such workload is approved |

All of them are built the same way, so each team calls this module once per Foundry resource. It
can call it up to three times, each from its own root and state.

The design follows `Azure-Landing-Zone-IT/Foundry/terraform/` and the AVM-aligned version of it
(connections one at a time, a wait for each new project identity, ABAC-limited storage roles),
written with azurerm resources instead of azapi.

---

## 2. What it builds

```
rg-<workload>-<env>-uksouth-001                 (names.resource_group)
├── Cosmos DB for NoSQL, serverless           threads           ─┐
├── Storage account (blob)                    files              │ agent data stores (stage 1)
├── AI Search                                 vector stores      │ public access off, Entra ID only
├── Key Vault (RBAC, purge protection)        connection secrets─┘
├── private endpoints  pep-<cosno|st|srch|kv|aif>-<workload>-<env>-ukso-001
├── diagnostic settings → your Log Analytics workspace
└── Foundry account (AIServices)                                      (stage 2)
    ├── agent subnet injected, local auth off, public access off
    ├── Key Vault connection (always the first connection)
    ├── guardrail policy raip-clarion-baseline                        (stage 4)
    ├── model deployments                                             (stage 4)
    └── projects, one per use case and environment                    (stage 3)
        ├── connections to Cosmos DB, Storage, Search (Entra ID)
        ├── capability host (binds the project's agents to those stores)
        └── apim-agent-models connection (optional, once confirmed)
```

Plus the role assignments between them (Section 7, `projects.tf` and `foundry.tf`).

The resource group, Cosmos DB, Storage, AI Search and Key Vault are created **by default**: each
Foundry resource gets its own. Each one can instead be an
**existing** resource you pass in through `existing` (Section 9.11).

---

## 3. What it doesn't build

The calling root, the team's landing zone or another team owns these. The module expects them
to exist already: it reuses the landing zone and never creates networking, DNS, logging or APIM.

| Thing | Who builds it | How the module gets it |
|---|---|---|
| Provider and backend config, subscription | The calling root | The module deploys into the caller's `azurerm` and `azapi` subscription. Point both at the same one |
| VNet, **agent subnet** (delegated to `Microsoft.App/environments`), **private endpoint subnet**, NSGs, routes | The team's landing zone | `agent_subnet_id`, `private_endpoint_subnet_id` |
| NSG and firewall rules that allow the Foundry private endpoint IP | The landing zone, and Connectivity | You pick the IP and pass it as `foundry_private_endpoint_ip` |
| **Log Analytics workspace** | The landing zone (or a central one) | `log_analytics_workspace_id` |
| Private DNS zones, and the policy that adds private endpoint DNS records | Connectivity (Sub-Connectivity-001) | Nothing by default. Optionally `private_dns_zone_ids` |
| Hub firewall AI rule collection group | Connectivity | Nothing. It's a gate before stage 2 |
| The team's **APIM** instance | The landing zone | `apim_principal_id` (its managed identity) |
| AI gateway APIs, app registration, allowlists | The APIM pipeline (`Azure-Landing-Zone-IT/Foundry/ai-gateway/`) | Nothing. It uses this module's outputs |
| People's access (the team group's Foundry User, Account Owner) | PIM | Nothing |
| Agents, prompts, evaluations | Each team's agent pipeline | Nothing. It uses the projects |

---

## 4. Before you start

1. **The landing zone is in place:**
   - the agent subnet, **/26 in non-prod and /24 in Prod**, delegated to
     `Microsoft.App/environments`, and used by no other Foundry resource
   - a private endpoint subnet with room for five endpoints
   - NSG rules for the agent and APIM traffic
2. **A free IP for the Foundry private endpoint** in the private endpoint subnet. The NSGs and the
   hub firewall rules name it.
3. **The pipeline's service connection** can create resources and assign roles in the subscription
   (for example Contributor plus Role Based Access Control Administrator, or Owner). It also
   assigns itself Cosmos DB Operator and Storage Blob Data Contributor on the new stores, which
   Microsoft needs to set up the capability hosts.
4. **Resource providers** registered in the subscription: `Microsoft.CognitiveServices`,
   `Microsoft.App`, `Microsoft.DocumentDB`, `Microsoft.Search`, `Microsoft.Storage`,
   `Microsoft.KeyVault`.
5. **The pipeline runs on the Managed DevOps Pool** (`useSelfHostedAgent: true`). After stage 1
   only agents inside the VNet can reach the stores' data planes.
6. **Names chosen** following the Clarion naming convention, and the Foundry account name checked to be
   free globally. It's also the account's public subdomain.
7. **Terraform 1.10.5 or later**, azurerm `>= 4.55, < 4.60` (4.55 is the first version with
   Foundry projects), azapi `~> 2.5`, time `~> 0.12`. The agent pool must be able to download
   the azapi provider (registry.terraform.io, or your provider mirror).

---

## 5. Quick start

A calling root has four parts: backend and providers, lookups of the landing zone's resources,
the module call, and outputs. `Azure-Landing-Zone-IT/Foundry/terraform-module/` is a working caller:
copy it, set the azurerm version to your pin, and point `source` at this module.

> **No landing zone yet?** [`examples/new-subscription/`](examples/new-subscription/README.md)
> deploys into an empty subscription. It creates the VNet, the delegated agent subnet, the private
> endpoint subnet, NSGs, the 7 private DNS zones and a Log Analytics workspace, then calls this
> module. Use it for a sandbox or proof of concept.
>
> **In a landing zone?** [`examples/existing-landing-zone/`](examples/existing-landing-zone/README.md)
> looks up the landing zone's VNet, subnets, Log Analytics and APIM, uses a remote backend, and
> shows how to use an existing resource group, Key Vault or data stores. Its README also lists
> which resources the design shares and which are dedicated to each Foundry resource or project.

```hcl
# terraform.tf: backend and providers (the module has none of its own)
terraform {
  backend "azurerm" {}                          # the pipeline passes the state key
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = ">= 4.55, < 4.57" } # e.g. the IT Dev landing zone's pin
    azapi   = { source = "azure/azapi", version = "~> 2.5" }
    time    = { source = "hashicorp/time", version = "~> 0.12" }
  }
}

provider "azurerm" {
  features {
    key_vault { purge_soft_delete_on_destroy = false }
  }
  subscription_id     = var.deployment_subscription_id
  storage_use_azuread = true                    # the agent storage account has shared keys off
}

provider "azapi" {
  subscription_id = var.deployment_subscription_id
}

# main.tf: look up the landing zone by name, pass IDs to the module
data "azurerm_subnet" "agent" {
  name                 = "snet-aiagent-itdev-uksouth-001"
  virtual_network_name = "vnet-itdev-uksouth-001"
  resource_group_name  = "rg-networking-itdev-uksouth-001"
}

data "azurerm_subnet" "private_endpoints" {
  name                 = "snet-infra-itdev-uksouth-001"
  virtual_network_name = "vnet-itdev-uksouth-001"
  resource_group_name  = "rg-networking-itdev-uksouth-001"
}

data "azurerm_log_analytics_workspace" "team" {
  name                = "log-itdev-uksouth-001"
  resource_group_name = "rg-shared-itdev-uksouth-001"
}

module "foundry" {
  source = "../modules/foundry-platform/v2.0.1"     # or the git source once moved (Section 13)

  workload    = "ai"
  environment = "itdev"
  build_stage = 1

  names = {
    resource_group  = "rg-ai-itdev-uksouth-001"
    foundry_account = "aif-ai-itdev-uksouth-001"
    cosmos          = "cosno-ai-itdev-uksouth-001"
    storage         = "stchgaiitdevukso01"
    search          = "srch-ai-itdev-uksouth-001"
    key_vault       = "kv-ai-itdev-uks-001"
  }
  tags = { "Environment" = "Development", "Primary Support" = "IT" }

  agent_subnet_id             = data.azurerm_subnet.agent.id
  private_endpoint_subnet_id  = data.azurerm_subnet.private_endpoints.id
  foundry_private_endpoint_ip = "10.111.12.250"
  log_analytics_workspace_id  = data.azurerm_log_analytics_workspace.team.id

  apim_scope          = "itdev-ai"
  gateway_environment = "nonprod"

  projects = {
    "proj-platformcheck-dev" = { description = "Build verification only" }
  }
}
```

Then run the pipeline once per build stage (Section 8).

---

## 6. Inputs, in detail

Required inputs have no default. **Fixed** means it can't change after the resource is created
(Section 11).

### Placement and naming

| Input | Type | Default | What it does |
|---|---|---|---|
| `workload` | string | required | Workload code: `ai`, `aiint` or `aires`. Used in private endpoint, diagnostic and connection names |
| `environment` | string | required | The `departmentEnvironment` part of names, e.g. `itdev`, `itprod`, `intdev` |
| `location` | string | `uksouth` | Region for every resource. **Fixed** |
| `location_short` | string | `ukso` | Short region code in private endpoint names |
| `names` | object | required | Names that don't follow one pattern. `foundry_account` is always required (**fixed**, also the public subdomain, must be globally unique). `resource_group`, `cosmos`, `storage` (3-24 lower-case letters and digits), `search` and `key_vault` (max 24 characters) are needed only for resources the module creates. Leave out any you give in `existing`. Follow the Clarion naming convention |
| `existing` | object | `{}` | Existing resources to use instead of creating them: `resource_group_name`, `key_vault_id`, `cosmos_db_id`, `storage_account_id`, `search_service_id`. Each one left null is created. See Section 9.11 |
| `tags` | map(string) | required | Applied to every resource and the resource group |

### Build control

| Input | Type | Default | What it does |
|---|---|---|---|
| `build_stage` | number | `1` | How much to build: 1, 2, 3 or 4. See Section 8 |
| `role_propagation_wait` | string | `120s` | Wait after the project role assignments before the capability host. Raise it if capability hosts fail with authorisation errors |

### From the landing zone

| Input | Type | Default | What it does |
|---|---|---|---|
| `agent_subnet_id` | string | required | Subnet ID injected into the Foundry account for agents. Must be delegated to `Microsoft.App/environments` and not used by another Foundry resource. **Fixed** |
| `private_endpoint_subnet_id` | string | required | Subnet ID for all five private endpoints |
| `foundry_private_endpoint_ip` | string | required | First of **three consecutive** static IPs for the Foundry account's private endpoint (`10.0.0.250` uses `.250`, `.251` and `.252`). All three must be free in that subnet and allowed by the NSG and firewall rules |
| `log_analytics_workspace_id` | string | required | Workspace resource ID for the diagnostic settings. Can be in another subscription (Section 9.8) |
| `private_dns_zone_ids` | map(string) | `{}` | Leave empty when Azure Policy adds the private DNS records, which is the Clarion default. Otherwise give a map of zone name to zone ID for `privatelink.documents.azure.com`, `privatelink.blob.core.windows.net`, `privatelink.search.windows.net`, `privatelink.vaultcore.azure.net`, `privatelink.cognitiveservices.azure.com`, `privatelink.openai.azure.com` and `privatelink.services.ai.azure.com`. The zone groups are ignored after creation either way |
| `apim_principal_id` | string | `null` | Object ID of the team's APIM managed identity. When set, APIM gets **Foundry User** on the account, and **Foundry Agent Consumer** on projects with `published_by_apim = true` |

### Data stores

| Input | Type | Default | What it does |
|---|---|---|---|
| `zone_redundant` | bool | `false` | `true` makes Cosmos DB zone redundant and storage ZRS. Use `true` in Prod. **Fixed** |
| `search` | object | `{}` | `sku` (`basic`), `replica_count` (1), `partition_count` (1). In Prod use `standard` with at least 2 replicas, for zone redundancy and the SLA |

Not configurable on purpose: Cosmos DB is serverless with 7-day continuous backup, all stores have
public access and local or shared-key auth off, and Key Vault uses RBAC with purge protection.

### Projects and APIM

| Input | Type | Default | What it does |
|---|---|---|---|
| `projects` | map(object) | `{}` | One entry per project, keyed by project name, e.g. `proj-repairs-triage-dev`. Created at stage 3 and later. Fields below |
| `projects[*].display_name` | string | the key | Name shown in the Foundry portal |
| `projects[*].description` | string | `""` | Free text, e.g. the use case and its owner |
| `projects[*].published_by_apim` | bool | `false` | `true` when APIM fronts this project's agents. Gives APIM Foundry Agent Consumer on it. Needs `apim_principal_id` |
| `projects[*].apim_connection_models` | list(string) | `[]` | Deployments the project's agents may call through APIM. Non-empty creates the `apim-agent-models` connection. **Leave empty until that connection's properties are confirmed** (Section 14) |
| `projects[*].application_insights` | string | `null` | **v1.1.0.** Key of an entry in `application_insights`. Creates the project's connection to that Application Insights, so its agent traces go there. A use case's Dev and Test projects normally share one |
| `projects[*].role_assignments` | map(object) | `{}` | **v1.1.0.** Extra roles on this project only, keyed by a stable name. Fields: `principal_id` (object ID), `role` (`foundry_user` by default, `foundry_agent_consumer`, or a role definition GUID), `principal_type` (`ServicePrincipal` by default, `User` or `Group`), `description`. Use it for the use case's pipeline identity |
| `application_insights` | map(object) | `{}` | **v1.1.0.** One Application Insights per use case, keyed by a short use case name. Fields: `name` (e.g. `appi-<usecase>-<env>-uks`), `retention_in_days` (90 by default). Workspace-based, in `log_analytics_workspace_id`. Created from stage 3 |
| `apim_scope` | string | required | The APIM scope for this resource, e.g. `itdev-ai`. Used in the APIM connection's URL |
| `gateway_environment` | string | required | `nonprod` or `prod`. Used for the audience `api://ai-gateway-<env>` |
| `ai_hostname` | string | `null` | The Clarion-owned AI hostname on APIM. Needed only when a project sets `apim_connection_models` |

### Models

| Input | Type | Default | What it does |
|---|---|---|---|
| `model_deployments` | map(object) | `{}` | One entry per deployment, keyed by deployment name. Created at stage 4 only. Fields: `model` (e.g. `gpt-4.1-mini`), `version` (pinned), `sku_name` (`Standard` = Regional Standard, or `GlobalStandard`), `capacity` (thousands of tokens per minute). Every deployment gets `NoAutoUpgrade` and the guardrail policy |
| `guardrail_policy_name` | string | `raip-clarion-baseline` | Name of the content filter policy the module creates and puts on every deployment |

---

## 7. The parts of the module, file by file

### Resource names
Each resource the module creates once is named after the Azure resource abbreviation its Azure
name uses, so the Terraform address and the Azure name match. Resources that are a relationship
(a connection, a role assignment, a wait) keep a descriptive name instead.

| Terraform address | Azure name | Was (v1.0.0 and v1.1.0) |
|---|---|---|
| `azurerm_resource_group.rg` | `rg-<workload>-<env>-uksouth-001` | `.ai` |
| `azurerm_cosmosdb_account.cosno` | `cosno-...` | `.this` |
| `azurerm_storage_account.st` | `st...` | `.this` |
| `azurerm_search_service.srch` | `srch-...` | `.this` |
| `azurerm_key_vault.kv` | `kv-...` | `.this` |
| `azurerm_private_endpoint.pep["cosno"/"st"/"srch"/"kv"/"aif"]` | `pep-<key>-...` | `.this` |
| `azurerm_monitor_diagnostic_setting.diag[...]` | `diag-<key>-...` | `.this` |
| `azurerm_cognitive_account.aif` | `aif-...` | `.foundry` |
| `azurerm_cognitive_account_project.proj["<project>"]` | `proj-...` | `.this` |
| `azurerm_cognitive_account_rai_policy.raip` | `raip-clarion-baseline` | `.guardrail` |
| `azurerm_cognitive_deployment.model["<deployment>"]` | the deployment name | `.this` |
| `azurerm_application_insights.appi["<use case>"]` | `appi-...` | `.this` |

The `moved` blocks for these renames were in v1.2.0 only. From v2.0.0 a caller on the old names
must apply v1.2.0 (tag `foundry-v1.2.0`) once before upgrading.

| File | Resources | Provider resource types |
|---|---|---|
| `versions.tf` | none | azurerm `>= 4.55, < 4.60`, azapi `~> 2.5`, time |
| `locals.tf` | none | |
| `existing.tf` | data sources for bring-your-own | `azurerm_resource_group`, and `azapi_resource` for the stores (it sees more of their settings) |
| `data_stores.tf` | stage 1 | native azurerm |
| `foundry.tf` | stage 2 | `azurerm_cognitive_account` (native) |
| `connections.tf` | stages 2 and 3 | `azapi_resource` (connections, capability hosts) and `data.azapi_resource` (project internalId) |
| `projects.tf` | stages 3 and 4 | `azurerm_cognitive_account_project` (native) |
| `models.tf` | stage 4 | `azurerm_cognitive_account_rai_policy`, `azurerm_cognitive_deployment` (native) |
| `use_cases.tf` (v1.1.0) | stage 3 and later | `azurerm_application_insights`, `azurerm_role_assignment` (native), and `azapi_resource` for the Application Insights connection |

### `versions.tf`
Provider requirements only. There's no `provider` or `backend` block, so the caller decides
the subscription and the state. It also lists what is azurerm and what is azapi, and why 4.55 is the floor.

### `locals.tf`
- The build stage switches: `stage_account` (2+), `stage_projects` (3+), `stage_post_cap` (4).
- Role definition **IDs**, not names. The Foundry roles were renamed, so names aren't stable.
- `storage_replication`: `ZRS` when `zone_redundant`, otherwise `LRS`.

### `existing.tf`: bring your own
- `local.create`: for each of `rg`, `cosmos`, `storage`, `search` and `key_vault`, whether the
  module creates it (its `existing` field is null) or uses an existing one.
- Data sources that read each existing resource at **plan** time, so a wrong ID fails the plan,
  with postconditions that check it suits Foundry (Section 9.11). The stores are read with azapi,
  because azurerm's data sources don't expose public access, shared key or local auth settings.
- `local.rg`, `local.cosmos`, `local.storage`, `local.search`, `local.key_vault`: one shape
  (ID, name, endpoint) for created and existing resources alike. The rest of the module only uses
  these, so it doesn't care which.

### `data_stores.tf`: stage 1
Each store below has `count = 0` when it's in `existing`. Its private endpoint and diagnostic
setting are then skipped too.

| Resource | Notes |
|---|---|
| `azurerm_resource_group.rg` | Holds the Foundry account, projects, private endpoints and every store the module creates |
| `azurerm_cosmosdb_account.cosno` | Serverless, Session consistency, continuous backup. `ignore_changes` on capabilities so Terraform never triggers the one-way serverless-to-provisioned change |
| `azurerm_storage_account.st` | StorageV2, TLS 1.2, no shared keys, no public blobs, 7-day soft delete |
| `azurerm_search_service.srch` | Size from `search`, local auth off |
| `azurerm_key_vault.kv` | RBAC, 90-day soft delete, purge protection. Deleting it breaks the Foundry account, and purge protection keeps its name reserved for 90 days |
| `azurerm_role_assignment.deployer_*` | The pipeline identity's Cosmos DB Operator and Storage Blob Data Contributor |
| `azurerm_private_endpoint.pep` | `cosno`, `st`, `srch` and `kv` at stage 1, and `aif` (Foundry, on `foundry_private_endpoint_ip`) from stage 2. DNS zone groups are ignored after creation, so Azure Policy can add them |
| `azurerm_monitor_diagnostic_setting.diag` | All logs and metrics to `log_analytics_workspace_id`, for each store and, from stage 2, the Foundry account |

### `foundry.tf`: stage 2
| Resource | Notes |
|---|---|
| `azurerm_cognitive_account.aif` | The Foundry account: `kind = "AIServices"`, S0, system-assigned identity, `project_management_enabled`, `local_auth_enabled = false`, public access off, `network_acls` deny, and `network_injection { scenario = "agent" }` into the agent subnet |
| `azurerm_role_assignment.foundry_kv_secrets_officer` + `time_sleep.foundry_kv_role` | The account's identity gets Key Vault Secrets Officer, then a 5-minute wait for it to apply |
| `azurerm_role_assignment.apim_foundry_user` | Only when `apim_principal_id` is set |

There's no account capability host: with the agent subnet injected, Agent Service creates it.

### `connections.tf`: azapi, for what azurerm can't do
The only azapi resources in the module. Their parents are the azurerm account and projects.
Each one is tracked on its own, so a plan shows drift, and each retries on Foundry's conflict
errors ("Another operation is in progress", `RequestConflict`, a 412 during a delete).

| Resource | Deploys | Stage |
|---|---|---|
| `azapi_resource.kv_connection` | The account's Key Vault connection (`AzureKeyVault`, `AccountManagedIdentity`). It **must be the account's first connection** | 2 |
| `azapi_resource.connection_cosmos`, `connection_storage`, `connection_search` (per project) | Entra ID connections to the three agent stores, one at a time to avoid conflicts. Named `cosmos-`, `storage-` and `search-<workload>-<env>` | 3 |
| `azapi_resource.project_capability_host` (per project) | `caphost-<project>`. Binds the project's agents to the three connections. **Fixed per project** | 3 |
| `data.azapi_resource.project` (per project) | Reads the project's `internalId`, which `azurerm_cognitive_account_project` doesn't expose. It becomes the workspace ID in the stage 4 storage role | 3+ |
| `azapi_resource.apim_connection` | The `apim-agent-models` connection. **Illustrative until confirmed** (Section 14) | 3+ |

API versions: `2025-06-01` for connections and the project read, and `2025-04-01-preview` for
capability hosts. Schema
validation is off only where azapi's embedded schema doesn't know a property yet: the Key Vault
connection's `authType` and the capability host's `capabilityHostKind`.
### `projects.tf`: stages 3 and 4
For each entry in `projects`, in this order:

1. `azurerm_cognitive_account_project.proj`: the project, with a system-assigned identity. It
   waits for the Key Vault connection (azapi).
2. `time_sleep.project_identity`: 10 seconds for the new identity to replicate.
3. `azurerm_role_assignment.project`: the project identity gets Foundry User on the account,
   Cosmos DB Operator, Storage Account Contributor, Storage Blob Data Contributor, Search Index
   Data Contributor and Search Service Contributor.
4. `time_sleep.project_roles`: waits `role_propagation_wait`.
5. The azapi connections, one at a time, then the azapi capability host (`connections.tf`).
   **Fixed per project.**

At stage 4, once the capability host has created the database and containers:

6. `azurerm_cosmosdb_sql_role_assignment.project_enterprise_memory`: Cosmos DB Built-in Data
   Contributor on the `enterprise_memory` database.
7. `azurerm_role_assignment.project_agent_containers`: Storage Blob Data Owner on the storage
   account, limited by an ABAC condition to containers named `<project workspace id>*-azureml-agent`.
   The workspace ID comes from the project's `internalId`, read with azapi.

APIM:

8. `azurerm_role_assignment.apim_agent_consumer`: for projects with `published_by_apim`.
9. `azapi_resource.apim_connection` (`connections.tf`).

### `models.tf`: stage 4
| Resource | Notes |
|---|---|
| `azurerm_cognitive_account_rai_policy.raip` | Content filter policy on base `Microsoft.DefaultV2`, mode `Default`. Hate, sexual, violence and self-harm filters on prompts and completions at Medium, blocking. Jailbreak and indirect attack on prompts. Protected material (text and code) on completions. azurerm requires a severity on **every** filter, so the four that have none in Azure also get `Medium` (to confirm, Section 14). The values are proposed, for Security to confirm |
| `azurerm_cognitive_deployment.model` | One per `model_deployments` entry. OpenAI format, pinned version, `NoAutoUpgrade`, the guardrail policy |

### `use_cases.tf`: per use case (v1.1.0)
| Resource | Notes |
|---|---|
| `azurerm_application_insights.appi` | One per `application_insights` entry. Workspace-based in the shared Log Analytics workspace, `application_type = "other"` |
| `azapi_resource.app_insights_connection` | One per project with `application_insights` set: `appi-<key>`, category `AppInsights`. The connection string is sent with `sensitive_body`, so it never appears in a plan. Created after the capability host. **To confirm** on the first build |
| `azurerm_role_assignment.project_extra` | One per `projects[*].role_assignments` entry, scoped to that project only |

### `outputs.tf`
See Section 10.

### `tests/existing.tftest.hcl`
Nine tests with mocked azurerm, azapi and time providers, so they need no Azure access. Run
`terraform test` in the module folder:
- everything created by default
- everything existing (nothing created, no private endpoints or diagnostics, roles on the existing stores)
- an existing Cosmos DB with public access rejected
- an existing storage account with shared keys rejected
- a missing name rejected
- stage 4 with a project and a model, applied against the mocks: the azurerm account and project,
  the azapi Key Vault connection on the azurerm account, the azapi capability host on the azurerm
  project using its Cosmos DB connection, the workspace ID read with azapi and used in the ABAC
  condition, a 12-filter guardrail and a pinned model
- v1.1.0: an unknown `application_insights` key and an unknown role are rejected, and a stage 4
  run checks the use case's Application Insights is in the shared workspace, the project is
  connected to it, and its pipeline identity gets Foundry User (and a role given as a GUID) on
  that project only

---
## 8. Building it: `build_stage`

Terraform can't pause mid-apply for someone to run a check, so the build is split into four
applies, with a check between each. Raise `build_stage` by one per pipeline run.

| Stage | Creates | Check before going on |
|---|---|---|
| **1** | Resource group, Cosmos DB, Storage, Search, Key Vault, their private endpoints and diagnostics, and the pipeline identity's data roles | From the Managed DevOps Pool and a VM in the spoke, every private endpoint name resolves to its private IP. **Also, before stage 2:** the hub firewall AI rules are in place |
| **2** | Foundry account with the agent subnet injected, its private endpoint on the fixed IP and diagnostics, the Key Vault role and connection, and APIM's Foundry User role (if set) | The plan shows **no replacement** of the account. Key Vault is listed under Connected resources. The Foundry endpoint resolves privately |
| **3** | Projects, their roles, store connections and capability hosts | A GET on each project's capability host shows the three stores. The first run of this stage is the first time the agent subnet has to resolve and reach the stores' private endpoints: if it fails, check DNS from the agent subnet before retrying |
| **4** | The Cosmos DB and container data roles, the guardrail policy and the model deployments | Roles show on the database and storage account, and a test agent can create a thread |

Why the build is staged:
- Stage 2 fails if the firewall or DNS isn't right, and some of its settings are fixed.
- Key Vault has to be the account's first connection, so it comes before any project.
- The stage 4 roles point at things that only exist once a capability host has run.

Rules:
- **Start every new Foundry resource at 1**, and leave it at **4** once it's built.
- **Never lower it.** Lowering removes resources from the config, and from v2.0.0 nothing stops
  Terraform deleting them, including the account and the stores with their data.
- Don't skip a stage on a new resource. Validation allows it, but you lose the checks.

---

## 9. Day-to-day tasks

All of these are tfvars changes, made through a PR and a pipeline run at `build_stage = 4`.

### 9.1 Onboard a use case (non-prod)
Add its Dev and Test projects, its Application Insights, and its pipeline identity's role:
```hcl
application_insights = {
  repairs = { name = "appi-repairs-itdev-uks" }
}

projects = {
  "proj-platformcheck-dev" = { description = "Build verification only" }

  "proj-repairs-triage-dev" = {
    description          = "Repairs triage"
    application_insights = "repairs"
    role_assignments     = { pipeline = { principal_id = "<pipeline identity object ID>" } }
  }
  "proj-repairs-triage-test" = {
    description          = "Repairs triage"
    application_insights = "repairs"
    role_assignments     = { pipeline = { principal_id = "<pipeline identity object ID>" } }
  }
}
```
Then:
1. Take `project_principal_ids` from the outputs and add them to the APIM identity and scope
   tfvars (`Azure-Landing-Zone-IT/Foundry/ai-gateway/envs/<env>/`).
2. Give the app its Application Insights connection string, from the sensitive
   `application_insights_connection_strings` output, if it sends its own traces.

To create the pipeline service connection itself (outside Terraform), make it first and use its
identity's object ID in `role_assignments`.

Each project uses addresses in the agent subnet, so check capacity first.

### 9.2 Onboard a use case (Prod)
Only use cases with agents get a Prod project. Add it to the `aiint` or `aires`
resource's tfvars. The data protection assessment decides which, not the team.

### 9.3 Remove a use case
Delete its projects from `projects`. This **deletes the project and its agent data** (threads,
files, vector stores). Take any exports first, and remove its IDs from the APIM tfvars.

### 9.4 Add a model deployment
```hcl
model_deployments = {
  "gpt-4.1-mini" = { model = "gpt-4.1-mini", version = "2025-04-14", capacity = 50 }
}
```
- Add **one deployment per pipeline run**. Foundry rejects deployments made at
  the same time.
- Check regional quota first.
- Add the deployment to the APIM scope's allowlists.

### 9.5 Change a model version
Don't edit `version` in place. Add a new deployment side by side (e.g. `gpt-4.1-mini-2026-01`),
move callers to it through APIM, then remove the old one.

### 9.6 Connect APIM
Once the team's APIM instance exists, pass its identity:
```hcl
data "azurerm_api_management" "apim" {
  name                = "apim-chg-itdev-ukso-001"
  resource_group_name = "rg-apim-itdev-uksouth-001"
}

module "foundry" {
  # ...
  apim_principal_id = data.azurerm_api_management.apim.identity[0].principal_id
}
```
Then set `published_by_apim = true` on projects whose agents APIM fronts.

### 9.7 Give a project its APIM models connection
Only after the connection's properties are confirmed (Section 14). Then set `ai_hostname`, and
on the project set `apim_connection_models = ["gpt-4.1-mini"]`.

### 9.8 Use an existing Log Analytics workspace
The module always uses an existing workspace. It never creates one. Pass its ID as a string, or
better, look it up so a wrong name fails at plan:
```hcl
data "azurerm_log_analytics_workspace" "team" {
  name                = "log-itdev-uksouth-001"
  resource_group_name = "rg-shared-itdev-uksouth-001"
}
# log_analytics_workspace_id = data.azurerm_log_analytics_workspace.team.id
```
If the workspace is in another subscription, look it up with an aliased provider:
```hcl
provider "azurerm" {
  alias           = "management"
  subscription_id = "<workspace subscription id>"
  features {}
}

data "azurerm_log_analytics_workspace" "central" {
  provider            = azurerm.management
  name                = "log-central-uksouth-001"
  resource_group_name = "rg-monitoring-uksouth-001"
}
```
The pipeline's identity also needs rights on that workspace to create diagnostic settings that
send to it.

### 9.9 Build a Prod resource
Same call, with Prod values:
```hcl
workload       = "aiint"
environment    = "itprod"
zone_redundant = true
search         = { sku = "standard", replica_count = 2 }
gateway_environment = "prod"
apim_scope          = "itprod-aiint"
```
Use its own root (or tfvars), state key, /24 agent subnet and private endpoint IP, and start at
`build_stage = 1`.

### 9.10 Use it for another team
1. In the team's landing zone: the agent subnet, NSG rules, a private endpoint IP and APIM
   (Section 4).
2. Copy `Azure-Landing-Zone-IT/Foundry/terraform-module/` into the team's repo. Change the lookups to its landing zone
   and `source` to the tagged module.
3. Write its tfvars: names, tags, IPs, scope.
4. Add a pipeline stage with its own service connection and state key, on the Managed DevOps Pool.
5. Build stages 1 to 4 with their checks.

### 9.11 Use an existing resource group, Key Vault or data store
By default the module creates the resource group, Cosmos DB, Storage, AI Search and Key Vault.
To use one you already have, give its ID (or, for the resource group, its name)
in `existing`, and leave its name out of `names`. Mix and match: any field left null is created.

```hcl
module "foundry" {
  # ...
  names = {
    foundry_account = "aif-ai-intdev-uksouth-001"
    cosmos          = "cosno-ai-intdev-uksouth-001" # created
    storage         = "stchgaiintdevukso01"         # created
    search          = "srch-ai-intdev-uksouth-001"  # created
  }

  existing = {
    resource_group_name = "rg-integrations-dev-uksouth-001"
    key_vault_id        = "/subscriptions/<sub>/resourceGroups/rg-shared/providers/Microsoft.KeyVault/vaults/kv-int-dev-uks-001"
    # cosmos_db_id       = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.DocumentDB/databaseAccounts/<name>"
    # storage_account_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Storage/storageAccounts/<name>"
    # search_service_id  = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Search/searchServices/<name>"
  }
}
```

**What the module does with an existing resource:**

| | Created by the module | Existing |
|---|---|---|
| The resource | Created | Read at plan time. Never changed or deleted |
| Private endpoint | Created in `private_endpoint_subnet_id` | **Not created.** It must already have one that resolves from the agent subnet |
| Diagnostic setting | Created, to `log_analytics_workspace_id` | **Not created.** Its owner's diagnostics stay as they are |
| Roles Foundry needs on it | Assigned | **Assigned** (Section 7). Remove them yourself if you stop using it |

An existing resource group holds the Foundry account, projects, private endpoints and any stores
the module creates. The module doesn't manage the group itself.

**Checks at plan time.** The stores are read with azapi, so the plan fails, with the reason, if an
existing resource doesn't meet these:

| Resource | Must have |
|---|---|
| Cosmos DB | Public network access **disabled**, and **serverless** (provisioned needs 3,000 RU/s per project) |
| Storage | Public network access **disabled**, shared key access **disabled** |
| AI Search | Public network access **disabled**, API keys **disabled** |
| Key Vault | Public network access **disabled**, **Azure RBAC** permission model, **purge protection** on |
Also make sure of these, which the module can't check:
- **Same subscription and region** as the Foundry resource.
- **Its private endpoint resolves** from the agent subnet. Run the stage 1 DNS check against it.
- **The NSG rules allow it.** The agent subnet must reach its private endpoint on 443, which the
  infra subnet rule covers if the endpoint is in that subnet.
- **It isn't used by another Foundry resource's capability hosts.** Each Foundry resource should
  have its own agent data stores.

**Think twice before sharing an existing store with other workloads.** Microsoft's roles are
broad:
- Each project identity gets **Cosmos DB Operator** on the whole account, and **Search Index Data
  Contributor** and **Search Service Contributor** on the whole Search service.
- The Foundry account gets **Key Vault Secrets Officer** on the whole Key Vault, so it can read
  every secret in it.

So an existing Key Vault or store should be one used only for AI, not a general team vault. Get
the DPO's or Security's agreement for anything holding resident data.

**Switching later.** Moving between created and existing after a stage has been applied changes
the stores behind the projects' capability hosts, which are fixed (Section 11). Decide before
stage 1.

---

## 10. Outputs and where they go

| Output | What it is | Used by |
|---|---|---|
| `foundry_account_id` | Account resource ID | Other roots, scripts |
| `foundry_account_name` | Account name | APIM backend config |
| `foundry_endpoint` | Account endpoint URL | APIM models API backend |
| `foundry_principal_id` | Account's managed identity | Granting it access to other resources |
| `private_endpoint_ips` | Map of `cosno`, `st`, `srch`, `kv`, `aif` to private IP | Hub firewall rules and NSGs. Check `aif` matches `foundry_private_endpoint_ip` |
| `foundry_private_endpoint_ips` | The Foundry private endpoint's three static IPs | Hub firewall rules and NSGs |
| `project_principal_ids` | Map of project to identity object ID | APIM identity tfvars (`Models.Invoke`) and scope allowlists |
| `project_ids` | Map of project to resource ID | Agent pipelines, role assignments |
| `project_workspace_ids` | Map of project to workspace GUID | Finding the project's Cosmos DB containers and blob containers |
| `resource_group_id` | Resource group ID | Budgets |
| `data_store_ids` | IDs of `cosmos`, `storage`, `search`, `key_vault` | Alerts, extra roles |
| `application_insights_ids` | **v1.1.0.** Map of use case to Application Insights ID | Alerts, Reader roles for people |
| `application_insights_connection_strings` | **v1.1.0.** Map of use case to connection string. **Sensitive** | Apps that send their own traces |

The root passes the ones it needs through its own `outputs.tf`.

---

## 11. Settings you can't change later

Changing any of these means Terraform destroys and recreates the resource. From v2.0.0 there's no
`prevent_destroy`, so **check every plan for replacements before applying**: a replaced store loses
its data, and a replaced Key Vault can't reuse its name for 90 days. Treat these as decisions made
once, before stage 1.

| Setting | Input | Why |
|---|---|---|
| Account name and subdomain | `names.foundry_account` | The subdomain is part of the account |
| Agent subnet | `agent_subnet_id` | Network injection can't change after creation |
| Region | `location` | |
| Zone redundancy | `zone_redundant` | Cosmos DB zone redundancy is set at creation |
| Store names | `names.*` | Azure resource names can't change |
| A project's stores | (the capability host) | Fixed per project. To change it, delete and recreate the project, losing its agent data |
| Cosmos DB serverless | (not an input) | Serverless to provisioned is one way only |
| Created or existing | `existing.*` | Changing a store moves the projects' capability hosts to different stores, which isn't allowed. Changing the resource group moves everything |

---

## 12. Troubleshooting

| Symptom | Likely cause | What to do |
|---|---|---|
| Stage 1: a private endpoint name resolves to a public IP | The DNS policy hasn't added the record yet, or the zone isn't linked to the hub | Wait for the policy, or check the zone links in Sub-Connectivity-001 |
| Stage 2: the account fails with network or agent provisioning errors | Hub firewall AI rules missing, or the agent subnet isn't delegated | Check the firewall rule collection group and the delegation, then re-run |
| Stage 2: the private endpoint fails on its IP | One of its three IPs is taken or outside the subnet | Check `foundry_private_endpoint_ip` and the next two addresses are free |
| Stage 2: `kv_connection` fails | The Key Vault role hasn't applied yet, or `authType` is wrong | Re-run after the role applies (up to 30 minutes). Confirm `authType` (Section 14) |
| Stage 3: the capability host fails with authorisation errors | Roles not yet applied | Raise `role_propagation_wait` and re-run |
| Stage 3: the capability host fails with DNS or connectivity errors | The agent subnet can't resolve or reach the stores' private endpoints | Check name resolution from the agent subnet to each store's private endpoint, fix DNS, then retry |
| Any stage: `RequestConflict` or "Another operation is in progress" | Two operations ran on the account at once | The azapi resources retry. If an azurerm resource (account, project, deployment) hits it, re-run the pipeline |
| azapi reports an unknown property | azapi's embedded schema is behind the Azure API | Validation is already off where needed. For a new property, set `schema_validation_enabled = false` on that resource, or upgrade azapi within `~> 2.5` |
| A plan wants to replace the Foundry account | A fixed setting changed (Section 11) | **Don't apply.** Revert the change |
| A model deployment fails | Quota, or another deployment running | Check quota. Add one deployment per run |

---

## 13. Versioning and moving the module

Today the module is a folder of its own at `E:\Desktop\Foundry\modules\foundry-platform\v1.1.0`.
No caller uses it yet: copy `Azure-Landing-Zone-IT/Foundry/terraform-module/`, set its azurerm
version to your pin and point `source` at it. A local path works for local plans only: a pipeline checks
out its own repo and won't find the module. Before other teams use it:

1. **Test it.** `terraform test` in the module folder runs the mocked tests
   (`tests/existing.tftest.hcl`). Run them on the azurerm and azapi versions you're pinned to.
2. **Prove it in IT Dev.** Run all four stages and the platform checks from a caller.
3. **Move it** to its own repo in `Azure-Terraform-Modules`, e.g. `foundry_platform`, as with
   the landing zone's `resource_group` and `networking_spoke` modules.
4. **Tag it** `v1.0.0`. Callers pin a tag:
   ```hcl
   source = "git::https://clarionhg.visualstudio.com/Azure-Terraform-Modules/_git/foundry_platform?ref=v1.0.0"
   ```
5. **Version changes:**
   - **Patch:** fixes with no plan change for existing callers.
   - **Minor:** new optional inputs.
   - **Major:** anything that changes or replaces existing resources, renames a resource address,
     or adds a required input.
   For a major change, add `moved` blocks so callers' state follows.
6. **Upgrading a caller:** change the tag, run a plan, and check that it shows no replacement
   before applying.

---

## 14. Still to confirm

These are marked `confirm` in the code. Check each on the first build, at the stage shown.

| Item | Where | When to check |
|---|---|---|
| Key Vault connection `authType = "AccountManagedIdentity"`. Schema validation is off for it | `connections.tf` | Stage 2 |
| `capabilityHostKind = "Agents"` on the project capability host, and the preview API version. Schema validation is off for it | `connections.tf` | Stage 3 |
| The project's `internalId`, read with azapi, matches the prefix of the containers Agent Service creates | `connections.tf` | Stage 4 |
| The `apim-agent-models` connection's category, `authType` and metadata. Create one in the portal, read it back and copy it. If it only offers a key, stop | `connections.tf` | Before setting `apim_connection_models` |
| `severity_threshold = "Medium"` is accepted on the Jailbreak, Indirect Attack and Protected Material filters, which have no severity in Azure. Read the policy back with `az rest` | `models.tf` | Stage 4 |
| The Application Insights connection's category (`AppInsights`), `authType` (`ApiKey`) and credential shape. Create one in the portal, read it back with `az rest` and compare | `use_cases.tf` | Stage 3 |
| Serverless Cosmos DB zone redundancy in UK South, before any Prod use | `variables.tf` | Before Prod |
| Guardrail filter values | `models.tf` | Security |
| ABAC-limited Blob Data Owner on the storage account, instead of one role per container, gives agents the access they need | `projects.tf` | Stage 4 |

---

## 15. How the two versions differ

Both have the same inputs, outputs, build stages, roles and bring-your-own option. A caller can
switch between them by changing `source` and its providers. But their resource
addresses differ, so **pick one before stage 1**: switching after an apply needs `moved` and
`import` work.

| | `archive\foundry-platform-azapi-only` (all azapi) | **`modules\foundry-platform` (this one)** |
|---|---|---|
| Providers | azurerm `>= 4.40, < 4.60`, azapi, time | azurerm `>= 4.55, < 4.60`, azapi, time |
| Account, projects, guardrail, models | azapi | **azurerm** |
| Connections and capability hosts | azapi | **azapi** |
| Retries on Foundry conflicts | All Foundry resources | **Connections and capability hosts** (azurerm handles its own) |
| Project workspace ID | Read from the project | **Read with azapi** |
| Existing-resource checks | All, at plan time | **All, at plan time** |
| Guardrail filters without a severity | No severity sent | `Medium` sent (azurerm requires one, to confirm) |
| Tests | 4 | **6**, passed on azurerm 4.55.0 / 4.56.0 with azapi 2.5.0, and 4.59.0 |

**Moving more to azurerm later.** When the pin can be raised, check the provider changelog and
replace each azapi resource as azurerm gains it, with a `moved` block or an `import` so nothing is
recreated:
- **4.81.0 and later:** Foundry connection resources (`azurerm_cognitive_account_connection_*`),
  so the Key Vault, store and APIM connections can move. Check whether they cover project-level
  connections too.
- **Capability hosts:** no azurerm resource yet. They stay in azapi until there is one.
- **The project `internalId`:** stays an azapi read until `azurerm_cognitive_account_project` exposes it.

---

## Version history

| Version | Date | Changes |
|---|---|---|
| **2.0.1** | 2026-12-03 | **Fixed** the Foundry private endpoint failing at stage 2: Azure needs a static IP for each of its three members, so it now uses `foundry_private_endpoint_ip` and the next two addresses. **Fixed** the Cosmos DB and Storage diagnostic settings showing a change in every plan. **Added** the output `foundry_private_endpoint_ips` |
| **2.0.0** | 2026-12-02 | **Removed** `moved.tf`: callers on v1.0.0 or v1.1.0 must apply v1.2.0 once first. **Removed** `prevent_destroy` from the Foundry account and the data stores (commit `d6dfaa2`), so a change to a fixed setting or a name now destroys and recreates them, with their data. **Breaking** |
| **1.2.0** | 2026-12-02 | **Renamed** resources to the Azure abbreviations their names use (see Resource names), with `moved` blocks, so upgrading plans with no changes. **Added** an upgrade test from v1.1.0. Inputs, outputs and behaviour unchanged |
| **1.1.0** | 2026-12-01 | **Added** Application Insights per use case (`application_insights`) and each project's connection to it (`projects[*].application_insights`). **Added** extra roles on a single project (`projects[*].role_assignments`). **Added** the outputs `application_insights_ids` and `application_insights_connection_strings`. **Fixed** projects with an empty `description` failing to create (azurerm rejects an empty string). Examples: `subscription_id` is optional, falling back to `ARM_SUBSCRIPTION_ID`. No changes for existing callers |
| **1.0.0** | 2026-12-01 | First version: azurerm for the account, projects, guardrail and models; azapi for connections and capability hosts; bring-your-own resource group, Key Vault and stores; examples for a new subscription and an existing landing zone |
