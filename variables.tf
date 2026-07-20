###############################################################################
# Identity
###############################################################################

variable "name" {
 description = <<EOT
Name of the state machine. FORCE-NEW — changing this destroys and recreates the
state machine (and its execution history). Must contain only 0-9, A-Z, a-z, -,
and _ (1-80 characters) — the same restricted charset CloudWatch Logs requires
for correlated log-group naming. Mutually exclusive with name_prefix. Leave
null to let name_prefix or the provider generate a unique name.
EOT
 type = string
 default = null

 validation {
 condition = var.name == null || can(regex("^[0-9A-Za-z_-]{1,80}$", var.name))
 error_message = "name must be 1-80 characters and contain only 0-9, A-Z, a-z, - and _."
 }

 validation {
 condition = !(var.name != null && var.name_prefix != null)
 error_message = "Set at most one of name or name_prefix; they are mutually exclusive."
 }
}

variable "name_prefix" {
 description = <<EOT
Creates a unique state machine name beginning with this prefix. FORCE-NEW.
Conflicts with name. Prefer name_prefix for generated/ephemeral state machines
so plans never collide on a hard-coded name.
EOT
 type = string
 default = null
}

###############################################################################
# Required arguments
###############################################################################

variable "role_arn" {
 description = <<EOT
ARN of the IAM execution role Step Functions assumes to run this state
machine. REQUIRED. This module does NOT create the role — wire it from
terraform-aws-iam-role (arn output); its trust policy must allow
states.amazonaws.com to sts:AssumeRole.

IMPORTANT — iam:PassRole: the Terraform identity applying this module must
hold iam:PassRole scoped to THIS exact role ARN, ideally with the condition
iam:PassedToService = "states.amazonaws.com". Without it the very first apply
fails with AccessDenied on iam:PassRole (not on any states:* action) — this is
the single most common Step-Functions-via-Terraform failure. Never wildcard
the PassRole resource.

TRANSITIVE-PERMISSIONS GOTCHA: the IAM actions above only cover what Terraform
needs to CREATE this resource. They say nothing about what the state machine
can DO once it runs. At execution time, Step Functions assumes this role and
uses ITS OWN permissions — not the Terraform executor's — to carry out every
Task state in the ASL definition (lambda:InvokeFunction, ecs:RunTask + a
second/distinct iam:PassRole for the ECS task role, sns:Publish,
dynamodb:PutItem, states:StartExecution for nested workflows, xray:PutTrace*
when tracing is enabled, logs:* when logging is enabled, etc.). This module
has no visibility into the definition string, so it cannot validate or even
warn about a missing execution-role permission. Author the full downstream
policy in terraform-aws-iam-role / terraform-aws-iam-policy alongside the ASL
definition at the call site.
EOT
 type = string

 validation {
 condition = can(regex("^arn:aws[a-zA-Z-]*:iam::[0-9]{12}:role/.+", var.role_arn))
 error_message = "role_arn must be a valid IAM role ARN (arn:aws:iam::<account>:role/<name>)."
 }
}

variable "definition" {
 description = <<EOT
Amazon States Language (ASL) definition of the state machine, as a JSON
string. REQUIRED. Treated as an opaque value — this module does not parse,
type, or validate ASL service integrations (Task/Map/Parallel/Choice states
evolve too fast for a stable object() schema). Prefer jsonencode() on a
structured local, or templatefile(), in the calling root module to keep plans
deterministic — raw heredoc JSON is prone to noisy whitespace/key-order diffs.
Any Lambda/ECS/SNS/SQS/DynamoDB/nested-state-machine ARN the definition
invokes must be separately authorized on role_arn's policy (see role_arn).
EOT
 type = string
}

###############################################################################
# Type & versioning — immutable / lifecycle
###############################################################################

variable "type" {
 description = <<EOT
Workflow type. FORCE-NEW — changing STANDARD <-> EXPRESS destroys and
recreates the state machine and its execution history; there is no in-place
migration. Choose deliberately at design time.

 - STANDARD (default): exactly-once semantics, executions up to 1 year, full
 execution history via API/console for 90 days, supports aws_sfn_activity,
 Distributed Map, and.sync/.waitForTaskToken integration patterns. The
 safer default for long-running, auditable, regulated workflows (payment
 processing, human-approval steps, EMR orchestration).
 - EXPRESS: at-least-once (async) or at-most-once (sync) semantics,
 executions up to 5 minutes, NO API/console execution history (must enable
 logging_configuration to retain any record), does NOT support
 aws_sfn_activity, Distributed Map, or.sync/.waitForTaskToken. Fits
 high-volume, short-duration, idempotent workloads.

Valid values: STANDARD, EXPRESS.
EOT
 type = string
 default = "STANDARD"

 validation {
 condition = contains(["STANDARD", "EXPRESS"], var.type)
 error_message = "type must be one of: STANDARD, EXPRESS."
 }
}

