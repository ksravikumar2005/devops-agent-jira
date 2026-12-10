# Technical Architecture & Event Specifications

This document details the architectural design, event lifecycles, and data contracts connecting **Atlassian Jira Cloud** and **AWS DevOps Agent** with zero public AWS Lambda endpoints.

---

## 1. System Architecture & Bi-Directional Event Flow

This solution operates as a bi-directional, closed-loop incident bridge:

1. **Inbound Trigger (Jira -> AWS DevOps Agent)**: **Jira Automation** ("Send web request") sends an Ops Agent schema `POST` request (`Authorization: Bearer <API_KEY>`) directly to the **AWS DevOps Agent Space Built-In Webhook** (`https://event-ai.<region>.api.aws/webhook/generic/<id>`). No public AWS Lambda Function URL or API Gateway is provisioned.
2. **Outbound Creation & Updates (AWS DevOps Agent -> Jira)**: Whenever an investigation runs in AWS DevOps Agent, `EventHandler` Lambda receives native `aws.aidevops` events via Amazon EventBridge.
   - If the investigation came from Jira (correlated via `incidentId` or `[Jira KEY-123]` in the event/task), `EventHandler` posts an acknowledgment with the Task ID, streams progress updates, and publishes the final Root Cause Analysis (RCA) directly onto that **existing** Jira ticket.
   - If the investigation came from a **non-Jira source** (CloudWatch Alarms, AWS Console, CLI, third-party monitoring), `EventHandler` automatically creates a new tracking ticket in Jira (tagged `automated-investigation`) and streams all updates and RCA into it.

```mermaid
flowchart LR
    SRC["Non-Jira Alert Sources (CloudWatch, Console, CLI)"] -->|"Triggers Investigation"| DA["AWS DevOps Agent Space (Built-In Webhook)"]
    JIRA["Atlassian Jira Cloud"] -->|"Jira Automation (Bearer API Key + Ops Agent JSON)"| DA
    DA -->|"aws.aidevops Lifecycle Events"| EB["Amazon EventBridge Rule"]
    EB --> EH["EventHandler Lambda (No Public URL)"]
    EH <--> DDB["Amazon DynamoDB (State Table)"]
    EH <--> SM["AWS Secrets Manager"]
    EH -->|"Create or Link Ticket, Progress Notes, Final RCA"| JIRA
```

### Synergy with Atlassian Remote MCP Server (`https://mcp.atlassian.com/v2/mcp`)
AWS DevOps Agent supports registering the **Atlassian Remote MCP Server** as a **Capability Provider** inside your Agent Space:
- **Atlassian Remote MCP Server (In-Investigation Tools)**: Used inside the agent's reasoning loop to query recent Jira deployments, search Confluence runbooks, and read engineer comments on active tickets.
- **Amazon EventBridge Integration (Lifecycle Orchestration)**: Used outside the agent to automatically correlate/create tracking tickets, persist DynamoDB state, stream progress updates, and publish final RCA summaries.

---

## 2. Inbound Ops Agent Webhook Schema (Jira Automation -> AWS DevOps Agent)

Jira Automation's **Send web request** action sends HTTP `POST` requests with `Authorization: Bearer <YOUR_DEVOPS_AGENT_API_KEY>` matching the AWS DevOps Agent incident schema:

```json
{
  "eventType": "incident",
  "incidentId": "{{issue.key}}",
  "action": "created",
  "priority": "HIGH",
  "title": "[Jira {{issue.key}}] {{issue.summary.jsonEncode}}",
  "description": "{{issue.description.jsonEncode}}",
  "timestamp": "{{now.jiraDateTime}}",
  "service": "{{issue.project.key}}",
  "data": {
    "jiraIssueKey": "{{issue.key}}",
    "projectKey": "{{issue.project.key}}"
  }
}
```

Valid schema enums:
- `eventType`: `"incident"`
- `action`: `"created"` | `"updated"` | `"closed"` | `"resolved"`
- `priority`: `"CRITICAL"` | `"HIGH"` | `"MEDIUM"` | `"LOW"` | `"MINIMAL"`

---

## 3. Outbound EventBridge Event Lifecycle Specifications

AWS DevOps Agent emits events under the source namespace `aws.aidevops`.

### 3.1 Event: `Investigation Created`
Emitted immediately when an anomaly or inbound webhook triggers an investigation.

```json
{
  "version": "0",
  "id": "c1f7b76a-1234-5678-9abc-def012345678",
  "detail-type": "Investigation Created",
  "source": "aws.aidevops",
  "account": "123456789012",
  "time": "2026-11-26T12:00:00Z",
  "region": "us-east-1",
  "resources": [
    "arn:aws:aidevops:us-east-1:123456789012:agentspace/aspc-0a1b2c3d4e5f6g7h8"
  ],
  "detail": {
    "metadata": {
      "agent_space_id": "aspc-0a1b2c3d4e5f6g7h8",
      "task_id": "tsk-0987654321fedcba",
      "execution_id": "ex-1234567890abcdef"
    },
    "data": {
      "task_type": "INVESTIGATION",
      "status": "PENDING",
      "symptom": "Elevated 5xx Error Rate (>15%) on API Gateway endpoint /v1/checkout",
      "priority": "HIGH"
    }
  }
}
```

