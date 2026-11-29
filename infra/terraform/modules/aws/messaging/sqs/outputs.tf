output "queue_id" {
  description = "URL of the main SQS queue"
  value       = aws_sqs_queue.main.id
}

output "queue_arn" {
  description = "ARN of the main SQS queue"
  value       = aws_sqs_queue.main.arn
}

output "queue_name" {
  description = "Name of the main SQS queue"
  value       = aws_sqs_queue.main.name
}

output "queue_url" {
  description = "URL of the main SQS queue"
  value       = aws_sqs_queue.main.url
}

output "dlq_id" {
  description = "URL of the DLQ"
  value       = aws_sqs_queue.dlq.id
}

output "dlq_arn" {
  description = "ARN of the DLQ"
  value       = aws_sqs_queue.dlq.arn
}

output "dlq_name" {
  description = "Name of the DLQ"
  value       = aws_sqs_queue.dlq.name
}

output "dlq_url" {
  description = "URL of the DLQ"
  value       = aws_sqs_queue.dlq.url
}