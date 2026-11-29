mock_provider "aws" {}

variables {
  instance_name      = "test-instance"
  ami_id             = "ami-0123456789abcdef0"
  instance_type      = "t3.micro"
  subnet_id          = "subnet-mock-1"
  security_group_ids = ["sg-mock-1"]
}

run "name_tag_matches_var" {
  command = plan

  assert {
    condition     = aws_instance.app_server.tags["Name"] == "test-instance"
    error_message = "Name tag must equal var.instance_name"
  }
}

run "ami_passed_through" {
  command = plan

  assert {
    condition     = aws_instance.app_server.ami == "ami-0123456789abcdef0"
    error_message = "ami must equal var.ami_id"
  }
}

run "instance_type_passed_through" {
  command = plan

  assert {
    condition     = aws_instance.app_server.instance_type == "t3.micro"
    error_message = "instance_type must equal var.instance_type"
  }
}

run "subnet_id_passed_through" {
  command = plan

  assert {
    condition     = aws_instance.app_server.subnet_id == "subnet-mock-1"
    error_message = "subnet_id must equal var.subnet_id"
  }
}

run "security_groups_passed_through" {
  command = plan

  variables {
    security_group_ids = ["sg-mock-1", "sg-mock-2"]
  }

  assert {
    condition     = length(aws_instance.app_server.vpc_security_group_ids) == 2
    error_message = "vpc_security_group_ids must contain all provided SGs"
  }

  assert {
    condition = alltrue([
      contains(aws_instance.app_server.vpc_security_group_ids, "sg-mock-1"),
      contains(aws_instance.app_server.vpc_security_group_ids, "sg-mock-2"),
    ])
    error_message = "vpc_security_group_ids must contain exactly the provided SG IDs"
  }
}

run "source_dest_check_defaults_true" {
  command = plan

  assert {
    condition     = aws_instance.app_server.source_dest_check == true
    error_message = "source_dest_check must default to true (only NAT instances should disable it)"
  }
}

run "associate_public_ip_defaults_false" {
  command = plan

  assert {
    condition     = aws_instance.app_server.associate_public_ip_address == false
    error_message = "associate_public_ip_address must default to false (private-by-default)"
  }
}

run "iam_instance_profile_defaults_empty" {
  command = plan

  assert {
    condition     = aws_instance.app_server.iam_instance_profile == ""
    error_message = "iam_instance_profile must default to empty string"
  }
}

run "nat_style_overrides_apply" {
  command = plan

  variables {
    instance_name               = "test-nat"
    source_dest_check           = false
    associate_public_ip_address = true
  }

  assert {
    condition     = aws_instance.app_server.source_dest_check == false
    error_message = "NAT instance must be able to disable source_dest_check"
  }

  assert {
    condition     = aws_instance.app_server.associate_public_ip_address == true
    error_message = "NAT instance must be able to associate public IP"
  }
}

run "iam_instance_profile_set_when_provided" {
  command = plan

  variables {
    iam_instance_profile_name = "test-profile-1"
  }

  assert {
    condition     = aws_instance.app_server.iam_instance_profile == "test-profile-1"
    error_message = "iam_instance_profile must equal var.iam_instance_profile_name when set"
  }
}
