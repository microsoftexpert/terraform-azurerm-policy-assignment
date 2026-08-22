# ---------------------------------------------------------------------------------------------------------------------
# Primary identity
#
# This module owns `azurerm_resource_group_policy_assignment` -- the RESOURCE GROUP scope. Azure exposes a separate
# assignment resource per scope, so the management group, subscription and single-resource scopes are sibling modules
# rather than a `scope` variable here. All four share one implementation inside the provider, which is why their
# arguments, defaults and validation are identical apart from the scope field and the name length limit.
# ---------------------------------------------------------------------------------------------------------------------

variable "name" {
  description = <<-EOT
    The name of the policy assignment. 1-64 characters.

    Note this is the WIDER limit: the same provider caps a management-group-scoped assignment's name at 24, and the
    resource-group and single-resource scopes at 64. A name that is portable across all four scopes therefore has to
    fit 24.

    Immutable: changing this forces a new policy assignment to be created, which momentarily removes enforcement and
    invalidates any exemption or remediation that references the assignment by ID. Pick a stable, slug-like name.
  EOT
  type        = string

  validation {
    condition     = length(var.name) >= 1 && length(var.name) <= 64
    error_message = "name must be 1-64 characters -- the provider applies StringLenBetween(1, 64) to this scope's assignment resource."
  }

  validation {
    condition     = length(trimspace(var.name)) > 0
    error_message = "name must not be empty or only whitespace -- the provider applies StringIsNotWhiteSpace."
  }

  validation {
    condition     = !can(regex("[#<>%&:?/\\\\]", var.name))
    error_message = "name may not contain any of #<>%&:?/ or a backslash -- the provider applies StringDoesNotContainAny(\"#<>%&:\\\\?/\")."
  }

  validation {
    condition     = !endswith(var.name, ".") && !endswith(var.name, " ")
    error_message = "name may not end with a period or a space -- the provider applies a StringMatch whose message is \"The name cannot end with a period or space.\""
  }
}

variable "resource_group_id" {
  description = <<-EOT
    The Resource ID of the resource group this policy is assigned at, in the form
    "/subscriptions/<guid>/resourceGroups/<name>".

    Note this is a Resource GROUP ID, not a resource group NAME and not a bare subscription GUID -- the most common
    wiring mistake for this resource. Wire it from `terraform-azurerm-resource-group`'s `id` output.

    The assignment covers the resource group and everything in it, and STACKS with whatever is already assigned at the
    subscription and the management groups above it. A resource-group assignment adds a control; it never replaces an
    inherited one, and it cannot loosen one.

    Immutable: changing this forces a new policy assignment to be created.

    The provider parses this with the shared Azure Resource ID parser, which accepts either "resourceGroups" or the
    all-lowercase "resourcegroups" (some Azure APIs return the latter) and rejects any ID carrying extra segments
    beyond the resource group. The checks below restate that rule to fail earlier and name the sibling module for the
    scope you actually meant.
  EOT
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourcegroups/[^/]+$", lower(var.resource_group_id)))
    error_message = "resource_group_id must be exactly a resource group Resource ID: /subscriptions/<guid>/resourceGroups/<name>, with no further segments."
  }

  validation {
    condition     = !can(regex("/providers/", lower(var.resource_group_id)))
    error_message = "resource_group_id carries a /providers/ segment, so it names a resource or a management group rather than a resource group. For a single resource use terraform-azurerm-resource-policy-assignment; for a management group use terraform-azurerm-management-group-policy-assignment. Each scope is a separate Azure resource type."
  }

  validation {
    condition     = !can(regex("^/subscriptions/[^/]+$", lower(trimsuffix(var.resource_group_id, "/"))))
    error_message = "resource_group_id is a subscription ID, not a resource group ID. Assign at a subscription with terraform-azurerm-subscription-policy-assignment."
  }
}

