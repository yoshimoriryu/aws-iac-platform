mock_provider "aws" {}

variables {
  secret_name   = "test/app/secret"
  secret_string = "{\"DB_PASSWORD\":\"test-pw\"}"
}

run "secret_name_passed_through" {
  command = plan

  assert {
    condition     = aws_secretsmanager_secret.this.name == "test/app/secret"
    error_message = "secret name must equal var.secret_name"
  }
}

run "recovery_window_defaults_seven_days" {
  command = plan

  assert {
    condition     = aws_secretsmanager_secret.this.recovery_window_in_days == 7
    error_message = "recovery_window_in_days must default to 7 (prevents accidental immediate deletion)"
  }
}

run "secret_version_wired_to_secret" {
  command = apply

  assert {
    condition     = aws_secretsmanager_secret_version.this.secret_id == aws_secretsmanager_secret.this.id
    error_message = "Secret version must point at the created secret"
  }
}

run "secret_string_passed_through" {
  command = plan

  assert {
    condition     = aws_secretsmanager_secret_version.this.secret_string == var.secret_string
    error_message = "secret_string must equal var.secret_string"
  }
}