variable "publish" {
 description = <<EOT
Whether to publish an immutable version of the state machine on every apply
that changes definition, role_arn, or a config block. Defaults to false.
Version count grows unbounded over the resource's lifetime with no built-in
pruning — consider a documented cleanup process if enabled long-term. Wire
the state_machine_version_arn output to callers that need to pin an
execution to an immutable version rather than the mutable $LATEST.
EOT
 type = bool
 default = false
}

###############################################################################
# Child collection — activities (STANDARD only; for_each over caller-keyed map)
###############################################################################

variable "activities" {
 description = <<EOT
Long-polled Activity workers, keyed by a stable caller name. Each entry is one
aws_sfn_activity for a Task state with Resource =
"arn:aws:states:::activity:...". Defaults to {} (none).

STANDARD-ONLY: activities are not supported by EXPRESS state machines. Terraform
cannot inspect the ASL definition string to know which activities it
references, so this module does NOT hard-block pairing activities with
type = "EXPRESS" — doing so fails silently at EXECUTION time, not at plan/apply
time. Only populate this map for a STANDARD state machine.

Per-activity fields:
 - name: (Optional) defaults to the map key.
 1-80 chars, 0-9/A-Z/a-z/-/_ only.
 - kms_key_arn: (Optional) customer-managed KMS key
 (alias, alias ARN, key ID, or key ARN)
 encrypting this activity's task input.
 Null (default) uses the AWS-owned key.
 - kms_data_key_reuse_period_seconds: (Optional) 60-900. Only applied when
 kms_key_arn is set.
 - tags: (Optional) merged over module tags.
EOT
 type = map(object({
 name = optional(string)
 kms_key_arn = optional(string)
 kms_data_key_reuse_period_seconds = optional(number)
 tags = optional(map(string), {})
 }))
 default = {}

 validation {
 condition = alltrue([
 for k, v in var.activities: v.name == null || can(regex("^[0-9A-Za-z_-]{1,80}$", v.name))
 ])
 error_message = "Each activity name must be 1-80 characters and contain only 0-9, A-Z, a-z, - and _."
 }

 validation {
 condition = alltrue([
 for k, v in var.activities:
 v.kms_data_key_reuse_period_seconds == null || (v.kms_data_key_reuse_period_seconds >= 60 && v.kms_data_key_reuse_period_seconds <= 900)
 ])
 error_message = "Each activity's kms_data_key_reuse_period_seconds must be between 60 and 900 seconds."
 }
}

###############################################################################
# Encryption at rest (KMS) — applies to the state machine and every activity
#
# Step Functions always encrypts data at rest with an AWS-owned key; this is
# not a real opt-out (SCOPE.md). Supplying kms_key_arn layers a second,
# customer-managed, auditable key on top. The same discriminator pattern is
# rendered for the state machine and for every entry in var.activities (each
# activity may use a different CMK via its own kms_key_arn field).
###############################################################################

variable "kms_key_arn" {
 description = <<EOT
Alias, alias ARN, key ID, or key ARN of a symmetric customer-managed KMS key
used to encrypt the state machine's execution history and definition at rest.
Wire from terraform-aws-kms (arn). Null (default) uses the AWS-owned key
(encryption_configuration.type = AWS_OWNED_KEY) — still encrypted, just not
customer-controlled/auditable. Setting this switches
encryption_configuration.type to CUSTOMER_MANAGED_KMS_KEY. The CMK's key
policy must separately grant both the execution role (role_arn) and, when
logging_configuration is enabled, the delivery.logs.amazonaws.com service
principal kms:Decrypt/kms:GenerateDataKey — the Terraform identity's
permissions are not sufficient at execution time.
EOT
 type = string
 default = null
}

