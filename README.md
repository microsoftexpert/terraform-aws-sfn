# 🟧 AWS **Step Functions** Terraform Module

> **Secure-by-default AWS Step Functions state machine** — the state machine keystone plus its optional long-polled Activity workers, from a single composite call. CloudWatch Logs execution history and X-Ray tracing both **on** by default, with a customer-managed KMS layer available for regulated PII/privacy-regulation workloads. Built for the AWS provider **v6.x**.

![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.12-7B42BC)
![aws](https://img.shields.io/badge/aws-6.x-FF9900)
![module](https://img.shields.io/badge/module-v1.0.0-1F6FEB)
![type](https://img.shields.io/badge/type-composite-8957E5)
![resources](https://img.shields.io/badge/resources-2-2E7D32)

---

## 🧩 Overview

- ⚙️ Provisions an **`aws_sfn_state_machine`** keystone — STANDARD (default) or EXPRESS — plus its optional **`aws_sfn_activity`** long-polled workers, one composite call, one versioned, logged, traced workflow.
- 🔑 **Execution role is a required input** (`role_arn`) — never created here. The variable description makes the mandatory **`iam:PassRole`** grant, and the separate **transitive-permissions gotcha** (the role's own policy must cover every downstream action the ASL definition invokes), impossible to miss.
- 📜 **`definition` is accepted as an opaque ASL JSON string** — Task/Map/Parallel/Choice states evolve too fast for a stable `object` schema. Callers own the ASL, typically via `jsonencode` on a structured `local`.
- 📝 **CloudWatch Logs execution history ON by default** (`level = "ALL"`, `include_execution_data = true`) — with an explicit **PII opt-out** (`logging_include_execution_data = false`) for workflows whose state input/output may carry member/borrower data.
- 🔭 **X-Ray tracing ON by default** (`tracing_configuration.enabled = true`) for distributed-workflow observability.
- 🔐 **Encryption at rest is unconditional** (Step Functions always encrypts) — `kms_key_arn` layers a customer-managed key on top of the AWS-owned default, for both the state machine and every activity.
- 🧵 **Activities are a `for_each` child collection**, each independently named, tagged, and optionally CMK-encrypted — **STANDARD workflows only**; pairing an activity with an EXPRESS state machine fails at *execution* time, not plan/apply time, so the module documents rather than blocks this.
- 🏷️ **Universal tagging** — `var.tags` flows to the state machine and every activity; `tags_all` surfaced as an output.
- 🆔 **`id` and `arn` are identical** for both resource types — Step Functions has no separate short-form id; the ARN *is* the id.

> 💡 **Why it matters:** Step Functions is the orchestration backbone for multi-step, auditable business processes — loan-document workflows, human-approval steps, batch ETL pipelines. Getting `iam:PassRole`, execution-history logging, and the PII-in-logs tradeoff right from a single module keeps a regulated FI's orchestration layer both operable and auditable from day one.

---

## ❤️ Support this project

If these Terraform modules have been helpful to you or your organization, I'd appreciate your support in any of the following ways:

- ⭐ **Star this repository** to help others discover this Terraform module.
- 🤝 **Connect with me on LinkedIn:** [linkedin.com/in/microsoftexpert](https://www.linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee:** [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

Whether it's a star, a professional connection, or a coffee, every gesture helps keep these modules actively maintained and continually improving. Thank you for being part of the community!

---

## 🗺️ Where this fits in the family

`terraform-aws-sfn` is a **consumer** module: it wires an execution role, a log destination, and an encryption key from upstream foundations, treats every downstream integration target (Lambda, ECS, SNS, SQS, DynamoDB, nested state machines) as an opaque ARN embedded in the caller-supplied ASL `definition`, and emits an `arn` that invokers and event rules target.

```mermaid
flowchart LR
 iam["terraform-aws-iam-role<br/>execution role"]
 cwlg["terraform-aws-cloudwatch-log-group<br/>log_destination_arn"]
 kms["terraform-aws-kms<br/>kms_key_arn"]
 sfn["terraform-aws-sfn"]
 targets["Lambda / ECS / SNS / SQS /<br/>DynamoDB / nested state machines<br/>(ASL Task-state targets)"]
 eb["terraform-aws-eventbridge<br/>(rule target)"]
 pol["terraform-aws-iam-policy<br/>(states:StartExecution resource)"]
 callers["API Gateway / Lambda<br/>(callers)"]

 iam -->|"role_arn + iam:PassRole"| sfn
 cwlg -.->|"log_destination_arn"| sfn
 kms -.->|"kms_key_arn"| sfn
 sfn -.->|"activity arn embedded in definition"| targets
 targets -.->|"invoked at runtime via role_arn's OWN policy"| sfn
 sfn -->|"arn"| eb
 sfn -->|"arn"| pol
 callers -->|"states:StartExecution"| sfn

 style sfn fill:#FF9900,color:#fff,stroke:#cc7a00,stroke-width:2px
```

---

## 🧬 What this module builds

```mermaid
flowchart TB
 subgraph SFNMOD["terraform-aws-sfn"]
 sm["aws_sfn_state_machine.this<br/>(keystone)"]
 act["aws_sfn_activity.this<br/>for_each activities"]
 end

 act -.->|"arn referenced inside definition's<br/>Task-state Resource (caller wires this)"| sm

 style sm fill:#FF9900,color:#fff,stroke:#cc7a00,stroke-width:2px
```

| Resource | Role | Cardinality | Taggable |
|---|---|---|---|
| `aws_sfn_state_machine.this` | Keystone workflow (STANDARD or EXPRESS) | 1 | ✅ |
| `aws_sfn_activity.this` | Long-polled workers (STANDARD only) | per `activities` entry | ✅ |

> ℹ️ Both resource types are taggable in the v6 provider schema — this is a simpler tagging surface than most composites, since neither resource has an untaggable sibling sub-resource.

---

## ✅ Provider / Versions

| Requirement | Version |
|---|---|
| Terraform | `>= 1.12.0` |
| `hashicorp/aws` | `>= 6.0, < 7.0` |

No `provider {}` block is declared inside the module — the caller's configured provider (region, credentials, `default_tags`) is inherited. Credentials resolve through the standard AWS chain (env → SSO/shared credentials → `assume_role` → instance profile / IRSA → OIDC) at the root/pipeline level; there are no credential variables.

---

## 🔑 Required IAM Permissions

Least-privilege actions the **Terraform execution identity** needs to create, read, update, and delete everything this module manages. This is distinct from — and must not be confused with — the **state machine execution role** (`role_arn`), a separate runtime identity assumed by the Step Functions *service* itself.

| Action | Required for | Notes |
|---|---|---|
| `states:CreateStateMachine`, `states:DescribeStateMachine`, `states:UpdateStateMachine`, `states:DeleteStateMachine`, `states:ListStateMachines` | State machine lifecycle | Core CRUD |
| `states:CreateActivity`, `states:DescribeActivity`, `states:DeleteActivity`, `states:ListActivities` | Activity lifecycle | Only when `activities` is non-empty |
| `states:TagResource`, `states:UntagResource`, `states:ListTagsForResource` | Tagging | Both resource types |
| `states:PublishStateMachineVersion` | Immutable versions | Only when `publish = true` |
| `kms:DescribeKey` | Validates a customer-managed key exists/is enabled | Only when `kms_key_arn` is supplied |
| **`iam:PassRole`** (scoped to the exact `role_arn`, ideally with condition `iam:PassedToService = "states.amazonaws.com"`) | **Passing the execution role to Step Functions on every create/update** | **MANDATORY.** `aws_sfn_state_machine.this` cannot be created or updated without this — missing it fails the very first apply with `AccessDenied` on `iam:PassRole`, not on any `states:*` action. Never wildcard the resource. |

> ⚠️ **`iam:PassRole` is the single most common cause of first-apply failure for this module.** Grant it narrowly to the specific execution-role ARN(s) this module is expected to pass — never `Resource: "*"`.

### Transitive-permissions gotcha (execution role, not Terraform identity)

The IAM actions above only cover what Terraform needs to **create** the state machine resource. They say **nothing** about what the state machine can **do** once it runs. At execution time, Step Functions assumes `role_arn` and uses **that role's own permissions** — not the Terraform executor's — to carry out every `Task` state in the ASL `definition`: `lambda:InvokeFunction`, `ecs:RunTask` plus a **second, distinct** `iam:PassRole` for the ECS task role, `sns:Publish`, `dynamodb:PutItem`, `states:StartExecution` for nested workflows, `xray:PutTraceSegments`/`xray:PutTelemetryRecords` when tracing is enabled, CloudWatch Logs write access when logging is enabled, and so on. **This module has no visibility into the `definition` string** — it is treated as an opaque value — so it cannot scope, validate, or even warn about a missing execution-role permission. Author the full downstream policy in `terraform-aws-iam-role` / `terraform-aws-iam-policy` alongside the ASL definition at the call site — this is the same class of gotcha as CodePipeline/CloudFormation service roles.

---

## 📋 AWS Prerequisites

- **No service-linked role** required for Step Functions state machines or activities.
- **STANDARD vs EXPRESS is an immutable, foundational choice** (`type` is FORCE-NEW). Choose deliberately at design time:

 | | STANDARD (default) | EXPRESS |
 |---|---|---|
 | Max execution duration | Up to 1 year | Up to 5 minutes |
 | Execution semantics | Exactly-once | Asynchronous: at-least-once; Synchronous: at-most-once |
 | Execution history | Full history via API/console for 90 days post-completion | No API/console history; `logging_configuration` is the only way to retain any execution record |
 | Pricing | Per state transition | Per execution count + duration + memory consumed |
 | `aws_sfn_activity` (long-polled workers) | **Supported** | **Not supported** |
 | Distributed Map state | Supported | Not supported |
 | `.sync` / `.waitForTaskToken` service integration patterns | Supported | **Not supported** |
 | Best fit | Long-running, auditable, non-idempotent workflows (payment processing, human-approval steps, EMR orchestration) | High-volume, short-duration, idempotent workloads (IoT ingestion, streaming transforms, synchronous API-backed workflows) |

- **Logging requires a resource policy grant on the log group, not just `logging_configuration`.** The CloudWatch Log Group must allow the `states.amazonaws.com` service principal to write to it, and `log_destination` must end in `:*` — this module appends the suffix automatically, but the log group's resource policy is `terraform-aws-cloudwatch-log-group`'s concern, not this module's.
- **X-Ray tracing requires the execution role to hold X-Ray write permissions** (`xray:PutTraceSegments`, `xray:PutTelemetryRecords`, `xray:GetSamplingRules`, `xray:GetSamplingTargets`) — `tracing_configuration.enabled = true` alone grants the role nothing.
- **Quotas:** execution start-rate and state-transition-rate quotas are Region-specific and adjustable via Service Quotas; confirm headroom for high-throughput EXPRESS workloads before go-live. Activities are capped per-account/Region (soft limit, raisable).
- **Encryption:** `encryption_configuration.type = "AWS_OWNED_KEY"` (no CMK) is the always-on default; supplying `kms_key_arn` switches to `CUSTOMER_MANAGED_KMS_KEY`. The CMK's key policy must separately grant the execution role, and (when logging is enabled) the `delivery.logs.amazonaws.com` service principal, permission to use the key — otherwise executions fail at runtime with a KMS access-denied error, not at apply time.

---

## 📁 Module Structure

```
terraform-aws-sfn/
├── providers.tf # terraform{} + required_providers (aws >= 6.0, < 7.0); no provider block
├── variables.tf # name, role_arn, definition, type, publish, activities, encryption/logging/tracing, tags, timeouts
├── main.tf # locals + aws_sfn_state_machine.this + aws_sfn_activity.this (for_each)
├── outputs.tf # id + arn first, state machine attrs, activity maps, tags_all
├── README.md # this file
└── SCOPE.md # in/out-of-scope, Consumes/Emits, IAM, prerequisites, gotchas
```

---

## ⚙️ Quick Start

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "casey-loan-intake"
  role_arn = module.sfn_exec_role.arn # terraform-aws-iam-role (trusts states.amazonaws.com)

  definition = jsonencode({
    Comment = "Loan intake orchestration"
    StartAt = "ValidateDocument"
    States = {
      ValidateDocument = {
        Type     = "Task"
        Resource = module.validate_fn.arn # terraform-aws-lambda
        End      = true
      }
    }
  })

  log_destination_arn = module.sfn_log_group.arn # terraform-aws-cloudwatch-log-group

  tags = { Environment = "prod", App = "lending" }
}
```

> ⚠️ The Terraform identity must have `iam:PassRole` on `module.sfn_exec_role.arn` (condition `iam:PassedToService = "states.amazonaws.com"`), or the first apply fails on PassRole. Pin the source with `?ref=v1.0.0` — never a branch.

---

## 🔌 Cross-Module Contract

### Consumes

| Input | Type | Source module |
|---|---|---|
| `role_arn` | `string` (ARN, **required**) | `terraform-aws-iam-role` (execution role) |
| `log_destination_arn` | `string` (ARN, required when `enable_logging = true`) | `terraform-aws-cloudwatch-log-group` |
| `kms_key_arn` | `string` (ARN, optional) | `terraform-aws-kms` |
| `activities[*].kms_key_arn` | `string` (ARN, optional) | `terraform-aws-kms` |
| `definition` | `string` (opaque ASL JSON) | caller-authored; embeds ARNs from `terraform-aws-lambda`, `terraform-aws-ecs-service`, `terraform-aws-sns`, `terraform-aws-sqs`, `terraform-aws-dynamodb`, this module's own `activity_arns`, etc. |

### Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | State machine id (= arn) | Modules/callers referencing this state machine by id |
| `arn` | State machine ARN (`arn:aws:states:<region>:<account>:stateMachine:<name>`) | `terraform-aws-eventbridge` (rule target), `terraform-aws-iam-policy` (`states:StartExecution` resource), API Gateway / Lambda callers |
| `name` | State machine name | Tagging, monitoring, dashboards keyed on name |
| `status` | `ACTIVE` or `DELETING` | Health checks / drift detection |
| `creation_date` | Creation timestamp | Audit |
| `revision_id` | Definition/config revision id | Optimistic-concurrency checks against out-of-band changes |
| `state_machine_version_arn` | Version-qualified ARN (set when `publish = true`) | Callers pinning an execution to an immutable version |
| `activity_ids` / `activity_arns` / `activity_names` | Maps keyed by the caller's stable activity key | Worker processes long-polling `GetActivityTask`; the caller's own `definition` (Task-state `Resource`) |
| `tags_all` | All tags incl. provider `default_tags` | Governance/audit |

---

## 📚 Example Library

<details>
<summary><b>1 · Minimal — STANDARD state machine (role + log group wiring)</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "order-fulfillment"
  role_arn = module.exec_role.arn # terraform-aws-iam-role

  definition = jsonencode({
    Comment = "Hello World"
    StartAt = "HelloWorld"
    States = {
      HelloWorld = {
        Type     = "Task"
        Resource = module.hello_fn.arn # terraform-aws-lambda
        End      = true
      }
    }
  })

  log_destination_arn = module.sfn_logs.arn # terraform-aws-cloudwatch-log-group
}
```
</details>

<details>
<summary><b>2 · EXPRESS state machine (short-duration, high-volume workload)</b></summary>

```hcl
module "sfn_express" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "iot-ingest-transform"
  role_arn = module.exec_role.arn
  type     = "EXPRESS" # FORCE-NEW choice — no in-place migration to/from STANDARD

  definition = jsonencode({
    Comment = "Synchronous transform of an ingested IoT event"
    StartAt = "Transform"
    States = {
      Transform = {
        Type     = "Task"
        Resource = module.transform_fn.arn
        End      = true
      }
    }
  })

  log_destination_arn = module.sfn_logs.arn # NO other execution history exists for EXPRESS
}
```
</details>

<details>
<summary><b>3 · Activity (worker-polled) — STANDARD only</b></summary>

```hcl
module "sfn_with_activity" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "document-review"
  role_arn = module.exec_role.arn
  # type left at the default "STANDARD" — activities are NOT supported by EXPRESS

  activities = {
    reviewer = {} # name defaults to the map key: "reviewer"
  }

  definition = jsonencode({
    Comment = "Human reviewer long-polls this activity for work"
    StartAt = "AwaitReview"
    States = {
      AwaitReview = {
        Type     = "Task"
        Resource = module.sfn_with_activity.activity_arns["reviewer"]
        End      = true
      }
    }
  })

  log_destination_arn = module.sfn_logs.arn
}
```

> ⚠️ Pairing `activities` with `type = "EXPRESS"` fails at **execution** time, not plan/apply time — Terraform cannot inspect the `definition` string to catch this. Only use activities with the default STANDARD type.
</details>

<details>
<summary><b>4 · Tags — merge with provider <code>default_tags</code></b></summary>

```hcl
provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = { Owner = "platform", ManagedBy = "terraform" }
  }
}

module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name                = "tagged-workflow"
  role_arn            = module.exec_role.arn
  definition          = jsonencode({ StartAt = "Noop", States = { Noop = { Type = "Pass", End = true } } })
  log_destination_arn = module.sfn_logs.arn

  tags = { Environment = "prod", Owner = "orchestration-team" } # overrides default_tags Owner

  activities = {
    worker = { tags = { Team = "ops" } } # merged over module tags on this activity
  }
}
# module.sfn.tags_all => { Owner="orchestration-team", ManagedBy="terraform", Environment="prod" }
```
</details>

<details>
<summary><b>5 · Customer-managed KMS key</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name                = "cmk-encrypted-workflow"
  role_arn            = module.exec_role.arn
  definition          = jsonencode({ StartAt = "Noop", States = { Noop = { Type = "Pass", End = true } } })
  log_destination_arn = module.sfn_logs.arn

  kms_key_arn                       = module.kms.arn # terraform-aws-kms
  kms_data_key_reuse_period_seconds = 300
}
```

> ℹ️ The CMK's key policy must separately grant `role_arn` (and `delivery.logs.amazonaws.com` when logging is enabled) `kms:Decrypt`/`kms:GenerateDataKey` — the Terraform identity's KMS permissions do not cover this at runtime.
</details>

<details>
<summary><b>6 · Secure-by-default opt-out — PII-safe logging for a member-data workflow</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name       = "member-loan-application"
  role_arn   = module.exec_role.arn
  definition = jsonencode({ StartAt = "Process", States = { Process = { Type = "Task", Resource = module.process_fn.arn, End = true } } })

  log_destination_arn            = module.sfn_logs.arn
  logging_include_execution_data = false # OPT-OUT: state input/output carries borrower PII — keep it out of CloudWatch Logs
}
```

> ℹ️ This is a **documented exception** to the secure default (`logging_include_execution_data = true`) — required whenever the ASL definition's state input/output may contain member/borrower data, per our data-classification policy.
</details>

<details>
<summary><b>7 · <code>for_each</code> pattern — multiple activities, per-activity CMKs</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "multi-worker-pipeline"
  role_arn = module.exec_role.arn

  activities = {
    invoice_processor = {
      kms_key_arn = module.kms_invoices.arn # terraform-aws-kms
    }
    document_scanner = {
      kms_key_arn = module.kms_documents.arn # a different CMK
    }
    fallback_worker = {} # AWS-owned key
  }

  definition = jsonencode({
    Comment = "Fan out to three independently-encrypted worker pools"
    StartAt = "Dispatch"
    States = {
      Dispatch = {
        Type = "Parallel"
        Branches = [
          { StartAt = "Invoice", States = { Invoice = { Type = "Task", Resource = "PLACEHOLDER-invoice_processor-arn", End = true } } },
          { StartAt = "Scan", States = { Scan = { Type = "Task", Resource = "PLACEHOLDER-document_scanner-arn", End = true } } }
        ]
        End = true
      }
    }
  })

  log_destination_arn = module.sfn_logs.arn
}
```

> 💡 Resolve the `PLACEHOLDER-*` markers from `module.sfn.activity_arns["invoice_processor"]` / `["document_scanner"]` in a two-pass apply, or build the ASL `local` after a first `activities`-only apply — activity ARNs cannot be known until Terraform creates them.
</details>

<details>
<summary><b>8 · <code>publish = true</code> — versioned state machine</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name                = "versioned-workflow"
  role_arn            = module.exec_role.arn
  definition          = jsonencode({ StartAt = "Noop", States = { Noop = { Type = "Pass", End = true } } })
  log_destination_arn = module.sfn_logs.arn

  publish = true # a new immutable version publishes on every definition/role_arn/config change
}

output "pinned_version_arn" {
  value = module.sfn.state_machine_version_arn # wire this into callers that must not float to $LATEST
}
```
</details>

<details>
<summary><b>9 · Import block</b></summary>

```hcl
import {
  to = module.sfn.aws_sfn_state_machine.this
  id = "arn:aws:states:us-east-1:123456789012:stateMachine:legacy-workflow"
}

module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name       = "legacy-workflow"
  role_arn   = module.exec_role.arn
  definition = file("${path.module}/legacy-definition.json") # must match the existing ASL exactly, or plan shows a diff

  log_destination_arn = module.sfn_logs.arn
}
```
</details>

<details>
<summary><b>10 · Distributed Map / <code>.sync</code> integration pattern — STANDARD only</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "batch-record-reconciliation"
  role_arn = module.exec_role.arn
  # type intentionally left at the default "STANDARD" — Distributed Map and
  #.sync/.waitForTaskToken integration patterns are NOT supported on EXPRESS.

  definition = jsonencode({
    Comment = "Distributed Map over S3 objects, each processed via an ECS.sync task"
    StartAt = "ProcessEachRecord"
    States = {
      ProcessEachRecord = {
        Type = "Map"
        ItemProcessor = {
          ProcessorConfig = { Mode = "DISTRIBUTED", ExecutionType = "STANDARD" }
          StartAt         = "RunEcsTask"
          States = {
            RunEcsTask = {
              Type     = "Task"
              Resource = "arn:aws:states:::ecs:runTask.sync"
              Parameters = {
                # TaskDefinition / Cluster from terraform-aws-ecs-service — a second,
                # distinct iam:PassRole for the ECS task role is required on role_arn
                LaunchType = "FARGATE"
              }
              End = true
            }
          }
        }
        End = true
      }
    }
  })

  log_destination_arn = module.sfn_logs.arn
}
```
</details>

<details>
<summary><b>11 · Loan-document intake orchestration</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "loan-document-intake"
  role_arn = module.loan_intake_role.arn

  definition = jsonencode({
    Comment = "Extract, classify, and route a loan document package"
    StartAt = "ExtractText"
    States = {
      ExtractText      = { Type = "Task", Resource = module.extract_fn.arn, Next = "ClassifyDocument" }
      ClassifyDocument = { Type = "Task", Resource = module.classify_fn.arn, Next = "RouteForReview" }
      RouteForReview   = { Type = "Task", Resource = module.route_fn.arn, End = true }
    }
  })

  log_destination_arn            = module.sfn_logs.arn
  logging_include_execution_data = false # loan document content is PII — keep it out of CloudWatch Logs
}
```
</details>

<details>
<summary><b>12 · Nightly batch ETL trigger</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "nightly-etl-trigger"
  role_arn = module.etl_orchestrator_role.arn

  definition = jsonencode({
    Comment = "Kick off a nightly Glue ETL job and wait for completion"
    StartAt = "RunGlueJob"
    States = {
      RunGlueJob = {
        Type       = "Task"
        Resource   = "arn:aws:states:::glue:startJobRun.sync"
        Parameters = { JobName = "casey-nightly-reconciliation" }
        End        = true
      }
    }
  })

  log_destination_arn = module.sfn_logs.arn
  logging_level       = "ERROR" # high-frequency scheduled job; ERROR-only reduces log volume/cost
}
```
</details>

<details>
<summary><b>13 · Human-approval workflow with a task token</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "credit-exception-approval"
  role_arn = module.approval_role.arn

  definition = jsonencode({
    Comment = "Pause for a human approver via SNS + waitForTaskToken"
    StartAt = "RequestApproval"
    States = {
      RequestApproval = {
        Type     = "Task"
        Resource = "arn:aws:states:::sns:publish.waitForTaskToken"
        Parameters = {
          TopicArn = module.approvals_topic.arn # terraform-aws-sns
          Message  = { "TaskToken.$" = "$$.Task.Token" }
        }
        End = true
      }
    }
  })

  log_destination_arn = module.sfn_logs.arn
}
```
</details>

<details>
<summary><b>14 · Fan-out parallel reconciliation across regions</b></summary>

```hcl
module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "multi-region-reconciliation"
  role_arn = module.reconciliation_role.arn

  definition = jsonencode({
    Comment = "Parallel branch per region, joined before reporting"
    StartAt = "ReconcileByRegion"
    States = {
      ReconcileByRegion = {
        Type = "Parallel"
        Branches = [
          { StartAt = "East", States = { East = { Type = "Task", Resource = module.reconcile_fn.arn, End = true } } },
          { StartAt = "West", States = { West = { Type = "Task", Resource = module.reconcile_fn.arn, End = true } } }
        ]
        Next = "PublishReport"
      }
      PublishReport = { Type = "Task", Resource = module.report_fn.arn, End = true }
    }
  })

  log_destination_arn = module.sfn_logs.arn
}
```
</details>

<details>
<summary><b>15 · End-to-end composition — role + log group + KMS + Step Functions (finale)</b></summary>

```hcl
module "kms" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-kms?ref=v1.0.0"
  name   = "casey-sfn"
}

module "sfn_logs" {
  source            = "git::https://github.com/microsoftexpert/terraform-aws-cloudwatch-log-group?ref=v1.0.0"
  name              = "/aws/vendedlogs/states/casey-loan-intake"
  retention_in_days = 400
  kms_key_arn       = module.kms.arn
}

module "exec_role" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-iam-role?ref=v1.0.0"
  name   = "casey-loan-intake-exec"
  # assume_role_policy: trusts states.amazonaws.com;
  # attach policy covering lambda:InvokeFunction on the two functions below,
  # logs:CreateLogDelivery/PutResourcePolicy/DescribeResourcePolicies for CloudWatch delivery,
  # xray:PutTraceSegments/PutTelemetryRecords for tracing, and
  # kms:GenerateDataKey/kms:Decrypt on module.kms.arn
}

module "validate_fn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-lambda?ref=v1.0.0"
  #... function_name, role, image_uri...
}

module "route_fn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-lambda?ref=v1.0.0"
  #... function_name, role, image_uri...
}

module "sfn" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-sfn?ref=v1.0.0"

  name     = "casey-loan-intake"
  role_arn = module.exec_role.arn

  definition = jsonencode({
    Comment = "Validate then route an inbound loan document package"
    StartAt = "Validate"
    States = {
      Validate = { Type = "Task", Resource = module.validate_fn.arn, Next = "Route" }
      Route    = { Type = "Task", Resource = module.route_fn.arn, End = true }
    }
  })

  kms_key_arn         = module.kms.arn
  log_destination_arn = module.sfn_logs.arn

  logging_include_execution_data = false # loan documents carry borrower PII

  publish = true

  tags = { Environment = "prod", App = "lending-portal" }
}
```
</details>

---

## 📥 Inputs

> ℹ️ High-level grouping:

- **Identity:** `name`, `name_prefix`
- **Required arguments:** `role_arn`, `definition`
- **Type & versioning:** `type` (`STANDARD` | `EXPRESS`), `publish`
- **Child collection (`for_each` map):** `activities`
- **Encryption (state machine + every activity):** `kms_key_arn`, `kms_data_key_reuse_period_seconds`
- **Logging:** `enable_logging`, `log_destination_arn`, `logging_level` (`ALL` \| `ERROR` \| `FATAL` \| `OFF`), `logging_include_execution_data`
- **Tracing:** `enable_tracing`
- **Universal:** `tags`, `timeouts`

---

## 🧾 Outputs

- **Primary:** `id`, `arn`
- **State machine attributes:** `name`, `status`, `creation_date`, `revision_id`, `state_machine_version_arn`
- **Child maps:** `activity_ids`, `activity_arns`, `activity_names`
- **Tags:** `tags_all`

> ℹ️ No outputs are marked `sensitive` — this module emits no secrets. It never emits execution input/output data.

---

## 🧠 Architecture Notes

- **ARN / ID formats:** `arn:aws:states:<region>:<account>:stateMachine:<name>` for the state machine, `arn:aws:states:<region>:<account>:activity:<name>` for each activity. **`id` and `arn` are the same value for both resource types** — Step Functions has no separate short-form id.
- **Force-new / immutable fields:** `type` (STANDARD ↔ EXPRESS) and `name`/`name_prefix` are FORCE-NEW. Deciding `type` is a one-way door — there is no in-place migration.
- **`definition` is a live plan diff, not a hidden hash.** Raw ASL JSON is prone to noisy whitespace/key-ordering diffs; this module passes it through verbatim, so prefer `jsonencode` on a structured `local` (as every example above does) to keep plans deterministic.
- **`log_destination` must end in `:*`.** The provider does not append this for you; this module normalizes it internally (idempotent trim-then-append) so callers supply the bare log group ARN.
- **`logging_configuration` and `tracing_configuration` require execution-role permissions to function** — enabling them here is necessary but not sufficient (see the Required IAM Permissions transitive-permissions gotcha).
- **`tags` ↔ `tags_all` ↔ `default_tags`:** `var.tags` flows to the state machine and every activity; per-activity `tags` merge on top. `tags_all` is the provider-computed union over `default_tags`, with **resource tags winning**. `default_tags` is the caller's provider-block concern.
- **Activities are STANDARD-only.** Pairing `aws_sfn_activity` with an EXPRESS state machine produces a state machine that references an activity ARN the EXPRESS runtime cannot invoke — this fails at **execution** time, not plan/apply time, so Terraform will not surface it as an error.
- **`encryption_configuration.type` provider-doc discrepancy:** the `aws_sfn_activity` registry documentation lists `AWS_KMS_KEY` as the non-CMK value, but the authoritative AWS API `EncryptionConfiguration` type (shared by `CreateStateMachine` and `CreateActivity`) documents `AWS_OWNED_KEY` as the only non-CMK value. This module uses `AWS_OWNED_KEY` consistently for both resources.
- **Destroy ordering:** no ENI/NAT-style hazard, but a state machine with in-flight executions can still be deleted — Step Functions stops executions asynchronously on delete with **no drain/force-delete flag**, so in-flight work is simply abandoned. Coordinate destroys with running workloads out of band.
- **Publishing (`publish = true`) creates an immutable version on every apply** that changes `definition`, `role_arn`, or a config block — version count grows unbounded with no built-in pruning.
- **No `us-east-1` constraint** — Step Functions is a regional service; the module inherits the caller's region and declares no `region` variable.

---

## 🧱 Design Principles

Secure-by-default posture and the explicit opt-out for each:

| Hardened default | Behavior | Opt-out / control |
|---|---|---|
| **CloudWatch Logs execution history** | `enable_logging = true`, `logging_level = "ALL"` | `enable_logging = false` (requires a documented exception — regulated workloads should retain execution history, and EXPRESS has no other durable record) |
| **Execution-data logging** | `logging_include_execution_data = true` (full state input/output, for auditability) | `logging_include_execution_data = false` — **recommended for any workflow whose state input/output carries member/borrower PII** |
| **X-Ray tracing** | `enable_tracing = true` | `enable_tracing = false` |
| **Encryption at rest** | `AWS_OWNED_KEY` always on (Step Functions encrypts unconditionally) | Supply `kms_key_arn` to upgrade to `CUSTOMER_MANAGED_KMS_KEY`; there is no way to fully disable encryption (not a real opt-out, by design) |
| **Workflow type** | `type = "STANDARD"` (auditable, exactly-once — the safer regulated-workflow default) | `type = "EXPRESS"` for high-volume/idempotent workloads that explicitly accept at-least-once semantics |

Other principles: the execution role is **deliberately out of scope** and required as an input (`role_arn`), keeping IAM authoring — and the transitive-permissions problem — centralized in `terraform-aws-iam-role` rather than duplicated inside this module; `definition` is opaque by design rather than modeled as an `object`, since ASL is a rich, fast-evolving JSON DSL; activities are a `for_each` child collection (never `count`) since a workflow may poll multiple independently-named, independently-encrypted worker pools; `log_destination_arn` and `kms_key_arn` are accepted as plain ARNs since the log group's retention/encryption/resource-policy and the CMK's own lifecycle are owned by their respective sibling modules.

---

## 🚀 Runbook

```bash
terraform init -backend=false
terraform validate
terraform fmt -check
terraform plan # requires valid AWS credentials (profile / SSO / OIDC) + a region
terraform apply
terraform output
```

> ⚠️ `plan` / `apply` require valid AWS credentials and a region, plus `iam:PassRole` on the execution role. Always pin the module source with `?ref=v1.0.0`, never a branch.

---

## 🧪 Testing

- `terraform init -backend=false && terraform validate` — schema + reference integrity (the `enable_logging` / `log_destination_arn` cross-field validation and the `type` enum surface a bad configuration here, not mid-apply).
- `terraform fmt -check` — formatting.
- `terraform plan` against a sandbox account — confirm the state machine and any activities plan as expected, and that `encryption_configuration.type` reflects the presence/absence of `kms_key_arn`.
- After `apply`, confirm `arn` / `revision_id` are populated and, if `activities` is non-empty, that `activity_arns` resolve correctly inside the deployed `definition`.
- Exercise a test execution (`aws stepfunctions start-execution`) in a sandbox account before relying on `logging_include_execution_data = false` in production — confirm no execution data lands in CloudWatch Logs when the PII opt-out is set.

---

## 💬 Example Output

```text
Apply complete! Resources: 2 added, 0 changed, 0 destroyed.

Outputs:

arn = "arn:aws:states:us-east-1:123456789012:stateMachine:casey-loan-intake"
id = "arn:aws:states:us-east-1:123456789012:stateMachine:casey-loan-intake"
name = "casey-loan-intake"
status = "ACTIVE"
revision_id = "a1b2c3d4-5678-90ab-cdef-1234567890ab"
state_machine_version_arn = "arn:aws:states:us-east-1:123456789012:stateMachine:casey-loan-intake:1"
activity_arns = {}
tags_all = { "Environment" = "prod", "App" = "lending-portal" }
```

---

## 🔍 Troubleshooting

- **`AccessDenied` on `iam:PassRole` (first apply):** the Terraform identity lacks `iam:PassRole` on the `role_arn` ARN. Add it scoped to that exact ARN with `iam:PassedToService = "states.amazonaws.com"` — this fails on PassRole, not on any `states:*` action.
- **Execution fails with `AccessDeniedException` calling a downstream service (not an apply-time error):** the execution role (`role_arn`) is missing the runtime permission for that ASL Task state (e.g. `lambda:InvokeFunction`, `ecs:RunTask` + its own `iam:PassRole`). This module cannot see the `definition` string to catch this — see the transitive-permissions gotcha.
- **`log_destination_arn is required when enable_logging is true` at plan time:** either supply a log group ARN from `terraform-aws-cloudwatch-log-group`, or set `enable_logging = false` with a documented exception.
- **Logs never appear in CloudWatch despite `logging_configuration` being set:** the log group's resource policy does not grant `states.amazonaws.com` write access, or `log_destination` is missing its `:*` suffix (this module appends it automatically — confirm you passed the *log group* ARN, not a log stream ARN).
- **X-Ray shows no traces despite `enable_tracing = true`:** the execution role lacks `xray:PutTraceSegments`/`xray:PutTelemetryRecords`. Enabling `tracing_configuration` alone grants nothing.
- **Tag drift from `default_tags` overlap:** a key collision between provider `default_tags` and module `tags`. Resource tags win; avoid duplicating the same key in both places. `tags_all` shows the merged result.
- **`type` change forces replacement:** STANDARD ↔ EXPRESS is FORCE-NEW; there is no in-place migration. Plan a blue/green cutover (new state machine, retire the old one) instead.
- **Activity ARN referenced in `definition` fails at execution with an unrecognized-resource error:** the activity is paired with an EXPRESS state machine (`type = "EXPRESS"`), which does not support activities — this only surfaces at execution time.
- **`terraform destroy` succeeds while executions are still in flight:** there is no drain/force-delete flag — in-flight work is simply abandoned when the state machine is deleted. Coordinate with running workloads before destroying.
- **Credential-chain failures (`NoCredentialProviders` / `ExpiredToken`):** no valid credentials resolved. Set `AWS_PROFILE`, refresh SSO, or confirm the OIDC role assumption in CI.

---

## 🔗 Related Docs

- Terraform Registry — `hashicorp/aws`: `aws_sfn_state_machine`, `aws_sfn_activity`
- AWS — *AWS Step Functions Developer Guide* (Amazon States Language, execution role, `iam:PassRole`)
- AWS — *Standard vs. Express Workflows* (execution semantics, pricing, history retention)
- AWS — *Step Functions data at rest encryption* (customer-managed KMS key setup, key policy requirements)
- AWS — *CloudWatch Logs for Step Functions* (log levels, resource policy, `:*` destination suffix)
- AWS — *Step Functions and X-Ray tracing* (execution-role permissions for tracing)
- — `terraform-aws-iam-role`, `terraform-aws-cloudwatch-log-group`, `terraform-aws-kms`, `terraform-aws-lambda`, `terraform-aws-eventbridge` (sibling modules)

---

> 🧡 *"Infrastructure as Code should be standardized, consistent, and secure."*
