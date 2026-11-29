# One-time state migrations for the for_each refactor (gap G1).
#
# Context: this stack used to manage ONLY g1-prd-terraform-state under the
# single-instance addresses (aws_s3_bucket.terraform_state, etc.). The dev and
# stg state buckets exist live but were never managed by any committed stack.
#
# - moved{}  : re-key the already-managed prd resources to their new for_each
#              addresses, so the existing LOCAL state is migrated in place.
# - import{} : adopt the live dev/stg buckets (and their versioning /
#              encryption / public-access-block config, whose import ID is the
#              bucket name) without recreating anything.
#
# The first `terraform plan` after this change must show:
#   8 to import, 0 to add, 0 to change, 0 to destroy   (+ 4 moves)
# ABORT if it shows any destroy or replace.
#
# These blocks are inert once applied; they can be removed in a follow-up
# cleanup commit after the migration apply has succeeded.

# --- prd: address moves (already in local state) -----------------------------

moved {
  from = aws_s3_bucket.terraform_state
  to   = aws_s3_bucket.terraform_state["g1-prd-terraform-state"]
}

moved {
  from = aws_s3_bucket_versioning.terraform_state
  to   = aws_s3_bucket_versioning.terraform_state["g1-prd-terraform-state"]
}

moved {
  from = aws_s3_bucket_server_side_encryption_configuration.terraform_state
  to   = aws_s3_bucket_server_side_encryption_configuration.terraform_state["g1-prd-terraform-state"]
}

moved {
  from = aws_s3_bucket_public_access_block.terraform_state
  to   = aws_s3_bucket_public_access_block.terraform_state["g1-prd-terraform-state"]
}

# --- dev/stg: imports of live, previously unmanaged buckets ------------------

import {
  to = aws_s3_bucket.terraform_state["g1-dev-terraform-state"]
  id = "g1-dev-terraform-state"
}

import {
  to = aws_s3_bucket_versioning.terraform_state["g1-dev-terraform-state"]
  id = "g1-dev-terraform-state"
}

import {
  to = aws_s3_bucket_server_side_encryption_configuration.terraform_state["g1-dev-terraform-state"]
  id = "g1-dev-terraform-state"
}

import {
  to = aws_s3_bucket_public_access_block.terraform_state["g1-dev-terraform-state"]
  id = "g1-dev-terraform-state"
}

import {
  to = aws_s3_bucket.terraform_state["g1-stg-terraform-state"]
  id = "g1-stg-terraform-state"
}

import {
  to = aws_s3_bucket_versioning.terraform_state["g1-stg-terraform-state"]
  id = "g1-stg-terraform-state"
}

import {
  to = aws_s3_bucket_server_side_encryption_configuration.terraform_state["g1-stg-terraform-state"]
  id = "g1-stg-terraform-state"
}

import {
  to = aws_s3_bucket_public_access_block.terraform_state["g1-stg-terraform-state"]
  id = "g1-stg-terraform-state"
}