variable "policy_definition_id" {
  description = <<-EOT
    THE CASE RULE IS NEITHER OF THE TWO OBVIOUS ONES. The provider parses this with
    `/providers/[Mm]icrosoft[.][Aa]uthorization/policy[Dd]efinitions/`, which tolerates either case for
    the LEADING LETTER of each word and nothing else. So
    `/providers/microsoft.authorization/policydefinitions/<name>` is legal, and
    `/providers/MICROSOFT.AUTHORIZATION/POLICYDEFINITIONS/<name>` is not. This module mirrors that regex
    exactly rather than lowercasing the input (which would accept IDs the provider refuses) or demanding
    canonical casing (which would refuse IDs the provider accepts - and, because a failed validation
    blocks `terraform destroy`, would strand a resource already holding one).

    The Resource ID of the policy definition or policy SET definition (initiative) to assign. Both are accepted -- the
    provider validates this field as "either a Policy Definition ID or a Policy Set Definition ID".

    Three shapes are legal:
      * built-in:              /providers/Microsoft.Authorization/policyDefinitions/<name>
      * scoped custom:         <scope>/providers/Microsoft.Authorization/policyDefinitions/<name>
      * initiative, either of the above with policySetDefinitions instead of policyDefinitions

    Wire it from `terraform-azurerm-policy-definition`'s or `terraform-azurerm-policy-set-definition`'s `id` output, or
    paste a built-in definition ID. A definition authored at a management group or subscription ABOVE this resource
    group can be assigned here -- the usual pattern for a control written centrally and applied to one group.

    THE EFFECT IS NOT A PROPERTY OF THIS MODULE. deny, audit, deployIfNotExists, modify and the rest live in the
    definition. This module decides WHERE the definition applies, WHETHER its effect is enforced, and WHICH identity
    remediates -- never what the effect is.

    Immutable: changing this forces a new policy assignment to be created, and the replacement gets a new ID, which
    invalidates any exemption or remediation pointing at the old one.
  EOT
  type        = string

  validation {
    condition     = can(regex("/providers/[Mm]icrosoft[.][Aa]uthorization/policy(?:[Ss]et)?[Dd]efinitions/[^/]+$", var.policy_definition_id))
    error_message = "policy_definition_id must end in /providers/Microsoft.Authorization/policyDefinitions/<name> or /providers/Microsoft.Authorization/policySetDefinitions/<name>. The provider's parser accepts either case only for the LEADING LETTER of each word - so /providers/microsoft.authorization/policydefinitions/<name> is legal and /providers/MICROSOFT.AUTHORIZATION/POLICYDEFINITIONS/<name> is not. The definition name may not itself contain a slash."
  }

  validation {
    condition     = !can(regex("/providers/microsoft[.]authorization/policyassignments/", lower(var.policy_definition_id)))
    error_message = "policy_definition_id is the ID of a DEFINITION or an INITIATIVE, not of another assignment. An assignment applies a definition; it cannot assign another assignment."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Enforcement posture
# ---------------------------------------------------------------------------------------------------------------------

variable "enforce" {
  description = <<-EOT
    Whether the policy effect is enforced. Defaults to true so the assignment actually applies its effect rather than
    only recording compliance.

    The provider maps this boolean onto the service's enforcementMode: true becomes "Default" and false becomes
    "DoNotEnforce". In DoNotEnforce mode compliance is still evaluated and reported, the effect is NOT applied during
    resource creation or update, and no Activity Log entry is written for it. Remediation tasks can still be started
    by hand for deployIfNotExists definitions even in DoNotEnforce mode.

    That is the right setting while measuring the impact of a new control -- but it is a relaxation, so it stays an
    explicit opt-out rather than the default. It is NOT the same as the Disabled effect, which stops evaluation
    happening at all.
  EOT
  type        = bool
  default     = true
}

variable "not_scopes" {
  description = <<-EOT
    Resource IDs nested under this resource group that are excluded from the assignment. Defaults to an empty list --
    nothing excluded.

    Order is significant to Terraform even though it is not to the service: the provider models this as a list, so
    reordering the entries produces a diff.

    A not_scopes entry is a permanent, undocumented carve-out: it has no category, no expiry and no justification
    field, and it does not appear in compliance reporting as an exception. Where an exclusion needs a reason and an
    end date, prefer a policy EXEMPTION, which records both and can be reviewed. Keep this list minimal.

    An entry that is not nested under `resource_group_id` is accepted by the service and simply excludes nothing. The
    module reports those rather than rejecting them -- see the `not_scopes_outside_assignment_scope` output.
  EOT
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for s in var.not_scopes : length(trimspace(s)) > 0])
    error_message = "not_scopes entries must not be empty or only whitespace."
  }

  validation {
    condition     = alltrue([for s in var.not_scopes : can(regex("^/subscriptions/[^/]+/.+", lower(s)))])
    error_message = "each not_scopes entry must be a full Resource ID beneath a subscription, e.g. /subscriptions/<guid>/resourceGroups/<name>/providers/<namespace>/<type>/<name>. A bare resource name excludes nothing."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Identity -- required for remediable effects, and coupled to location
# ---------------------------------------------------------------------------------------------------------------------

variable "location" {
  description = <<-EOT
    The Azure region where the policy assignment and its managed identity exist, e.g. "eastus", "eastus2", "westus2",
    "centralus". Defaults to null.

    Only needed when `identity` is supplied -- the identity is a regional resource. The service ignores a location
    given for an assignment that has no identity.

    The provider does NOT validate this against the list of Azure regions here: unlike a required location field, the
    optional one carries no region validator. It does normalise the value by lowercasing it and removing spaces, so
    "East US 2" and "eastus2" are the same value and neither produces a diff against the other.

    Immutable: changing this forces a new policy assignment to be created.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.location == null ? true : length(trimspace(var.location)) > 0
    error_message = "location must be null or a real region name. An empty string is treated by the provider as \"not set\", which then fails at apply with \"location must be set when identity is assigned\" instead of failing here."
  }

  validation {
    condition     = var.location == null ? true : lower(replace(var.location, " ", "")) != "global"
    error_message = "location cannot be \"global\" for a policy assignment identity -- Azure Policy documents this explicitly. Pick the region the assignment is administered from."
  }
}

