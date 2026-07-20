###############################################################################
# Primary outputs (id + arn)
###############################################################################

output "id" {
 description = "The state machine id. Step Functions has no separate short-form id — the ARN IS the id (identical to the arn output)."
 value = aws_sfn_state_machine.this.id
}

output "arn" {
 description = <<EOT
ARN of the state machine (arn:aws:states:<region>:<account>:stateMachine:<name>)
— cross-resource reference type. Consumed by terraform-aws-eventbridge (rule
target), terraform-aws-iam-policy (states:StartExecution resource), and any
Lambda/API Gateway caller that invokes this workflow.
EOT
 value = aws_sfn_state_machine.this.arn
}

###############################################################################
# State machine attributes
###############################################################################

output "name" {
 description = "The state machine name. Consumed by tagging, monitoring, and dashboards keyed on name."
 value = aws_sfn_state_machine.this.name
}

output "status" {
 description = "Current status of the state machine: ACTIVE or DELETING. Consumed by health checks / drift detection."
 value = aws_sfn_state_machine.this.status
}

output "creation_date" {
 description = "Timestamp the state machine was created. Consumed by audit trails."
 value = aws_sfn_state_machine.this.creation_date
}

output "revision_id" {
 description = "Revision id of the state machine's definition/role_arn/configuration, incremented on every update. Consumed for optimistic-concurrency checks against out-of-band changes."
 value = aws_sfn_state_machine.this.revision_id
}

output "state_machine_version_arn" {
 description = <<EOT
Version-qualified ARN of the most recently published version
(…:stateMachine:<name>:<version>). Empty unless publish = true. Consumed by
callers that pin an execution to an immutable published version rather than
the mutable $LATEST.
EOT
 value = aws_sfn_state_machine.this.state_machine_version_arn
}

###############################################################################
# Child collection — activities (maps keyed by the caller's stable key)
###############################################################################

output "activity_ids" {
 description = "Map of activity key => id. Identical to activity_arns — Step Functions has no separate short-form id for activities."
 value = { for k, a in aws_sfn_activity.this: k => a.id }
}

output "activity_arns" {
 description = "Map of activity key => ARN (arn:aws:states:<region>:<account>:activity:<name>). Consumed by worker processes that long-poll GetActivityTask and by the ASL definition's Task-state Resource field."
 value = { for k, a in aws_sfn_activity.this: k => a.arn }
}

output "activity_names" {
 description = "Map of activity key => name."
 value = { for k, a in aws_sfn_activity.this: k => a.name }
}

###############################################################################
# Tags
###############################################################################

output "tags_all" {
 description = "All tags on the state machine, including those inherited from provider default_tags (resource tags win on key conflict)."
 value = aws_sfn_state_machine.this.tags_all
}
