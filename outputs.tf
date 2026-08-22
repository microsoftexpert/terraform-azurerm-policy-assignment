# ---------------------------------------------------------------------------------------------------------------------
# Identity
# ---------------------------------------------------------------------------------------------------------------------

output "id" {
  description = <<-EOT
    The Azure Resource ID of the policy assignment. Emitted first.

    Feed this to a policy EXEMPTION's or a policy REMEDIATION's `policy_assignment_id`. Note that every force-new
    field on this module -- name, resource_group_id, policy_definition_id and location -- produces a NEW ID, which
    silently orphans anything pointing at the old one.
  EOT
  value       = azurerm_resource_group_policy_assignment.this.id
}

output "name" {
  description = "The assignment's name. Force-new."
  value       = azurerm_resource_group_policy_assignment.this.name
}

# ---------------------------------------------------------------------------------------------------------------------
# Scope -- raw and parsed
# ---------------------------------------------------------------------------------------------------------------------

output "resource_group_id" {
  description = "The resource group the policy is assigned at. Every resource in the group is in scope, and the assignment stacks with anything inherited from the subscription and management groups above it."
  value       = azurerm_resource_group_policy_assignment.this.resource_group_id
}

output "subscription_id" {
  description = "The subscription GUID parsed out of the assignment scope. Useful for asserting in review that a control landed in the subscription it was meant for."
  value       = try(split("/", azurerm_resource_group_policy_assignment.this.resource_group_id)[2], null)
}

output "resource_group_name" {
  description = "The resource group name parsed out of the assignment scope."
  value       = try(split("/", azurerm_resource_group_policy_assignment.this.resource_group_id)[4], null)
}

output "assignment_scope_is_a_resource_group" {
  description = <<-EOT
    Constant `true`. This module assigns at the RESOURCE GROUP scope only, because Azure exposes a separate assignment
    resource type per scope and a module cannot for_each across resource types.

    Emitted as a constant because the failure it prevents is silent: an assignment created at the wrong scope applies
    cleanly and simply governs the wrong set of resources. Nothing in the plan says so.
  EOT
  value       = true
}

# ---------------------------------------------------------------------------------------------------------------------
# What is assigned
# ---------------------------------------------------------------------------------------------------------------------

output "policy_definition_id" {
  description = "The policy definition or initiative this assignment applies. Force-new."
  value       = azurerm_resource_group_policy_assignment.this.policy_definition_id
}

output "policy_definition_name" {
  description = "The definition or initiative name, parsed off the end of `policy_definition_id`. For a built-in this is the GUID Azure publishes it under."
  value       = try(reverse(split("/", azurerm_resource_group_policy_assignment.this.policy_definition_id))[0], null)
}

output "assigns_initiative" {
  description = <<-EOT
    Whether the assigned content is an INITIATIVE (a policy set definition) rather than a single definition, derived
    from the ID path.

    It changes what several other inputs mean: `non_compliance_messages[*].policy_definition_reference_id` and an
    override's `policyDefinitionReferenceId` selector only address individual definitions inside an initiative, and
    are inert on a single-definition assignment.
  EOT
  value       = can(regex("/providers/microsoft[.]authorization/policysetdefinitions/", lower(azurerm_resource_group_policy_assignment.this.policy_definition_id)))
}

output "policy_definition_is_built_in" {
  description = "Whether the assigned definition is a built-in (its ID carries no scope prefix and starts straight at /providers/) rather than one authored in this tenant. A built-in's content can change under the assignment without any Terraform diff."
  value       = startswith(lower(azurerm_resource_group_policy_assignment.this.policy_definition_id), "/providers/")
}

output "the_effect_comes_from_the_definition_not_from_this_module" {
  description = <<-EOT
    Constant `true`. deny, audit, auditIfNotExists, deployIfNotExists, modify and the rest are properties of the
    assigned DEFINITION. This module decides where it applies, whether it is enforced, and which identity remediates.

    Emitted as a constant because reviewers routinely look for the effect in the assignment, find nothing, and
    conclude the control does nothing. Read the definition.
  EOT
  value       = true
}

