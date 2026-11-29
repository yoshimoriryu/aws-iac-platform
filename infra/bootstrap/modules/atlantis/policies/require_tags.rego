package main

# Require governance tags on taggable resources being created/updated.
# Checks both `tags` and `tags_all` (the latter includes provider default_tags),
# so resources tagged via default_tags do not false-positive. Rego v1 syntax.

import rego.v1

managed(rc) if rc.change.actions[_] == "create"

managed(rc) if rc.change.actions[_] == "update"

required_tags := {"Owner", "ManagedBy"}

taggable := {
	"aws_instance",
	"aws_s3_bucket",
	"aws_db_instance",
	"aws_lb",
	"aws_security_group",
}

# effective tags = tags merged with tags_all (default_tags)
effective_tags(rc) := object.union(
	object.get(rc.change.after, "tags", {}),
	object.get(rc.change.after, "tags_all", {}),
)

deny contains msg if {
	rc := input.resource_changes[_]
	managed(rc)
	taggable[rc.type]
	missing := required_tags - object.keys(effective_tags(rc))
	count(missing) > 0
	msg := sprintf("%s: missing required tags %v", [rc.address, missing])
}