variable "identity" {
  description = <<-EOT
    Managed identity for the policy assignment. Defaults to null, which is correct for audit, auditIfNotExists and
    deny assignments that never change a resource.

    REQUIRED for deployIfNotExists and modify effects, because this identity -- not the caller's -- performs the
    remediation deployment. It must then hold whatever roles the definition's roleDefinitionIds demand, at the scope
    it will act on. A remediation that runs and changes nothing is almost always this identity missing a role.
      identity = {
        type         = "SystemAssigned" | "UserAssigned"
        identity_ids = user-assigned identity Resource IDs -- required when, and only valid when, type is "UserAssigned"
      }

    An assignment carries at most ONE identity; the provider's schema caps the block at one, and this module models it
    as a single object rather than a list for that reason. The provider stores `identity_ids` as a SET, so ordering is
    not significant and duplicates collapse.

    `location` must be set whenever an identity is supplied. The provider enforces that in both create and update, so
    it fails at apply; the check below fails it at plan instead.

    Note that a role granted to a policy identity propagates asynchronously -- a remediation started immediately after
    the assignment can find no permissions and quietly do nothing.
  EOT
  type = object({
    type         = string
    identity_ids = optional(list(string))
  })
  default = null

  # Every check that pairs `identity` with `location` lives on THIS variable. Terraform rejects two variables whose
  # validations reference each other, so the pairing is placed here and reads var.location one-directionally.
  validation {
    condition     = var.identity == null ? true : contains(["SystemAssigned", "UserAssigned"], var.identity.type)
    error_message = "identity.type must be exactly \"SystemAssigned\" or \"UserAssigned\" -- the provider's StringInSlice for this field is case-sensitive, so \"systemassigned\" is rejected."
  }

  validation {
    condition     = var.identity == null ? true : (var.identity.type != "UserAssigned" || length(coalesce(var.identity.identity_ids, [])) > 0)
    error_message = "identity.identity_ids is required when identity.type is \"UserAssigned\" -- an assignment declaring a user-assigned identity with no identities sends an empty userAssignedIdentities map, which Azure rejects."
  }

  validation {
    condition     = var.identity == null ? true : (var.identity.type == "UserAssigned" || length(coalesce(var.identity.identity_ids, [])) == 0)
    error_message = "identity.identity_ids can only be specified when identity.type is \"UserAssigned\" -- the provider raises exactly that error at apply."
  }

  validation {
    condition = var.identity == null ? true : alltrue([
      for i in coalesce(var.identity.identity_ids, []) :
      can(regex("^/subscriptions/[^/]+/resourcegroups/[^/]+/providers/microsoft[.]managedidentity/userassignedidentities/[^/]+$", lower(i)))
    ])
    error_message = "each identity.identity_ids entry must be a user-assigned identity Resource ID: /subscriptions/<guid>/resourceGroups/<name>/providers/Microsoft.ManagedIdentity/userAssignedIdentities/<name>. The provider validates each element the same way."
  }

  validation {
    condition     = var.identity == null ? true : var.location != null
    error_message = "location must be set whenever identity is supplied -- the assignment's managed identity is a regional resource, and the provider fails create and update with \"location must be set when identity is assigned\"."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Documentation and parameterisation
# ---------------------------------------------------------------------------------------------------------------------

variable "display_name" {
  description = <<-EOT
    A human-readable display name for the assignment, shown wherever compliance is reported. Maximum 128 characters,
    per the Azure Policy assignment structure documentation. The provider itself applies no length check here, so an
    over-long value fails at apply rather than at plan without the check below.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.display_name == null ? true : length(var.display_name) <= 128
    error_message = "display_name must be at most 128 characters -- Azure Policy's published limit for a policy assignment displayName."
  }
}

variable "description" {
  description = <<-EOT
    What this assignment is for, in prose. Maximum 512 characters, per the Azure Policy assignment structure
    documentation; the provider applies no length check of its own.

    Optional to the provider, but this is the field that tells a future reader why this particular resource group is
    subject to this control -- and it is the only place a not_scopes carve-out can be justified in-band.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.description == null ? true : length(var.description) <= 512
    error_message = "description must be at most 512 characters -- Azure Policy's published limit for a policy assignment description."
  }
}

