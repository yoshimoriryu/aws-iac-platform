# Group-level shared tooling state. Parked in the dev state bucket for now;
# migrate to a dedicated g1-shared bucket later (team decision).
bucket       = "g1-dev-terraform-state"
key          = "shared/terraform.tfstate"
region       = "ap-southeast-3"
encrypt      = true
use_lockfile = true
