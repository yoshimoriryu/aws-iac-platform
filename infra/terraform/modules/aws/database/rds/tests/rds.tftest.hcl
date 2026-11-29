mock_provider "aws" {}

variables {
  identifier             = "test-rds"
  subnet_group_name      = "test-rds-subnet-group"
  subnet_ids             = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef0"]
  parameter_group_name   = "test-rds-pg"
  parameter_group_family = "mysql8.0"
  engine                 = "mysql"
  engine_version         = "8.0"
  db_name                = "appdb"
  username               = "admin"
  password               = "CHANGE_ME"
  security_group_ids     = ["sg-0123456789abcdef0"]
}

run "identifier_and_engine_passed_through" {
  command = plan

  assert {
    condition     = aws_db_instance.this.identifier == "test-rds"
    error_message = "RDS identifier must equal var.identifier"
  }

  assert {
    condition     = aws_db_instance.this.engine == "mysql"
    error_message = "RDS engine must equal var.engine"
  }
}

run "storage_encrypted_always" {
  command = plan

  assert {
    condition     = aws_db_instance.this.storage_encrypted == true
    error_message = "Storage encryption must always be on, regardless of vars"
  }
}

run "not_publicly_accessible" {
  command = plan

  assert {
    condition     = aws_db_instance.this.publicly_accessible == false
    error_message = "publicly_accessible must always be false"
  }
}

run "deletion_protection_on_by_default" {
  command = plan

  assert {
    condition     = aws_db_instance.this.deletion_protection == true
    error_message = "deletion_protection must default to true (production safety)"
  }
}

run "final_snapshot_kept_by_default" {
  command = plan

  assert {
    condition     = aws_db_instance.this.skip_final_snapshot == false
    error_message = "skip_final_snapshot must default to false (preserve data on destroy)"
  }
}

run "multi_az_off_by_default" {
  command = plan

  assert {
    condition     = aws_db_instance.this.multi_az == false
    error_message = "multi_az must default to false; envs opt in for prod"
  }
}

run "subnet_group_and_parameter_group_wired" {
  command = plan

  assert {
    condition     = aws_db_instance.this.db_subnet_group_name == aws_db_subnet_group.this.name
    error_message = "RDS must reference its own subnet group"
  }

  assert {
    condition     = aws_db_instance.this.parameter_group_name == aws_db_parameter_group.this.name
    error_message = "RDS must reference its own parameter group"
  }
}

run "parameters_applied" {
  command = plan

  variables {
    parameters = [
      { name = "max_connections", value = "200" },
      { name = "slow_query_log", value = "1" },
    ]
  }

  assert {
    condition     = length(aws_db_parameter_group.this.parameter) == 2
    error_message = "All var.parameters entries must appear in parameter group"
  }
}