variable "metadata" {
  description = <<-EOT
    Additional metadata for the assignment, as a JSON string -- commonly `category`, `version` and an `assignedBy`
    note. Build it with jsonencode({...}) so a malformed document fails at plan.

    Azure Policy documents a limit of 1,024 characters per metadata property.

    A TRAP WORTH KNOWING: the provider suppresses diffs on five metadata keys -- assignedBy, createdBy, createdOn,
    updatedBy and updatedOn -- because Azure writes them itself. If you set any of those keys here, later CHANGING
    that key produces NO PLAN DIFF and the value in Azure is never updated. The `metadata_keys_the_provider_ignores`
    and `metadata_sets_a_diff_suppressed_key` outputs surface this.

    The field is also Computed, so an assignment created without metadata reads back whatever Azure wrote into it.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.metadata == null ? true : can(jsondecode(var.metadata))
    error_message = "metadata must be a valid JSON string -- the provider applies StringIsJSON, which runs at plan. Build it with jsonencode({...}) rather than by hand."
  }

  validation {
    condition     = var.metadata == null ? true : can(keys(jsondecode(var.metadata)))
    error_message = "metadata must be a JSON OBJECT, not an array or a bare scalar. The provider's StringIsJSON accepts all three, but it then parses the value into a property bag and an array fails there."
  }

  validation {
    condition = var.metadata == null ? true : alltrue([
      for k, v in try(jsondecode(var.metadata), {}) :
      v == null || !can(tostring(v)) || length(tostring(v)) <= 1024
    ])
    error_message = "each scalar metadata property must be at most 1024 characters -- Azure Policy's published per-property limit."
  }
}

