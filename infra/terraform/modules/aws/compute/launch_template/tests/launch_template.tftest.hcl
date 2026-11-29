mock_provider "aws" {}

variables {
  launch_template_name = "test-lt"
  ami_id               = "ami-0123456789abcdef0"
  instance_type        = "t3.micro"
  security_group_ids   = ["sg-0123456789abcdef0"]
}

run "name_and_ami_passed_through" {
  command = plan

  assert {
    condition     = aws_launch_template.this.name == "test-lt"
    error_message = "LT name must equal var.launch_template_name"
  }

  assert {
    condition     = aws_launch_template.this.image_id == "ami-0123456789abcdef0"
    error_message = "image_id must equal var.ami_id"
  }
}

run "imdsv2_required" {
  command = plan

  assert {
    condition     = aws_launch_template.this.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 must be required (token-based metadata access)"
  }

  assert {
    condition     = aws_launch_template.this.metadata_options[0].http_put_response_hop_limit == 1
    error_message = "IMDS hop limit must be 1 to prevent container escape"
  }
}

run "ebs_volume_encrypted_and_gp3_default" {
  command = plan

  assert {
    condition     = aws_launch_template.this.block_device_mappings[0].ebs[0].encrypted == "true"
    error_message = "Root EBS volume must be encrypted"
  }

  assert {
    condition     = aws_launch_template.this.block_device_mappings[0].ebs[0].volume_type == "gp3"
    error_message = "Default volume_type must be gp3"
  }

  assert {
    condition     = aws_launch_template.this.block_device_mappings[0].ebs[0].delete_on_termination == "true"
    error_message = "Root volume must delete on termination"
  }
}

run "monitoring_disabled_by_default" {
  command = plan

  assert {
    condition     = aws_launch_template.this.monitoring[0].enabled == false
    error_message = "Detailed monitoring must default to off (cost)"
  }
}

run "user_data_base64_encoded_when_set" {
  command = plan

  variables {
    user_data = "#!/bin/bash\necho hello"
  }

  assert {
    condition     = aws_launch_template.this.user_data == base64encode("#!/bin/bash\necho hello")
    error_message = "user_data must be base64 encoded when provided"
  }
}

run "user_data_null_when_unset" {
  command = plan

  assert {
    condition     = aws_launch_template.this.user_data == null
    error_message = "user_data must be null when var.user_data is null"
  }
}

run "instance_and_volume_tagged" {
  command = plan

  variables {
    tags = { Environment = "test", Application = "demo" }
  }

  assert {
    condition = length([
      for ts in aws_launch_template.this.tag_specifications : ts
      if ts.resource_type == "instance"
    ]) == 1
    error_message = "Instances launched from LT must receive tags"
  }

  assert {
    condition = length([
      for ts in aws_launch_template.this.tag_specifications : ts
      if ts.resource_type == "volume"
    ]) == 1
    error_message = "Volumes launched from LT must receive tags"
  }
}