# ---------------------------------------------------------------------------------------------------------------------
# Enforcement posture
# ---------------------------------------------------------------------------------------------------------------------

output "enforce" {
  description = "Whether the effect is applied. `false` means the assignment is evaluated and reported but the effect never fires."
  value       = azurerm_resource_group_policy_assignment.this.enforce
}

output "enforcement_mode" {
  description = "The service-side enforcementMode this boolean maps to: \"Default\" when enforced, \"DoNotEnforce\" when not. Emitted because the Azure portal, the REST API and the compliance blade all use these words rather than the provider's boolean."
  value       = azurerm_resource_group_policy_assignment.this.enforce ? "Default" : "DoNotEnforce"
}

output "evaluated_but_not_enforced" {
  description = <<-EOT
    Whether this assignment is in do-not-enforce mode -- compliance is measured, the effect never applies, and no
    Activity Log entry is written for the effect.

    Stated positively and separately from `enforce` because a compliance dashboard showing this assignment as present
    and green is not evidence the control is preventing anything.
  EOT
  value       = !azurerm_resource_group_policy_assignment.this.enforce
}

# ---------------------------------------------------------------------------------------------------------------------
# Identity -- the principal that performs remediation
# ---------------------------------------------------------------------------------------------------------------------

output "identity_principal_id" {
  description = <<-EOT
    The principal (object) ID of the assignment's managed identity, or null when no identity is configured.

    Grant THIS principal the roles the definition's roleDefinitionIds demand, at the scope it will act on -- wire it
    into a role-assignment module's `principal_id`. Role propagation is asynchronous, so a remediation started
    immediately after the grant can still find no permissions.
  EOT
  value       = try(azurerm_resource_group_policy_assignment.this.identity[0].principal_id, null)
}

output "identity_tenant_id" {
  description = "The tenant ID of the assignment's managed identity, or null when no identity is configured."
  value       = try(azurerm_resource_group_policy_assignment.this.identity[0].tenant_id, null)
}

output "has_identity" {
  description = "Whether an identity is configured at all. An assignment of a deployIfNotExists or modify definition WITHOUT one is accepted by Azure and then never remediates anything -- there is no error, only a permanently non-compliant resource."
  value       = var.identity != null
}

output "identity_type" {
  description = "\"SystemAssigned\", \"UserAssigned\", or null when no identity is configured."
  value       = try(var.identity.type, null)
}

output "uses_user_assigned_identity" {
  description = "Whether remediation runs as a caller-owned user-assigned identity rather than one whose lifecycle is tied to this assignment. A system-assigned identity is deleted when the assignment is replaced, taking its role grants with it."
  value       = try(var.identity.type, null) == "UserAssigned"
}

output "identity_ids" {
  description = "The user-assigned identity Resource IDs attached to the assignment. Empty for a system-assigned identity or no identity. The provider stores these as a set, so ordering is not significant."
  value       = try(azurerm_resource_group_policy_assignment.this.identity[0].identity_ids, [])
}

output "location" {
  description = "The region the assignment and its identity live in, normalised by the provider to lowercase with spaces removed. Null when no location was supplied. Force-new."
  value       = azurerm_resource_group_policy_assignment.this.location
}

output "identity_requires_location_and_the_provider_checks_it_at_apply" {
  description = <<-EOT
    Constant `true`. An assignment identity is a regional resource, so the provider rejects an identity with no
    location -- in create AND in update -- with the message "location must be set when identity is assigned".

    This module fails that pairing at plan instead. The constant records that the upstream check exists, so removing
    the plan-time check would move the failure later rather than removing it.
  EOT
  value       = true
}

