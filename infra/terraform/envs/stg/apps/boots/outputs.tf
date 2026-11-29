output "boots_asg_name" {
  value = module.boots_asg.asg_name
}

output "boots_role_arn" {
  value = module.boots_role.role_arn
}

output "boots_ami_id" {
  value = nonsensitive(data.aws_ssm_parameter.boots_ami.value)
}