variable "parameters" {
  description = <<-EOT
    Parameter values passed to the assigned definition or initiative, as a JSON string. Each key must match a
    parameter the definition declares, and each value must be an OBJECT carrying a `value` key:

      parameters = jsonencode({
        listOfAllowedLocations = { value = ["eastus2", "centralus"] }
      })

    Passing the bare value instead of a { value = ... } wrapper is the usual mistake, and it fails at APPLY rather
    than at plan without the checks below: the provider validates only that the string is JSON, then deserialises it
    into a map whose values are objects with a single `value` field.

    DO NOT PASS SECRETS HERE. Assignment parameters are stored unencrypted on the assignment and are readable by
    anyone with read access to the resource group; they are also written to Terraform state in plaintext and are not
    redacted in plan output. Pass a reference to a secret store instead.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.parameters == null ? true : can(jsondecode(var.parameters))
    error_message = "parameters must be a valid JSON string -- the provider applies StringIsJSON, which runs at plan. Build it with jsonencode({...}) rather than by hand."
  }

  validation {
    condition     = var.parameters == null ? true : can(keys(jsondecode(var.parameters)))
    error_message = "parameters must be a JSON OBJECT keyed by parameter name, not an array or a bare scalar."
  }

  validation {
    condition = var.parameters == null ? true : alltrue([
      for k, v in try(jsondecode(var.parameters), {}) : v == null || can(keys(v))
    ])
    error_message = "each parameters entry must be an OBJECT, e.g. { myParam = { value = \"x\" } }. The provider deserialises this document into a map of parameter-value objects, so a bare string, number or list fails at apply."
  }

  validation {
    condition = var.parameters == null ? true : alltrue([
      for k, v in try(jsondecode(var.parameters), {}) :
      v == null || !can(keys(v)) || contains(keys(v), "value")
    ])
    error_message = "each parameters entry must carry a \"value\" key, e.g. { myParam = { value = \"x\" } } -- \"value\" is the only field the parameter-value object has, so an entry without it sends nothing."
  }
}