# ---------------------------------------------------------------------------------------------------------------------
# Exclusions
# ---------------------------------------------------------------------------------------------------------------------

output "not_scopes" {
  description = "Scopes excluded from the assignment. An empty list means nothing is excluded."
  value       = azurerm_resource_group_policy_assignment.this.not_scopes
}

output "excluded_scope_count" {
  description = "How many carve-outs this assignment carries. A governance review that counts controls without counting exclusions overstates coverage."
  value       = length(coalesce(azurerm_resource_group_policy_assignment.this.not_scopes, []))
}

output "has_exclusions" {
  description = "Whether anything is excluded from this assignment. Each exclusion is permanent, uncategorised and has no expiry -- unlike a policy exemption, which records a reason and an end date."
  value       = length(coalesce(azurerm_resource_group_policy_assignment.this.not_scopes, [])) > 0
}

output "not_scopes_outside_assignment_scope" {
  description = <<-EOT
    The `not_scopes` entries that are NOT nested under `resource_group_id` (compared case-insensitively, since Azure
    returns resource group IDs in both casings).

    Azure accepts such an entry and it simply excludes nothing -- there is no error and no warning. This output
    reports rather than refuses, because the module cannot tell an intentionally future-proofed entry from a typo.
    A non-empty list here means an exclusion someone believes is in force is not.
  EOT
  value = [
    for s in coalesce(azurerm_resource_group_policy_assignment.this.not_scopes, []) :
    s if !startswith(lower(s), format("%s/", lower(azurerm_resource_group_policy_assignment.this.resource_group_id)))
  ]
}

# ---------------------------------------------------------------------------------------------------------------------
# Reporting -- non-compliance messages
# ---------------------------------------------------------------------------------------------------------------------

output "non_compliance_message_count" {
  description = "How many non-compliance messages are configured."
  value       = length(var.non_compliance_messages)
}

output "has_non_compliance_messages" {
  description = "Whether a non-compliant resource is told WHY. Without a message the compliance report is a list of resource IDs and an effect name, which is rarely enough for the team that owns the resource to act."
  value       = length(var.non_compliance_messages) > 0
}

output "non_compliance_messages_targeting_one_definition" {
  description = "The message keys that carry a `policy_definition_reference_id`, i.e. those addressed at a single definition inside an assigned initiative. Keys not listed here produce the assignment-wide message. These are inert unless `assigns_initiative` is true."
  value       = sort([for k, m in var.non_compliance_messages : k if m.policy_definition_reference_id != null])
}

output "non_compliance_messages_are_only_shown_for_resource_manager_mode_definitions" {
  description = <<-EOT
    Constant `true`. Azure Policy supports custom non-compliance messages only for definitions using a Resource
    Manager mode. Attach one to a Resource Provider mode definition and it is accepted, stored, and never displayed.

    Emitted as a constant because the failure is entirely silent: the apply succeeds, the message is in state, and the
    compliance report simply never shows it.
  EOT
  value       = true
}

# ---------------------------------------------------------------------------------------------------------------------
# Narrowing -- overrides and resource selectors
# ---------------------------------------------------------------------------------------------------------------------

output "override_count" {
  description = "How many effect overrides are in force. Azure Policy caps this at 10 and evaluates them in order."
  value       = length(var.overrides)
}

output "has_overrides" {
  description = "Whether the definition's own effect is being replaced for some subset of resources. An override to \"Disabled\" is a control switched off, and it does not appear anywhere a policy exemption would."
  value       = length(var.overrides) > 0
}

output "override_effect_values" {
  description = "The effect values this assignment overrides to, in evaluation order. The review question is whether any of them weakens the definition -- \"Disabled\" and \"Audit\" on a deny definition both do."
  value       = [for o in var.overrides : o.value]
}

