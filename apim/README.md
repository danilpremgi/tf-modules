# apim v1.0.0

Builds **one private Azure API Management (APIM) instance**, ready to sit in front of Microsoft Foundry
as the AI gateway. It's been deployed in a sandbox, where apps and Foundry agents
called models through it.

## 1. What it builds

| Builds | Doesn't build |
|---|---|
| The APIM instance, only reachable from your network | The VNet, subnet, NSG, routes or DNS |
| Its identity, which Foundry trusts instead of keys | Foundry's roles for APIM: the Foundry module does that |
| Logs to your Log Analytics workspace | The workspace |
| Application Insights and the logger the AI APIs need | The AI APIs, their access rules and limits |
| Your own hostname, if you set `custom_domain` | Its certificate |

The AI APIs are separate so that changing one can't affect the instance, or another team's APIs.

## 2. Before you start

**A subnet for APIM**, in the same subscription and region, with no delegation. `/27` leaves room to
grow. It needs an NSG that allows at least:

| Direction | From | To | Port | Why |
|---|---|---|---|---|
| In | `ApiManagement` | VNet | 3443 | Azure manages APIM |
| In | `AzureLoadBalancer` | VNet | 6390 | Health checks |
| In | Your apps and the Foundry agent subnet | APIM subnet | 443 | Calls to the APIs |
| Out | VNet | `Storage`, `AzureKeyVault` | 443 | APIM needs these to run |
| Out | VNet | `Sql` | 1433 | APIM needs this to run |
| Out | VNet | `AzureMonitor` | 1886, 443 | Logs and metrics |
| Out | APIM subnet | Foundry's **three** private IPs | 443 | Calls to Foundry |

If traffic leaves through a firewall, the route table must send the `ApiManagement` service tag
straight to `Internet`.

**Time:** creating APIM takes 30 minutes to over an hour. Check the pipeline's time limit.

## 3. Use it

Copy `examples/existing-network`, which looks up your network and logging by name. The module call is:

```hcl
module "apim" {
  source = "git::https://github.com/danilpremgi/tf-modules.git//apim?ref=apim-v1.0.0"

  name                       = "apim-contoso-dev-uks-001"
  resource_group_name        = "rg-apim-dev-uksouth-001"
  application_insights_name  = "appi-apim-dev-ukso-001"
  publisher_name             = "Contoso"
  publisher_email            = "<APIM owner's mailbox>"
  subnet_id                  = data.azurerm_subnet.snet_apim.id
  log_analytics_workspace_id = data.azurerm_log_analytics_workspace.log.id
  tags                       = var.tags
}
```

## 4. Settings

| Setting | Default | What it does |
|---|---|---|
| `name` | required | APIM's name. Unique across Azure, and can't be changed later |
| `resource_group_name` | required | Its resource group |
| `create_resource_group` | `true` | `false` uses a resource group that already exists |
| `location` | `uksouth` | Region |
| `sku_name` | `Developer_1` | `Developer_1` has no SLA. Use `Premium_1` or more in Prod |
| `publisher_name`, `publisher_email` | required | Who runs it, and where its notifications go |
| `subnet_id` | required | APIM's subnet |
| `log_analytics_workspace_id` | required | Where its logs go |
| `application_insights_name` | required | Name for its Application Insights |
| `custom_domain` | `null` | Your own hostname, with its certificate in Key Vault |
| `tags` | required | Set when resources are created. APIM's own tags aren't updated afterwards |

**Your own hostname:** the Key Vault must use Azure RBAC, and allow trusted Microsoft services if its
public access is off. The pipeline needs permission to assign roles on it.

## 5. Make its name resolve

APIM only answers to its hostname, not its IP. Add a DNS record for the `hostname` output that points to
`private_ip_addresses`. In a sandbox, set `create_private_dns = true` in the example.

## 6. Connect Foundry

| This module's output | Where it goes |
|---|---|
| `principal_id` | The Foundry module's `apim_principal_id`, so APIM can call Foundry |
| `hostname` | The Foundry module's `ai_hostname`, so agents can call models through APIM |
| `logger_id` | The AI APIs' `apim_logger_id` |

Order: this module, then Foundry with `apim_principal_id`, then the AI APIs, then Foundry's connection
to APIM (`ai_hostname` and `apim_connection_models`).

## 7. Files

| File | What it does |
|---|---|
| `main.tf` | APIM, its logging and its optional hostname |
| `variables.tf` | The settings you can pass in |
| `outputs.tf` | Values other code needs |
| `versions.tf` | Terraform and provider versions |
| `tests/` | Tests that need no Azure access: run `terraform test` |
| `examples/existing-network/` | A deployment into a network you already have |
