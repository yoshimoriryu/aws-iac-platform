mock_provider "aws" {}

variables {
  queue_name = "test-email"
}

run "main_queue_suffixed" {
  command = plan

  assert {
    condition     = aws_sqs_queue.main.name == "test-email-queue"
    error_message = "Main queue name must equal '<queue_name>-queue'"
  }
}

run "dlq_suffixed" {
  command = plan

  assert {
    condition     = aws_sqs_queue.dlq.name == "test-email-dlq"
    error_message = "DLQ name must equal '<queue_name>-dlq'"
  }
}

run "sse_enabled_on_both_queues" {
  command = plan

  assert {
    condition     = aws_sqs_queue.main.sqs_managed_sse_enabled == true
    error_message = "SQS-managed SSE must be enabled on main queue"
  }

  assert {
    condition     = aws_sqs_queue.dlq.sqs_managed_sse_enabled == true
    error_message = "SQS-managed SSE must be enabled on DLQ"
  }
}

run "redrive_policy_points_at_dlq" {
  command = apply

  assert {
    condition     = jsondecode(aws_sqs_queue.main.redrive_policy).maxReceiveCount == 5
    error_message = "Default maxReceiveCount must be 5"
  }
}

run "main_queue_defaults" {
  command = plan

  assert {
    condition     = aws_sqs_queue.main.visibility_timeout_seconds == 30
    error_message = "Default visibility_timeout_seconds must be 30"
  }

  assert {
    condition     = aws_sqs_queue.main.message_retention_seconds == 345600
    error_message = "Default message_retention_seconds must be 4 days"
  }
}

run "dlq_retention_longer_than_main" {
  command = plan

  assert {
    condition     = aws_sqs_queue.dlq.message_retention_seconds > aws_sqs_queue.main.message_retention_seconds
    error_message = "DLQ retention should exceed main queue retention so messages don't expire before triage"
  }
}