output "overrides_are_always_policy_effect_kind" {
  description = <<-EOT
    Constant `true`. Azure Policy defines two override kinds, `policyEffect` and `policyVersion`. The provider
    hard-codes the kind to `policyEffect` and exposes no way to select the other, so a VERSION override cannot be
    expressed through this resource at any scope.

    Emitted as a constant because nothing in the schema hints at the missing half: `overrides` looks general, and the
    only symptom of reaching for a version override is that there is no field for it.
  EOT
  value       = true
}

output "resource_selector_count" {
  description = "How many resource selectors narrow evaluation. Azure Policy caps this at 10."
  value       = length(var.resource_selectors)
}

output "has_resource_selectors" {
  description = <<-EOT
    Whether evaluation is narrowed to a subset of the resource group.

    `true` means some resources in scope are NOT being evaluated, which a compliance report showing 100% cannot
    distinguish from full coverage. This is the intended state during a staged rollout and a defect afterwards.
  EOT
  value       = length(var.resource_selectors) > 0
}

output "resource_selector_names" {
  description = "The names given to the resource selectors, in order. Unnamed selectors appear as null."
  value       = [for r in var.resource_selectors : try(r.name, null)]
}

# ---------------------------------------------------------------------------------------------------------------------
# Parameters and metadata
# ---------------------------------------------------------------------------------------------------------------------

output "parameter_names" {
  description = <<-EOT
    The parameter NAMES supplied to the definition or initiative, sorted. Names only -- the values are deliberately
    not emitted, because re-emitting them would copy them into every consuming configuration's state as well.

    A name the definition does not declare fails at apply with InvalidPolicyParameters; nothing at plan can catch it,
    because the definition's parameter list is not readable from here.
  EOT
  value       = sort(try(keys(jsondecode(var.parameters)), []))
}

output "has_parameters" {
  description = "Whether any parameter values were supplied. A parameterised definition assigned with no parameters falls back to the definition's own defaults, which may be wider than intended."
  value       = length(try(keys(jsondecode(var.parameters)), [])) > 0
}

output "parameters_are_stored_unencrypted_and_are_not_a_place_for_secrets" {
  description = <<-EOT
    Constant `true`. Assignment parameters are stored in plaintext on the assignment, readable by anyone with read
    access to the resource group, and written to Terraform state in plaintext. Marking them sensitive would redact
    plan output and would NOT encrypt state.

    Emitted as a constant because a secret placed here produces no error at any stage -- it simply becomes readable by
    everyone with Reader on the group.
  EOT
  value       = true
}

output "metadata_keys_the_provider_ignores" {
  description = <<-EOT
    The metadata keys the provider strips from BOTH sides before comparing, because Azure writes them itself:
    assignedBy, createdBy, createdOn, updatedBy, updatedOn.

    Set one of these in `metadata` and later change it, and there is no plan diff and no update -- the value in Azure
    keeps whatever it had.
  EOT
  value       = ["assignedBy", "createdBy", "createdOn", "updatedBy", "updatedOn"]
}

output "metadata_sets_a_diff_suppressed_key" {
  description = "Whether this assignment's `metadata` sets one of the five keys the provider suppresses diffs on. `true` means at least one metadata value here cannot be changed by a later apply."
  value = length([
    for k in try(keys(jsondecode(var.metadata)), []) :
    k if contains(["assignedBy", "createdBy", "createdOn", "updatedBy", "updatedOn"], k)
  ]) > 0
}

output "metadata_category" {
  description = "The `category` from `metadata`, or null when unset. This is the field the portal groups assignments by, so an assignment without one is filed under \"General\"."
  value       = try(jsondecode(var.metadata)["category"], null)
}

# ---------------------------------------------------------------------------------------------------------------------
# No output on this module is sensitive. A policy assignment carries scope, parameters and metadata only -- it holds no
# credential, and the provider's read performs no key- or secret-listing call. `parameters` is the one field that could
# be misused to carry a secret, which is why only its KEYS are emitted.
# ---------------------------------------------------------------------------------------------------------------------
