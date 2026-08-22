# ☁️ Azure **Policy Assignment** Terraform Module

> Bind an Azure Policy definition or initiative to a resource group, control whether its effect is enforced, and wire a managed identity for remediation — on `hashicorp/azurerm ~> 4.0`.

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.12.0-7B42BC?logo=terraform&logoColor=white)](https://developer.hashicorp.com/terraform)
[![azurerm](https://img.shields.io/badge/azurerm-~%3E4.0-0078D4?logo=microsoftazure&logoColor=white)](https://registry.terraform.io/providers/hashicorp/azurerm/latest)
[![module](https://img.shields.io/badge/module-v1.0.0-1F6FEB)](#)
[![type](https://img.shields.io/badge/type-standalone-8957E5)](#)
[![resources](https://img.shields.io/badge/resources-1-2E7D32)](#)

## 🧩 Overview

- 📌 Creates one **`azurerm_resource_group_policy_assignment`** — assigns a policy definition or initiative (`policy_definition_id`) at a resource group scope (`resource_group_id`).
- 🛡️ Enforces the policy by default (`enforce = true`) so effects such as `deny`, `deployIfNotExists`, and `modify` actually apply — not just audit silently.
- 🤖 Wires an optional managed **`identity`** (with the required `location`) for `deployIfNotExists` / `modify` remediation, and emits `identity_principal_id` so a sibling module can grant it least-privilege roles.
- 🎛️ Supports `parameters` and `metadata` (JSON), `not_scopes` exclusions, `non_compliance_message` text, effect `overrides`, and `resource_selectors` for staged rollout.

> 💡 **Why it matters:** an assignment is where a policy stops being a document and starts governing resources. Enforcing by default, scoping tightly, and giving remediation its own identity is the difference between a policy that is written down and a policy that is actually applied — the core of a defensible governance posture in a regulated environment.

## ❤️ Support this project

If these Terraform modules have been helpful to you or your organization, I'd appreciate your support in any of the following ways:

- ⭐ **Star this repository** to help others discover this Terraform module.
- 🤝 **Connect with me on LinkedIn:** [linkedin.com/in/microsoftexpert](https://www.linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee:** [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

Whether it's a star, a professional connection, or a coffee, every gesture helps keep these modules actively maintained and continually improving. Thank you for being part of the community!

## 🗺️ Where this fits in the family

```mermaid
flowchart TD
  CALLER["Caller / composition"]
  RG["Target resource group (id)"]
  PD["terraform-azurerm-policy-definition"]
  PSD["terraform-azurerm-policy-set-definition"]
  PA["terraform-azurerm-policy-assignment"]
  ARGPA["azurerm_resource_group_policy_assignment.this"]
  RA["terraform-azurerm-role-assignments"]
  SUBPA["terraform-azurerm-subscription-policy-assignment (sibling scope)"]
  MGPA["terraform-azurerm-management-group-policy-assignment (sibling scope)"]

  CALLER -->|"name, enforce"| PA
  RG -->|"resource_group_id"| PA
  PD -->|"policy_definition_id"| PA
  PSD -->|"policy_definition_id (initiative)"| PA
  PA --> ARGPA
  PA -->|"identity_principal_id (remediation)"| RA
  PA -.->|"other scopes"| SUBPA
  PA -.->|"other scopes"| MGPA

  classDef this fill:#0078D4,color:#ffffff,stroke:#004578,stroke-width:2px;
  classDef key fill:#004578,color:#ffffff,stroke:#004578;
  class PA this;
  class ARGPA key;
```

## 🧬 What this module builds

```mermaid
flowchart LR
  I1["name (required)"]
  I2["resource_group_id (required)"]
  I3["policy_definition_id (required)"]
  I4["enforce (default true)"]
  I5["identity + location (remediation)"]
  I6["parameters / metadata (JSON)"]
  I7["not_scopes / overrides / resource_selectors"]
  I8["non_compliance_messages (map)"]

  PA["azurerm_resource_group_policy_assignment.this"]

  SUB["azurerm_subscription_policy_assignment (sibling resource)"]
  MG["azurerm_management_group_policy_assignment (sibling resource)"]
  RES["azurerm_resource_policy_assignment (sibling resource)"]

  O1["id"]
  O2["name"]
  O3["identity_principal_id"]
  O4["identity_tenant_id"]

  I1 --> PA
  I2 --> PA
  I3 --> PA
  I4 --> PA
  I5 --> PA
  I6 --> PA
  I7 --> PA
  I8 --> PA
  PA --> O1
  PA --> O2
  PA --> O3
  PA --> O4
  PA -.->|"other scopes"| SUB
  PA -.->|"other scopes"| MG
  PA -.->|"other scopes"| RES

  classDef this fill:#0078D4,color:#ffffff,stroke:#004578,stroke-width:2px;
  classDef key fill:#004578,color:#ffffff,stroke:#004578;
  class PA this;
  class SUB key;
  class MG key;
  class RES key;
```

**Resource inventory**

| Resource | Cardinality | Role |
|---|---|---|
| `azurerm_resource_group_policy_assignment.this` | 1 (keystone) | The policy/initiative assignment at a resource group scope. |

> ℹ️ Azure exposes a **separate** assignment resource per scope. This module owns the resource group scope; the subscription, management group, and single-resource scopes are their own resources (`azurerm_subscription_policy_assignment`, `azurerm_management_group_policy_assignment`, `azurerm_resource_policy_assignment`) and belong to sibling modules — a single module cannot `for_each` across resource types.

## ✅ Provider / Versions

| Requirement | Value |
|---|---|
| Terraform | `>= 1.12.0` |
| Provider | `hashicorp/azurerm` `~> 4.0` |
| Provider block | **None in this module** — the caller configures `provider "azurerm" { features {} }`, auth, and subscription. |

**Schema notes that bite**

- Assignment resources are **per-scope**: `azurerm_resource_group_policy_assignment` targets a resource group only. Assigning at a subscription or management group is a different resource entirely.
- `name`, `resource_group_id`, and `policy_definition_id` are **force-new** — changing any of them replaces the assignment. `name` cannot exceed 64 characters.
- `location` is **force-new**, and it is **required whenever `identity` is set** because the managed identity is a regional resource. Setting an identity without a location is rejected.
- `enforce = true` (the default) applies the effect; `enforce = false` is a "do not enforce" mode that still evaluates compliance but does not apply the effect — it is not the same as deleting the assignment.
- An `identity` is **required** for `deployIfNotExists` / `modify` effects; audit and deny effects need none. `identity.type` is `SystemAssigned` or `UserAssigned`.
- `parameters` and `metadata` are **JSON-encoded strings** — pass `jsonencode(...)`; keys in `parameters` must match those declared by the assigned definition or initiative.
- This resource does **not** support `tags` — the module omits the `tags` variable (see Architecture Notes).

## 🔑 Required Azure RBAC Roles / Permissions

- **Resource Policy Contributor** at the target resource group (or a custom role with `Microsoft.Authorization/policyAssignments/write`) to create the assignment.
- **User Access Administrator** or **Owner** at the scope when the assignment creates a managed identity, so the deployment can grant that identity roles. The identity then needs the roles required to remediate (`deployIfNotExists` / `modify`) at the target scope — granted least-privilege via `terraform-azurerm-role-assignments`.

## Azure Prerequisites

- The `Microsoft.Authorization` resource provider registered on the subscription (registered by default).
- The target resource group already exists (its `id` is an input).
- The policy definition or initiative already exists (its `id` is an input).
- When an `identity` is supplied, a `location` is required.
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription; the module declares none of these.

## 📁 Module Structure

```text
terraform-azurerm-policy-assignment/
├── providers.tf     # required_version + azurerm ~> 4.0; no provider block
├── variables.tf     # name, resource_group_id, policy_definition_id, effect + identity + selectors, timeouts
├── main.tf          # azurerm_resource_group_policy_assignment.this
├── outputs.tf       # id, name, identity_principal_id, identity_tenant_id
├── README.md        # this document
├── SCOPE.md         # cross-module contract
├── LICENSE          # MIT
└── .gitignore       # canonical Terraform ignore set
```

## ⚙️ Quick Start

```hcl
provider "azurerm" {
  features {}
}

module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "require-tag-costcenter"
  resource_group_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-prod-eastus2"
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/1e30110a-5ceb-460c-a204-c1c3969c6d62"
  display_name         = "Require a costCenter tag"
}
```

> ℹ️ Pin the module by immutable tag (`?ref=v1.0.0`), never a branch. The caller owns the provider, auth, and the mandatory `features {}` block.

## 🔌 Cross-Module Contract

**Consumes**

| Input | Type | From |
|---|---|---|
| `resource_group_id` | `string` | `terraform-azurerm-resource-group` (`id`) |
| `policy_definition_id` | `string` | `terraform-azurerm-policy-definition` / `terraform-azurerm-policy-set-definition` (`id`) |
| `identity.identity_ids` | `list(string)` | `terraform-azurerm-user-assigned-identity` (`id`) |

**Emits**

| Output | Description | Consumed by |
|---|---|---|
| `id` | Policy assignment Resource ID | exemptions, diagnostics, state references |
| `name` | Policy assignment name | tagging / diagnostics conventions |
| `identity_principal_id` | Managed-identity principal ID (null without identity) | `terraform-azurerm-role-assignments` (`principal_id`) |
| `identity_tenant_id` | Managed-identity tenant ID (null without identity) | cross-tenant diagnostics |

## 📚 Example Library

<details><summary><strong>1 · Minimal (audit/deny definition, enforced)</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "audit-locations"
  resource_group_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-prod-eastus2"
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"
}
```

> 🔒 `enforce` defaults to `true`, so the effect applies from the first plan — no separate "turn it on" step.
</details>

<details><summary><strong>2 · Deny with parameters</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "allowed-locations"
  display_name         = "Allowed locations (US only)"
  resource_group_id    = var.rg_id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"

  parameters = jsonencode({
    listOfAllowedLocations = { value = ["eastus", "eastus2", "centralus", "westus2"] }
  })
}
```

> ℹ️ `parameters` is a JSON-encoded string; each key must match a parameter declared by the definition.
</details>

<details><summary><strong>3 · deployIfNotExists with a system-assigned identity</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "deploy-diag-settings"
  resource_group_id    = var.rg_id
  policy_definition_id = var.dine_definition_id

  location = "eastus2"
  identity = {
    type = "SystemAssigned"
  }
}
```

> ⚠️ `deployIfNotExists` / `modify` effects need an identity, and `location` is mandatory when an identity is set. Grant the emitted `identity_principal_id` the roles it needs to remediate.
</details>

<details><summary><strong>4 · modify effect with a user-assigned identity</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "modify-add-tag"
  resource_group_id    = var.rg_id
  policy_definition_id = var.modify_definition_id

  location = "centralus"
  identity = {
    type         = "UserAssigned"
    identity_ids = [var.user_assigned_identity_id]
  }
}
```

> 🔒 `identity_ids` is required when `type = "UserAssigned"`. A dedicated identity keeps remediation permissions auditable and separate from the deployer.
</details>

<details><summary><strong>5 · Assign an initiative (policy set)</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "baseline-initiative"
  display_name         = "Security baseline initiative"
  resource_group_id    = var.rg_id
  policy_definition_id = var.initiative_id # a policy_set_definition id

  parameters = jsonencode({
    effect = { value = "Audit" }
  })
}
```
</details>

<details><summary><strong>6 · not_scopes exclusions</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "enforce-with-exception"
  resource_group_id    = var.rg_id
  policy_definition_id = var.definition_id

  not_scopes = [
    "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-prod-eastus2/providers/Microsoft.Storage/storageAccounts/legacyaudit",
  ]
}
```

> 🔒 Keep exclusions explicit and minimal; each entry is a documented carve-out from the policy.
</details>

<details><summary><strong>7 · Non-compliance messages</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "tag-policy"
  resource_group_id    = var.rg_id
  policy_definition_id = var.definition_id

  non_compliance_messages = {
    "default" = {
      content = "Resources in this group must carry a costCenter tag. Add one and re-deploy."
    }
  }
}
```

> ℹ️ Keyed as a map so adding or removing a message never re-indexes the rest.
</details>

<details><summary><strong>8 · Per-definition non-compliance message (inside an initiative)</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "initiative-with-messages"
  resource_group_id    = var.rg_id
  policy_definition_id = var.initiative_id

  non_compliance_messages = {
    "tls" = {
      content                        = "TLS must be 1.2 or higher."
      policy_definition_reference_id = "minimumTlsVersion"
    }
  }
}
```
</details>

<details><summary><strong>9 · Effect override</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "override-to-audit"
  resource_group_id    = var.rg_id
  policy_definition_id = var.definition_id

  overrides = [{
    value = "Audit"
    selectors = [{
      kind = "policyDefinitionReferenceId"
      in   = ["requireHttps"]
    }]
  }]
}
```

> ⚠️ Overrides are evaluated in order; the first match wins. Use them to soften a single definition inside an initiative without editing the definition.
</details>

<details><summary><strong>10 · Resource selectors (staged rollout by region)</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "staged-eastus2"
  resource_group_id    = var.rg_id
  policy_definition_id = var.definition_id

  resource_selectors = [{
    name = "eastus2-first"
    selectors = [{
      kind = "resourceLocation"
      in   = ["eastus2"]
    }]
  }]
}
```

> ℹ️ Selectors let you evaluate the policy against a subset first, then widen once it is proven.
</details>

<details><summary><strong>11 · Do-not-enforce mode (compliance-only)</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "measure-first"
  resource_group_id    = var.rg_id
  policy_definition_id = var.definition_id
  enforce              = false
}
```

> ⚠️ `enforce = false` still reports compliance but does not apply the effect. This is the deliberate opt-out from the enforced default — use it to measure impact before enforcing.
</details>

<details><summary><strong>12 · Metadata and custom timeouts</strong></summary>

```hcl
module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "documented-assignment"
  resource_group_id    = var.rg_id
  policy_definition_id = var.definition_id

  metadata = jsonencode({
    category   = "Security"
    assignedBy = "Platform Team"
  })
  timeouts = { create = "30m", delete = "30m" }
}
```
</details>

<details><summary><strong>13 · <code>for_each</code> — a catalog of assignments</strong></summary>

```hcl
locals {
  assignments = {
    "allowed-locations" = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"
    "require-tag"       = "/providers/Microsoft.Authorization/policyDefinitions/1e30110a-5ceb-460c-a204-c1c3969c6d62"
  }
}

module "policy_assignment" {
  source   = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"
  for_each = local.assignments

  name                 = each.key
  resource_group_id    = var.rg_id
  policy_definition_id = each.value
}
```

> 🔒 One module instance per assignment keeps each governance control independently reviewable and revertible.
</details>

<details><summary><strong>14 · 🏗️ End-to-end composition</strong></summary>

A resource group, a custom `deployIfNotExists` policy definition, its enforced assignment with a system-assigned identity, and the least-privilege role grant that lets the identity remediate.

```hcl
provider "azurerm" {
  features {}
}

module "rg" {
  source   = "git::https://github.com/microsoftexpert/terraform-azurerm-resource-group.git?ref=v1.0.0"
  name     = "rg-governance-prod-eastus2"
  location = "eastus2"
}

module "definition" {
  source       = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-definition.git?ref=v1.0.0"
  name         = "deploy-storage-diagnostics"
  display_name = "Deploy diagnostics for storage accounts"
  policy_type  = "Custom"
  mode         = "Indexed"
  # policy_rule / parameters omitted for brevity
}

module "policy_assignment" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-policy-assignment.git?ref=v1.0.0"

  name                 = "deploy-storage-diagnostics"
  resource_group_id    = module.rg.id
  policy_definition_id = module.definition.id

  location = module.rg.location
  identity = {
    type = "SystemAssigned"
  }

  non_compliance_messages = {
    "default" = { content = "Storage accounts must emit diagnostics; remediation will deploy them." }
  }
}

# Grant the assignment's identity the roles it needs to remediate, at the group scope.
module "remediation_grant" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-role-assignments.git?ref=v1.0.0"
  scope  = module.rg.id

  role_assignments = {
    "diag-contributor" = {
      role_definition_name = "Contributor"
      principal_id         = module.policy_assignment.identity_principal_id
    }
  }
}
```

> 💡 The definition, the enforced assignment, and the identity's role grant are wired by output → input, so the whole control is created in dependency order and torn down cleanly.
</details>

## 📥 Inputs

**Identity & target** — `name` (required), `resource_group_id` (required), `policy_definition_id` (required).
**Effect & documentation** — `enforce` (default `true`), `display_name`, `description`, `metadata`, `parameters`.
**Scoping & shaping** — `not_scopes`, `identity` (+ `location`), `non_compliance_messages`, `overrides`, `resource_selectors`.
**Tail** — `timeouts` (no `tags`; this resource does not support tags).

<details><summary><strong>Full variable schemas</strong></summary>

```hcl
variable "name"                 { type = string } # force-new, <= 64 chars
variable "resource_group_id"    { type = string } # force-new
variable "policy_definition_id" { type = string } # force-new

variable "display_name" { type = string, default = null }
variable "description"  { type = string, default = null }
variable "enforce"      { type = bool,   default = true } # false = do-not-enforce mode
variable "location"     { type = string, default = null } # force-new; required when identity is set
variable "metadata"     { type = string, default = null } # jsonencode(...)
variable "parameters"   { type = string, default = null } # jsonencode(...)
variable "not_scopes"   { type = list(string), default = [] }

variable "identity" {
  type = object({
    type         = string           # "SystemAssigned" | "UserAssigned"
    identity_ids = optional(list(string))
  })
  default = null
}

variable "non_compliance_messages" {
  type = map(object({
    content                        = string
    policy_definition_reference_id = optional(string)
  }))
  default = {}
}

variable "overrides" {
  type = list(object({
    value = string
    selectors = optional(list(object({
      kind   = optional(string)
      in     = optional(list(string))
      not_in = optional(list(string))
    })), [])
  }))
  default = []
}

variable "resource_selectors" {
  type = list(object({
    name = optional(string)
    selectors = list(object({
      kind   = string
      in     = optional(list(string))
      not_in = optional(list(string))
    }))
  }))
  default = []
}

variable "timeouts" {
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null
}
```

> ℹ️ No `tags` variable — `azurerm_resource_group_policy_assignment` does not support tags.
</details>

## 🧾 Outputs

| Output | Description | Kind |
|---|---|---|
| `id` |  | Passthrough |
| `name` | The assignment's name | Passthrough |
| `resource_group_id` | The resource group the policy is assigned at | Passthrough |
| `subscription_id` | The subscription GUID parsed out of the assignment scope | Derived |
| `resource_group_name` | The resource group name parsed out of the assignment scope | Derived |
| `assignment_scope_is_a_resource_group` |  | Constant |
| `policy_definition_id` | The policy definition or initiative this assignment applies | Passthrough |
| `policy_definition_name` | The definition or initiative name, parsed off the end of `policy_definition_id` | Derived |
| `assigns_initiative` |  | Derived |
| `policy_definition_is_built_in` | Whether the assigned definition is a built-in (its ID carries no scope prefix and starts straight at /providers/) rather than one authored in this tenant | Passthrough |
| `the_effect_comes_from_the_definition_not_from_this_module` |  | Constant |
| `enforce` | Whether the effect is applied | Passthrough |
| `enforcement_mode` | The service-side enforcementMode this boolean maps to: "Default" when enforced, "DoNotEnforce" when not | Derived |
| `evaluated_but_not_enforced` |  | Derived |
| `identity_principal_id` |  | Derived |
| `identity_tenant_id` | The tenant ID of the assignment's managed identity, or null when no identity is configured | Derived |
| `has_identity` | Whether an identity is configured at all | Derived |
| `identity_type` | "SystemAssigned", "UserAssigned", or null when no identity is configured | Derived |
| `uses_user_assigned_identity` | Whether remediation runs as a caller-owned user-assigned identity rather than one whose lifecycle is tied to this assignment | Derived |
| `identity_ids` | The user-assigned identity Resource IDs attached to the assignment | Derived |
| `location` | The region the assignment and its identity live in, normalised by the provider to lowercase with spaces removed | Passthrough |
| `identity_requires_location_and_the_provider_checks_it_at_apply` |  | Constant |
| `not_scopes` | Scopes excluded from the assignment | Passthrough |
| `excluded_scope_count` | How many carve-outs this assignment carries | Passthrough |
| `has_exclusions` | Whether anything is excluded from this assignment | Passthrough |
| `not_scopes_outside_assignment_scope` |  | Derived |
| `non_compliance_message_count` | How many non-compliance messages are configured | Passthrough |
| `has_non_compliance_messages` | Whether a non-compliant resource is told WHY | Passthrough |
| `non_compliance_messages_targeting_one_definition` | The message keys that carry a `policy_definition_reference_id`, i.e | Derived |
| `non_compliance_messages_are_only_shown_for_resource_manager_mode_definitions` |  | Constant |
| `override_count` | How many effect overrides are in force | Passthrough |
| `has_overrides` | Whether the definition's own effect is being replaced for some subset of resources | Passthrough |
| `override_effect_values` | The effect values this assignment overrides to, in evaluation order | Derived |
| `overrides_are_always_policy_effect_kind` |  | Constant |
| `resource_selector_count` | How many resource selectors narrow evaluation | Passthrough |
| `has_resource_selectors` |  | Passthrough |
| `resource_selector_names` | The names given to the resource selectors, in order | Derived |
| `parameter_names` |  | Derived |
| `has_parameters` | Whether any parameter values were supplied | Derived |
| `parameters_are_stored_unencrypted_and_are_not_a_place_for_secrets` |  | Constant |
| `metadata_keys_the_provider_ignores` |  | Derived |
| `metadata_sets_a_diff_suppressed_key` | Whether this assignment's `metadata` sets one of the five keys the provider suppresses diffs on | Passthrough |
| `metadata_category` | The `category` from `metadata`, or null when unset | Derived |

## 🧠 Architecture Notes

- **Per-scope resource, resource group chosen.** Azure has a distinct assignment resource for each scope. This module owns `azurerm_resource_group_policy_assignment` — the most common leaf scope. Subscription, management group, and single-resource assignments are separate resources in sibling modules; one module cannot `for_each` across resource types, so the scope is a deliberate module boundary rather than a variable.
- **Force-new fields.** `name`, `resource_group_id`, `policy_definition_id`, and `location` all force replacement. Re-pointing an assignment at a different definition or scope destroys and recreates it — expected, but plan carefully in production.
- **Identity and location are coupled.** A managed identity is a regional resource, so `location` is required whenever `identity` is set. The module leaves both null by default (correct for audit/deny), and expects both together for `deployIfNotExists` / `modify`.
- **Remediation is a two-step grant.** The identity created here has no permissions until a role assignment grants them. The module emits `identity_principal_id` precisely so a sibling role-assignments module can grant least-privilege roles at the target scope.
- **Enforced by default.** `enforce = true` means the effect applies immediately; the `enforce = false` do-not-enforce mode is the explicit opt-out for measuring impact first.
- **JSON string inputs.** `parameters` and `metadata` are JSON-encoded strings — build them with `jsonencode(...)`; malformed JSON or a parameter key the definition does not declare surfaces only at plan/apply.
- **No tags.** `azurerm_resource_group_policy_assignment` has no `tags` attribute, so the universal tail is `timeouts` only — the `tags` variable is deliberately omitted.
- **`features {}` dependence.** No `provider {}` block here; the caller configures `provider "azurerm" { features {} }`.

## 🧱 Design Principles

| Concern | Secure default (empty call) | Opt-out / opt-in |
|---|---|---|
| Policy enforcement | `enforce = true` (effect applies) | Set `enforce = false` (do-not-enforce / measure-only) |
| Credentials for remediation | Prefer a managed `identity` over embedded credentials | Set `identity` only when the effect requires it |
| Scope exclusions | `not_scopes = []` (nothing excluded) | Add explicit, documented `not_scopes` entries |
| Effect overrides | `overrides = []` (definition effect as authored) | Add `overrides` to soften a single definition |
| Rollout breadth | `resource_selectors = []` (all in-scope resources) | Add `resource_selectors` to stage the rollout |

## 🚀 Runbook

```powershell
cd terraform-azurerm-policy-assignment
terraform init -backend=false
terraform validate
terraform fmt -check
Remove-Item -Recurse -Force .terraform -ErrorAction SilentlyContinue
```

> Pin the module by tag (`?ref=v1.0.0`), never a branch. Plan-only during authoring; a human runs `plan`/`apply` from CI.

## 🧪 Testing

The offline proof gate — `terraform init -backend=false`, `terraform validate`, `terraform fmt -check` — proves the configuration is type-correct against the pinned `azurerm ~> 4.0` schema and canonically formatted, with no cloud calls. The `object()` schemas catch a mistyped `identity.type` (via the `validation` block), a wrong-shaped `overrides`/`resource_selectors` entry, or a missing required field at parse time. What it does not exercise: whether the deploying identity holds `Microsoft.Authorization/policyAssignments/write` at the scope, whether the `policy_definition_id` exists, whether `parameters` keys match the definition, and whether the remediation identity has the roles it needs — those surface only under `terraform plan` / apply against real credentials from CI.

## 💬 Example Output

```console
$ terraform output
id                    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-governance-prod-eastus2/providers/Microsoft.Authorization/policyAssignments/deploy-storage-diagnostics"
name                  = "deploy-storage-diagnostics"
identity_principal_id = "6f9b8c1a-2d3e-4f5a-8b7c-0d1e2f3a4b5c"
identity_tenant_id    = "72f988bf-86f1-41af-91ab-2d7cd011db47"
```

## 🔍 Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `AuthorizationFailed` on create | Identity lacks `Microsoft.Authorization/policyAssignments/write` | Grant Resource Policy Contributor at the resource group. |
| `The location property is required` | `identity` set without `location` | Set `location` whenever an `identity` is configured. |
| Remediation never runs | No identity, or the identity lacks roles | Set `identity`, then grant `identity_principal_id` the required roles at the scope. |
| Effect not applied, only compliance shown | `enforce = false` | Set `enforce = true` to apply the effect. |
| `InvalidPolicyParameters` / parameter errors | `parameters` key not declared by the definition, or invalid JSON | Match keys to the definition; build with `jsonencode(...)`. |
| Plan wants to replace the assignment | `name`, `resource_group_id`, `policy_definition_id`, or `location` changed | These are force-new; revert or accept replacement. |
| Assignment at the wrong scope level | Resource-group resource used for a subscription/MG scope | Use the sibling module for that scope (separate resource type). |

## 🔗 Related Docs

- Provider resource: [`azurerm_resource_group_policy_assignment`](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/resource_group_policy_assignment)
- Sibling scope resources: [`azurerm_subscription_policy_assignment`](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subscription_policy_assignment), [`azurerm_management_group_policy_assignment`](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/management_group_policy_assignment), [`azurerm_resource_policy_assignment`](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/resource_policy_assignment)
- Assignment structure (overrides & resource selectors): [Azure Policy assignment structure](https://learn.microsoft.com/en-us/azure/governance/policy/concepts/assignment-structure)
- Sibling modules: `terraform-azurerm-policy-definition`, `terraform-azurerm-policy-set-definition`, `terraform-azurerm-role-assignments`, `terraform-azurerm-user-assigned-identity`, `terraform-azurerm-resource-group`
- This module's cross-module contract: [`SCOPE.md`](./SCOPE.md)

---
> 💙 *"Infrastructure as Code should be standardized, consistent, and secure."*
