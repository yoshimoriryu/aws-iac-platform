variable "region" {
  description = "AWS region"
  type        = string
  default     = "ap-southeast-3"
}

variable "state_bucket_names" {
  description = "Names of the S3 buckets holding Terraform state (one per env)"
  type        = set(string)
  default = [
    "g1-dev-terraform-state",
    "g1-stg-terraform-state",
    "g1-prd-terraform-state",
  ]
}
