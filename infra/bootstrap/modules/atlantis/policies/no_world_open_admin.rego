package main

# Evaluated by conftest against `terraform show -json` plan output.
# A `deny` match => non-zero exit => Atlantis blocks apply (a policy owner can
# override). Baked onto the box at /etc/atlantis-policies (server-side, so a PR
# cannot weaken it). Rego v1 syntax.

import rego.v1

managed(rc) if rc.change.actions[_] == "create"

managed(rc) if rc.change.actions[_] == "update"

admin_port := {22, 3389}

deny contains msg if {
	rc := input.resource_changes[_]
	managed(rc)
	rc.type == "aws_security_group_rule"
	rc.change.after.type == "ingress"
	rc.change.after.cidr_blocks[_] == "0.0.0.0/0"
	port := admin_port[_]
	rc.change.after.from_port <= port
	rc.change.after.to_port >= port
	msg := sprintf("%s: ingress port %d open to 0.0.0.0/0 - SSH/RDP must not be world-open", [rc.address, port])
}
