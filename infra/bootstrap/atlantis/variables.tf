variable "group" { default = "g1" }
variable "owner" { default = "Ch3-Group1" }
variable "region" { default = "ap-southeast-3" }

# Pinned Atlantis AMI. Was a most_recent=true data source, which made ANY apply
# after Amazon ships a new AL2023 build want to replace the box as a side
# effect. Bump deliberately (own MR) with:
#   aws ec2 describe-images --owners amazon \
#     --filters "Name=name,Values=al2023-ami-2023*-arm64" \
#     --query 'sort_by(Images,&CreationDate)[-1].[ImageId,Name]' \
#     --output text --region ap-southeast-3
variable "atlantis_ami_id" {
  type    = string
  default = "ami-0123456789abcdef0" # al2023-ami-2023.12.20260710.0-kernel-6.1-arm64, pinned 2026-07-16
}

variable "dns_zone_name" { default = "procal-g1.example.com" }
variable "atlantis_domain_name" { default = "atlantis.procal-g1.example.com" }
# Was "gitlab.example.com/example-group/procal-infra-1" pre-GitLab-migration.
variable "atlantis_repo_allowlist" { default = "gitlab.example.com/example-group/procal-infra-1" }

# CIDRs (besides VCS webhook ranges) allowed to reach the Atlantis ALB on
# 443 — e.g. office IPs for browsing the UI at its hostname.
variable "atlantis_admin_cidrs" {
  type    = list(string)
  default = ["203.0.113.10/32"] # office
}

# GitLab users allowed to override a failing policy_check by approving.
# (Was Bitbucket username "hamzah" pre-migration.)
variable "policy_check_owners" {
  type    = list(string)
  default = ["hamzah.chairil98"]
}
