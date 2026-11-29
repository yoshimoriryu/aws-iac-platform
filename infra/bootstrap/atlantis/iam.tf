# Instance identity for the Atlantis box: the lab-provided ROLE
# "learner-atlantis-role" (boundary-free — required, since the envs manage
# iam/route53/elb which LearnerRoleBoundary-Ch1 does not allow; learner-created
# roles get that boundary, so we cannot replicate this role ourselves). Only its
# instance-profile WRAPPER keeps getting deleted out-of-band, so the wrapper is
# owned here and recreated on apply; the role itself stays lab-managed.
data "aws_iam_role" "atlantis" {
  name = "learner-atlantis-role"
}

resource "aws_iam_instance_profile" "atlantis" {
  name = "learner-atlantis-role"
  role = data.aws_iam_role.atlantis.name
}
