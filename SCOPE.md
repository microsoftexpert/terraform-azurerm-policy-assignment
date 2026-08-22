# SCOPE — terraform-azurerm-policy-assignment

## Design intent
Manages an Azure resource group policy assignment: it binds a policy definition or initiative to a resource
group scope and controls whether the effect is enforced. The single resource
`azurerm_resource_group_policy_assignment` is named `this`. Secure by default: the empty call enforces the
policy (`enforce = true`) rather than assigning it silently, and each relaxation is an explicit caller opt-in.
This is a standalone primitive; cross-cutting concerns (the definition/initiative, the remediation identity's
role grants, diagnostics) are composed from sibling modules and consumed by `id`.

## In scope
- `azurerm_resource_group_policy_assignment` — a single resource named `this`.

## Out of scope / consumed by id
- The policy definition or initiative being assigned — owned by `terraform-azurerm-policy-definition` /
  `terraform-azurerm-policy-set-definition`; consumed here only by `policy_definition_id`.
- Role grants for the assignment's managed identity (needed for `deployIfNotExists` / `modify` effects) —
  owned by `terraform-azurerm-role-assignments`; this module emits `identity_principal_id` for that grant.
- Assignments at other scopes — the subscription, management-group, and single-resource scope variants are
  separate provider resources (`azurerm_subscription_policy_assignment`,
  `azurerm_management_group_policy_assignment`, `azurerm_resource_policy_assignment`) and belong to their own
  sibling modules; a single module cannot span scope resource types.

## Consumes
| Input | Type | Source module |
|---|---|---|
| `resource_group_id` | `string` | `terraform-azurerm-resource-group` (`id`) |
| `policy_definition_id` | `string` | `terraform-azurerm-policy-definition` / `terraform-azurerm-policy-set-definition` (`id`) |
| `identity.identity_ids` | `list(string)` | `terraform-azurerm-user-assigned-identity` (`id`) |

## 🔑 Required Azure RBAC Roles / Permissions
- **Resource Policy Contributor** at the target resource group (or a custom role with
  `Microsoft.Authorization/policyAssignments/write`) to create the assignment.
- **User Access Administrator** (or Owner) at the scope when the assignment creates a managed identity, so the
  deployment can grant that identity the roles it needs. The identity itself then needs the roles required to
  perform the remediation (`deployIfNotExists` / `modify`) at the target scope — granted least-privilege via
  the role-assignments module.

## Azure Prerequisites
- The `Microsoft.Authorization` resource provider registered on the target subscription (registered by
  default).
- The target resource group already exists (created by `terraform-azurerm-resource-group`); its `id` is an
  input.
- The policy definition or initiative already exists; its `id` is an input.
- When an `identity` is supplied, a `location` is required (the identity is a regional resource).
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription; the module
  declares none of these.

## Emits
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

> No plaintext secret is emitted; any unavoidable secret output is marked `sensitive = true`.

## Provider gotchas
- `name`, `resource_group_id`, and `policy_definition_id` are force-new — changing any of them replaces the
  assignment. `name` cannot exceed 64 characters.
- `location` is force-new; moving the assignment (and its identity) to a different region replaces it.
- `location` is **required whenever an `identity` block is set** — the managed identity is a regional
  resource. Omitting it while setting an identity is rejected.
- An `identity` is required for definitions whose effect is `deployIfNotExists` or `modify`; without it the
  remediation cannot run. `identity.type` is one of `SystemAssigned` or `UserAssigned`.
- `enforce = false` still evaluates compliance but does not apply the effect (a "do not enforce" mode); it is
  not the same as removing the assignment.
- `metadata` and `parameters` are JSON-encoded strings — pass `jsonencode(...)` output, and each parameter key
  must match one declared by the assigned definition/initiative.
- This resource does **not** support `tags`; the module omits the `tags` variable (see the README's
  Architecture Notes).
- The provider will not initialize without a caller-side `features {}` block; that belongs to the root module,
  not here.

## Design decisions
- Per this module suite's single-primary-resource convention, the resource is named `this`; the resource-group
  scope is chosen as the most common leaf scope, and the subscription / management-group / single-resource
  scope variants are separate resources handled by sibling modules.
- Per this suite's secure-by-default convention, the empty call enforces the policy (`enforce = true`) and
  prefers a managed identity over embedded credentials; each relaxation (do-not-enforce mode, scope
  exclusions, effect overrides) is an explicit caller opt-in.
- Per this suite's stable-key convention, `non_compliance_messages` is a keyed map so adding or removing one
  message never re-indexes the rest.
- These are this module suite's conventions; all argument facts are confirmed against the live provider
  schema.
