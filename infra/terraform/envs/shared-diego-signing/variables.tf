variable "application" {
  description = "Application name"
  type        = string
  default     = "procal"
}

variable "group_name" {
  description = "Group name"
  type        = string
  default     = "g1"
}

variable "environment" {
  description = "Environment scope (shared — group-level, cross-env tooling)"
  type        = string
  default     = "shared"
}

variable "region" {
  description = "AWS region"
  type        = string
}

variable "permission_boundary_arn" {
  description = "ARN of the permission boundary every role must carry (LearnerRoleBoundary-Ch1)"
  type        = string
}

# The two UUIDs below are currently unused — kept for the deferred OIDC
# provider/role re-add (see the CI access note in main.tf).
variable "bitbucket_workspace_uuid" {
  description = "Bitbucket workspace UUID, WITHOUT braces (Bitbucket: diego repo -> Repository settings -> Pipelines -> OpenID Connect; it is the tail of the audience ari)"
  type        = string

  validation {
    condition     = !startswith(var.bitbucket_workspace_uuid, "{")
    error_message = "Workspace UUID goes into the ari audience bare — drop the curly braces."
  }
}

variable "diego_repo_uuid" {
  description = "diego repository UUID, WITH curly braces, e.g. {1a2b3c4d-...} (Bitbucket: diego repo -> Repository settings -> Pipelines -> OpenID Connect)"
  type        = string

  validation {
    condition     = startswith(var.diego_repo_uuid, "{") && endswith(var.diego_repo_uuid, "}")
    error_message = "Bitbucket sub claims carry the repo UUID including curly braces — keep them."
  }
}