variable "kms_data_key_reuse_period_seconds" {
 description = <<EOT
Maximum duration (seconds) Step Functions may reuse a data key generated from
kms_key_arn before calling KMS GenerateDataKey again. 60-900. Only applied
when kms_key_arn is set (ignored for the AWS-owned key). Null (default) lets
the AWS API apply its own default.
EOT
 type = number
 default = null

 validation {
 condition = var.kms_data_key_reuse_period_seconds == null || (var.kms_data_key_reuse_period_seconds >= 60 && var.kms_data_key_reuse_period_seconds <= 900)
 error_message = "kms_data_key_reuse_period_seconds must be between 60 and 900."
 }
}

###############################################################################
# Logging (CloudWatch Logs) — secure by default
###############################################################################

variable "enable_logging" {
 description = <<EOT
Whether to emit execution history to a CloudWatch Logs log group via
logging_configuration. Defaults to true (secure baseline — regulated
workflows should retain execution history, and EXPRESS state machines have NO
other durable execution record). Set false only with a documented exception;
doing so omits logging_configuration entirely, equivalent to level = OFF.
Requires log_destination_arn when true.
EOT
 type = bool
 default = true

 validation {
 condition = !var.enable_logging || var.log_destination_arn != null
 error_message = "log_destination_arn is required when enable_logging is true."
 }
}

variable "log_destination_arn" {
 description = <<EOT
ARN of the CloudWatch Log Group to receive execution history when
enable_logging is true. Wire from terraform-aws-cloudwatch-log-group (arn
output) — supply the BARE log group ARN; the Step Functions API requires the
destination ARN to end in ":*", and this module appends that suffix
internally (idempotent if you already included it). The log group's resource
policy must separately grant states.amazonaws.com write access — this module
does not create or manage that policy. Null (default) when enable_logging is
false.
EOT
 type = string
 default = null
}

variable "logging_level" {
 description = <<EOT
Category of execution history events logged when enable_logging is true.
Closed enum: ALL (default — every state transition, the secure baseline
for auditability), ERROR (failed executions only), FATAL (only executions
that failed due to unhandled errors), OFF (no events; equivalent to disabling
logging_configuration — prefer enable_logging = false instead of setting this
to OFF).
EOT
 type = string
 default = "ALL"

 validation {
 condition = contains(["ALL", "ERROR", "FATAL", "OFF"], var.logging_level)
 error_message = "logging_level must be one of: ALL, ERROR, FATAL, OFF."
 }
}

variable "logging_include_execution_data" {
 description = <<EOT
Whether logged events include the full state input/output payload. Defaults
to true so execution history is auditable end to end.

PII CALLOUT: because this logs full state input/output to CloudWatch Logs,
any state machine whose ASL definition passes member/borrower PII through
state input/output should set this to false, or ensure the target log group
(log_destination_arn) is access-controlled and retention-managed to the same
standard as any other PII-bearing log stream. Defaults to true for
auditability — flip per our data-classification policy for the specific
workflow.
EOT
 type = bool
 default = true
}

###############################################################################
# Tracing (X-Ray) — secure by default
###############################################################################

variable "enable_tracing" {
 description = <<EOT
Whether to enable AWS X-Ray tracing (tracing_configuration.enabled). Defaults
to true (secure baseline for distributed-workflow observability). Set
false to opt out (e.g. cost-sensitive high-volume EXPRESS workloads that
already have equivalent tracing downstream) — document the observability
tradeoff. Enabling this alone grants nothing: the execution role (role_arn)
must separately hold X-Ray write permissions (xray:PutTraceSegments,
xray:PutTelemetryRecords, xray:GetSamplingRules, xray:GetSamplingTargets) or
tracing silently produces no data.
EOT
 type = bool
 default = true
}

###############################################################################
# Universal tail
###############################################################################

variable "tags" {
 description = <<EOT
A map of tags to assign to all taggable resources created by this module —
the state machine and every aws_sfn_activity in var.activities. These merge
with provider-level default_tags; resource tags win on key conflict.
Per-activity tags (activities[*].tags) merge over these. The computed
tags_all output reflects the merged set on the state machine.
EOT
 type = map(string)
 default = {}
}

variable "timeouts" {
 description = "Optional Terraform operation timeouts for the state machine (e.g. { create = \"10m\" }). Provider defaults: create 5m, update 1m, delete 5m."
 type = object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 })
 default = {}
}