variable "non_compliance_messages" {
  description = <<-EOT
    Messages surfaced for resources that violate the policy, keyed by a stable caller-chosen label so adding or
    removing one message never re-orders the rest. Defaults to an empty map.

    The provider models these as an ordered list; this module keys them and iterates the map, so the submitted order
    is the sorted key order and is stable across runs.
      non_compliance_messages = {
        "<key>" = {
          content                        = (Required) the message shown for non-compliant resources.
          policy_definition_reference_id = (Optional) targets ONE definition inside an assigned initiative. Wire it
                                           from the initiative module's `policy_definition_reference_ids` output
                                           rather than typing a string.
        }
      }

    A useful message is the difference between an actionable compliance report and a list of resource IDs.

    Azure Policy supports custom non-compliance messages only for definitions using a Resource Manager mode. For a
    Resource Provider mode definition the messages are accepted and never shown.
  EOT
  type = map(object({
    content                        = string
    policy_definition_reference_id = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for k, m in var.non_compliance_messages : length(trimspace(m.content)) > 0])
    error_message = "non_compliance_messages[*].content must not be empty -- the provider applies StringIsNotEmpty to it."
  }

  validation {
    condition = alltrue([
      for k, m in var.non_compliance_messages :
      m.policy_definition_reference_id == null || length(trimspace(coalesce(m.policy_definition_reference_id, " "))) > 0
    ])
    error_message = "non_compliance_messages[*].policy_definition_reference_id must be omitted or non-empty -- the provider applies StringIsNotEmpty to it. Omit it for an assignment-wide message."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Overrides and resource selectors
#
# Both are modelled as LISTS, not keyed maps, because the provider's blocks are lists and overrides are
# order-significant at the service -- they are evaluated in the order given. A map would silently reorder them.
# ---------------------------------------------------------------------------------------------------------------------

variable "overrides" {
  description = <<-EOT
    Overrides that change the EFFECT of the assigned policy for a subset of resources, without editing the definition.
    Defaults to an empty list. At most 10 per assignment, evaluated in the order given.

    An override setting value = "Disabled" turns a control off for whatever its selectors match, so treat one as you
    would an exemption: narrow, and justified in `description`.
      overrides = [{
        value     = (Required) the overriding effect, e.g. "Disabled", "Audit". The legal values are the Azure Policy
                    EFFECTS, and the service validates the chosen effect against the definition's own rule and
                    parameter allowed-values before the assignment is created. This module therefore passes the string
                    through rather than freezing a list that may drift -- and Azure Policy's own documentation writes
                    effect names in mixed case, so a casing check here would reject legal input.
        selectors = (Optional) selectors constraining where the override applies:
          [{
            kind   = (Optional) "policyDefinitionReferenceId" (the provider's default) or "resourceLocation".
            in     = (Optional) values to match. Cannot be combined with not_in. Up to 50 values.
            not_in = (Optional) values to exclude. Cannot be combined with in. Up to 50 values.
          }]
      }]

    Only EFFECT overrides are reachable through this resource. Azure Policy also defines a "policyVersion" override
    kind, but the provider hard-codes the kind to policyEffect and exposes no way to select the other -- see the
    `overrides_are_always_policy_effect_kind` output.
  EOT
  type = list(object({
    value = string
    selectors = optional(list(object({
      kind   = optional(string, "policyDefinitionReferenceId")
      in     = optional(list(string))
      not_in = optional(list(string))
    })), [])
  }))
  default = []

  validation {
    condition     = length(var.overrides) <= 10
    error_message = "at most 10 overrides can be specified on a single policy assignment -- Azure Policy's published limit."
  }

  validation {
    condition     = alltrue([for o in var.overrides : length(trimspace(o.value)) > 0])
    error_message = "overrides[*].value must not be empty -- the provider applies StringIsNotEmpty to it. It is the effect that replaces the definition's own."
  }

  validation {
    condition = alltrue([
      for o in var.overrides : alltrue([
        for s in coalesce(o.selectors, []) :
        s.kind == null || contains(["policyDefinitionReferenceId", "resourceLocation"], s.kind)
      ])
    ])
    error_message = "overrides[*].selectors[*].kind must be exactly \"policyDefinitionReferenceId\" or \"resourceLocation\" -- the provider's StringInSlice for this field is case-sensitive."
  }

  validation {
    condition = alltrue([
      for o in var.overrides : alltrue([
        for s in coalesce(o.selectors, []) :
        !(length(coalesce(s.in, [])) > 0 && length(coalesce(s.not_in, [])) > 0)
      ])
    ])
    error_message = "overrides[*].selectors[*] cannot set both in and not_in -- Azure Policy documents them as mutually exclusive. Pick one."
  }

  validation {
    condition = alltrue([
      for o in var.overrides : alltrue([
        for s in coalesce(o.selectors, []) :
        length(coalesce(s.in, [])) <= 50 && length(coalesce(s.not_in, [])) <= 50
      ])
    ])
    error_message = "overrides[*].selectors[*].in and not_in can each contain at most 50 values -- Azure Policy's published limit."
  }
}

variable "resource_selectors" {
  description = <<-EOT
    Resource selectors that narrow WHICH resources the assignment evaluates. Defaults to an empty list -- every
    resource in the group is evaluated immediately. At most 10 per assignment.

    This is the mechanism for a STAGED ROLLOUT: assign once, evaluate one region or resource type first, then widen
    the selector rather than re-assigning -- which matters because re-assigning changes the assignment ID and breaks
    any exemption or remediation pointing at it.
      resource_selectors = [{
        name      = (Optional) a name for the selector, useful when several are declared.
        selectors = (Required, at least one) the characteristics to narrow by:
          [{
            kind   = (Required) "resourceLocation", "resourceType" or "resourceWithoutLocation".
            in     = (Optional) values to match. Cannot be combined with not_in. Up to 50 values.
            not_in = (Optional) values to exclude. Cannot be combined with in. Up to 50 values.
          }]
      }]

    A resource must satisfy ALL selectors within one resource selector to match it, and it is evaluated if it matches
    ANY of the resource selectors. Each kind may appear only once within a single resource selector, and
    resourceLocation cannot share a resource selector with resourceWithoutLocation.
  EOT
  type = list(object({
    name = optional(string)
    selectors = list(object({
      kind   = string
      in     = optional(list(string))
      not_in = optional(list(string))
    }))
  }))
  default = []

  validation {
    condition     = length(var.resource_selectors) <= 10
    error_message = "at most 10 resource_selectors can be specified on a single policy assignment -- Azure Policy's published limit."
  }

  validation {
    condition     = alltrue([for r in var.resource_selectors : length(r.selectors) >= 1])
    error_message = "each resource_selectors entry must contain at least one selector -- the provider marks the selectors block Required, and an empty list narrows nothing."
  }

  validation {
    condition = alltrue([
      for r in var.resource_selectors :
      r.name == null || length(trimspace(coalesce(r.name, " "))) > 0
    ])
    error_message = "resource_selectors[*].name must be omitted or non-empty -- the provider applies StringIsNotEmpty to it."
  }

  validation {
    condition = alltrue([
      for r in var.resource_selectors : alltrue([
        for s in r.selectors :
        contains(["resourceLocation", "resourceType", "resourceWithoutLocation"], s.kind)
      ])
    ])
    error_message = "resource_selectors[*].selectors[*].kind must be exactly \"resourceLocation\", \"resourceType\" or \"resourceWithoutLocation\" -- the provider's StringInSlice for this field is case-sensitive."
  }

  validation {
    condition = alltrue([
      for r in var.resource_selectors :
      length(distinct([for s in r.selectors : s.kind])) == length(r.selectors)
    ])
    error_message = "each kind may be used only once within a single resource_selectors entry -- Azure Policy documents that restriction. Declare a second resource selector instead of repeating a kind."
  }

  validation {
    condition = alltrue([
      for r in var.resource_selectors :
      !(contains([for s in r.selectors : s.kind], "resourceLocation") && contains([for s in r.selectors : s.kind], "resourceWithoutLocation"))
    ])
    error_message = "resourceLocation and resourceWithoutLocation cannot appear in the same resource_selectors entry -- Azure Policy documents them as incompatible within one selector."
  }

  validation {
    condition = alltrue([
      for r in var.resource_selectors : alltrue([
        for s in r.selectors :
        !(length(coalesce(s.in, [])) > 0 && length(coalesce(s.not_in, [])) > 0)
      ])
    ])
    error_message = "resource_selectors[*].selectors[*] cannot set both in and not_in -- Azure Policy documents them as mutually exclusive. Pick one."
  }

  validation {
    condition = alltrue([
      for r in var.resource_selectors : alltrue([
        for s in r.selectors :
        length(coalesce(s.in, [])) <= 50 && length(coalesce(s.not_in, [])) <= 50
      ])
    ])
    error_message = "resource_selectors[*].selectors[*].in and not_in can each contain at most 50 values -- Azure Policy's published limit."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Universal tail -- this resource type exposes no tags, so only timeouts is carried
# ---------------------------------------------------------------------------------------------------------------------

variable "timeouts" {
  description = <<-EOT
    Optional operation timeouts (Go duration strings, e.g. "30m").
      create = the provider's default is 30m
      read   = the provider's default is 5m
      update = the provider's default is 30m
      delete = the provider's default is 30m

    Create and delete are generous on purpose: policy assignments are eventually consistent, so the provider polls
    until the assignment appears (or disappears) rather than returning as soon as the API call succeeds.

    Object-type conversion silently discards keys this schema does not declare, so a misspelled key is dropped without
    an error. There are exactly four.
  EOT
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null

  validation {
    condition     = try(var.timeouts.create, null) == null ? true : can(regex("^(0|([0-9]+([.][0-9]+)?(ns|us|ms|s|m|h))+)$", var.timeouts.create))
    error_message = "timeouts.create must be a Go duration such as \"30m\", \"90s\" or \"1h\"."
  }

  validation {
    condition     = try(var.timeouts.read, null) == null ? true : can(regex("^(0|([0-9]+([.][0-9]+)?(ns|us|ms|s|m|h))+)$", var.timeouts.read))
    error_message = "timeouts.read must be a Go duration such as \"5m\"."
  }

  validation {
    condition     = try(var.timeouts.update, null) == null ? true : can(regex("^(0|([0-9]+([.][0-9]+)?(ns|us|ms|s|m|h))+)$", var.timeouts.update))
    error_message = "timeouts.update must be a Go duration such as \"30m\"."
  }

  validation {
    condition     = try(var.timeouts.delete, null) == null ? true : can(regex("^(0|([0-9]+([.][0-9]+)?(ns|us|ms|s|m|h))+)$", var.timeouts.delete))
    error_message = "timeouts.delete must be a Go duration such as \"30m\"."
  }
}