**Lambda Behavior**:
1. Checks DynamoDB for `taskId` (skips if already mapped).
2. Inspects the event payload (and calls `get_backlog_task` if needed) to check for an originating Jira key (`incidentId` or `[Jira KEY-123]`).
3. If an existing Jira key is verified via `GET /rest/api/3/issue/{key}`, posts an acknowledgment comment on that existing ticket and saves `taskId <-> key` in DynamoDB.
4. Otherwise (non-Jira alert source), creates a new Jira issue via `POST /rest/api/3/issue` with ADF context and deep link, and saves `taskId <-> key` in DynamoDB.

### 3.2 Event: `Investigation In Progress`
Emitted as the agent executes diagnostic subtasks (correlating logs, querying X-Ray traces, checking CloudTrail).

**Lambda Behavior**:
1. Looks up `jiraIssueKey` from DynamoDB using `taskId` (with fallback correlation if `Investigation Created` arrived out of order).
2. Appends an ADF progress note comment via `POST /rest/api/3/issue/{key}/comment`.

### 3.3 Event: `Investigation Completed`
Emitted when diagnostic analysis finishes and Root Cause Analysis (RCA) is synthesized.

**Lambda Behavior**:
1. Queries DynamoDB for `jiraIssueKey` (skips if already `COMPLETED`).
2. Queries AWS DevOps Agent APIs (`get_backlog_task`, `list_recommendations`, `list_journal_records`) to extract full RCA, recommendations, and diagnostic evidence.
3. Builds structured ADF comment containing Success Panel, Findings, Affected Resources, and Action Items. Comments are automatically marked as an **Internal Note** (`sd.public.comment = internal`) when `jira_space_type` is `jsm`, or posted as a standard comment when `jira_space_type` is `kanban`.
4. Adds labels `rca-completed` and `aws-aidevops-analyzed`.
5. Transitions the ticket to the first matching active review state (`Work in progress` / `In Progress` / `Under Review` / `Investigating`), leaving final `Done` / `Resolved` / `Closed` approval to human responders.
6. Updates DynamoDB status to `COMPLETED`.

---

## 4. DynamoDB Data Model

Table Name: `devops-agent-jira-mappings`  
Billing Mode: `PAY_PER_REQUEST` (On-Demand)

| Attribute | Type | Description |
| :--- | :--- | :--- |
| `taskId` (**Partition Key**) | `String` | Unique AWS DevOps Agent task identifier (`tsk-xxxx`) or reverse lookup (`JIRA#KEY-123`). |
| `jiraIssueKey` | `String` | Jira issue identifier (e.g. `ADK-2`, `INC-12`). |
| `agentSpaceId` | `String` | DevOps Agent Space identifier. |
| `executionId` | `String` | DevOps Agent execution identifier. |
| `status` | `String` | State: `INVESTIGATION_CREATED`, `IN_PROGRESS`, `COMPLETED`, `FAILED`. |
| `summary` | `String` | Summary title of the investigation. |
| `createdAt` | `String` | ISO 8601 UTC timestamp of creation. |
| `updatedAt` | `String` | ISO 8601 UTC timestamp of last update. |

---

## 5. Idempotency Architecture & Duplicate Ticket Prevention

```mermaid
flowchart TD
    subgraph Outbound["1. Outbound EventBridge Handler"]
        E1["EventBridge Investigation Created Arrives"] --> D1{"Is taskId in DynamoDB?"}
        D1 -->|"Yes: Already Mapped"| S1["Exit: Skip Duplicate Creation"]
        D1 -->|"No"| N1{"Originating Jira key in incidentId or title?"}
        N1 -->|"Yes: Triggered by Jira Automation"| L1["Verify key in Jira, post Ack, save taskId to KEY-X"]
        N1 -->|"No: Non-Jira Alert Source"| C1["Create New Jira Ticket KEY-X (label automated-investigation) and save mapping"]
    end

    subgraph Completion["2. Completion Deduplication"]
        E2["EventBridge Investigation Completed Arrives"] --> D2{"Is taskId status COMPLETED?"}
        D2 -->|"Yes: Retry"| S2["Exit: Skip Duplicate RCA Comment"]
        D2 -->|"No"| P2["Fetch RCA via DevOps Agent APIs, post comment, mark COMPLETED"]
    end

    subgraph LoopGuard["3. Jira Automation Loop Guard"]
        J3["Ticket Created in Jira"] --> G3{"Does Labels contain automated-investigation?"}
        G3 -->|"Yes: Opened by AWS"| S3["Automation Skips: No Echo Loop"]
        G3 -->|"No: Opened by Human/Alert"| W3["Send web request to DevOps Agent Webhook (Bearer API Key)"]
    end
```

---

## 6. Security & Encryption Standards

1. **Zero Public AWS Endpoints**: No public Lambda Function URL or API Gateway is deployed. Jira connects directly to AWS DevOps Agent's managed Built-In Webhook using Bearer API Key authentication.
2. **Secrets at Rest**: Stored in AWS Secrets Manager, encrypted with AWS KMS. Secret strings are never printed in CloudWatch logs.
3. **Secrets in Transit**: Encrypted over HTTPS using TLS 1.3 between Jira Cloud and AWS.
4. **Private JSM Notes**: On Jira Service Management spaces, automated comments set `sd.public.comment` (`internal: true`) so technical AWS telemetry is hidden from external portal customers.
5. **Data Mapping Table**: DynamoDB is encrypted with AWS-managed keys and has Point-In-Time Recovery (PITR) enabled.
6. **Execution Permissions**: IAM execution role is strictly scoped to the DynamoDB table ARN, Secrets Manager secret ARN, and AWS DevOps Agent read APIs.
