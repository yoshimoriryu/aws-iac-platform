# Diego iOS code-signing state. Parked in the dev state bucket alongside the
# shared root; own key keeps this root's state isolated from the others.
bucket       = "g1-dev-terraform-state"
key          = "diego-signing/terraform.tfstate"
region       = "ap-southeast-3"
encrypt      = true
use_lockfile = true
