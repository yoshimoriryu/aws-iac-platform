# Atlantis is the engine that runs every other env, so it lives in bootstrap and
# is applied locally, not via itself.
locals {
  name = "procal-${var.group}"
}

# Shared public hosted zone for the group; NS delegation in dns-delegation.tf.
resource "aws_route53_zone" "shared" {
  name = var.dns_zone_name
  tags = { Name = var.dns_zone_name }
}

module "atlantis" {
  source = "../modules/atlantis"
  name   = local.name
  vpc_id = var.atlantis_vpc_id

  alb_subnet_ids = [
    aws_subnet.atlantis_public_3a.id,
    aws_subnet.atlantis_public_3b.id,
  ]
  instance_subnet_id = aws_subnet.atlantis_private_3b.id

  # Own instance profile (see iam.tf) — lab-provided ones kept being deleted
  # out-of-band ("learner-atlantis-instance-profile", then "learner-atlantis-role").
  instance_profile_name = aws_iam_instance_profile.atlantis.name
  ami_id                = var.atlantis_ami_id

  domain_name     = var.atlantis_domain_name
  route53_zone_id = aws_route53_zone.shared.zone_id

  region             = var.region
  repo_allowlist     = var.atlantis_repo_allowlist
  gitlab_secret_name = aws_secretsmanager_secret.atlantis_gitlab.name
  # Legacy reference: keeps the Bitbucket-era secret in state (not consumed
  # by the server anymore).
  bitbucket_secret_name = aws_secretsmanager_secret.atlantis_bitbucket.name

  admin_cidrs         = var.atlantis_admin_cidrs
  policy_check_owners = var.policy_check_owners
}
