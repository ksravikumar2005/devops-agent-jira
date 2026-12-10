# Technical Architecture & Event Specifications

This document details the architectural design, event lifecycles, and data contracts connecting **AWS DevOps Agent** and **Atlassian Jira Cloud**.

---

## 1. System Architecture & Bi-Directional Event Flow

This solution operates as a bi-directional, closed-loop incident bridge with **two supported inbound trigger options**:

1. **Inbound Trigger (Jira -> AWS DevOps Agent)**:
   - **Option 1 (Recommended: Built-In DevOps Agent Webhook + Jira Automation)**: Jira Automation ("Send web request") sends an authenticated `POST` request (`Authorization: Bearer <API_KEY>`) directly to the **AWS DevOps Agent Space Webhook**. No public AWS Lambda Function URL is provisioned.
   - **Option 2 (Lambda Webhook Receiver + Jira System Webhook)**: Jira System Webhooks send events to a `WebhookReceiver` Lambda Function URL protected by a 32-character shared secret token (`?token=...`), supporting `/investigate` comments, labels, and priority triggers.
2. **Outbound Creation & Updates (AWS DevOps Agent -> Jira)**: Whenever an investigation runs in AWS DevOps Agent, `EventHandler` receives native `aws.aidevops` events via EventBridge.
   - If the investigation came from Jira (Option 1 via `incidentId`/`[Jira KAN-X]` correlation, or Option 2 via DynamoDB pre-registration), `EventHandler` posts progress updates and the final Root Cause Analysis (RCA) directly onto that **existing** Jira ticket.
   - If the investigation came from a **non-Jira source** (CloudWatch Alarms, AWS Console, CLI, third-party monitoring), `EventHandler` automatically creates a new tracking ticket in Jira and streams all updates and RCA into it.

```text
                                  +------------------------------+
                                  |   Non-Jira Alert Sources     |
                                  | (CloudWatch, Console, CLI)   |
                                  +--------------+---------------+
                                                 |
+----------------------+   Option 1: Jira Auto   |   (Bearer API Key)
|                      +-------------------------+------------------------------+
| Atlassian Jira Cloud |                         v                              v
|                      |   Option 2: Sys Hook +------------------------+   +----------------------+
|                      +--------------------->| WebhookReceiver Lambda |-->| AWS DevOps Agent     |
|                      |  (/invest. + ?token) | (Optional: Option 2)   |   | Space (Built-in Hook)|
|                      |<---------------------+------------------------+   +----------+-----------+
|                      |                                                              |
|                      |<---------------------------------------------+               | aws.aidevops
|                      |  Issue Created / Correlated, Logs, Final RCA |               v
|                      |                                      +-------+------+  +--------------+
|                      |                                      | EventHandler |<-| Amazon       |
|                      |                                      | Lambda       |  | EventBridge  |
|                      |                                      +-------+------+  +--------------+
|                      |                                              |
|                      |                                              v
|                      |                                      +--------------+
|                      |                                      | DynamoDB     |
|                      |                                      | State Table  |
+----------------------+                                      +--------------+
```

### Synergy with Atlassian Remote MCP Server (`https://mcp.atlassian.com/v2/mcp`)
AWS DevOps Agent supports registering the **Atlassian Remote MCP Server** as a **Capability Provider** inside your Agent Space.
- **Atlassian Remote MCP Server (In-Investigation Tools)**: Used *inside* the agent's AI reasoning loop to query recent Jira deployments, search Confluence runbooks, and pull context from existing work items.
- **Amazon EventBridge Integration (Lifecycle Orchestration)**: Used *outside* the agent to automatically create tracking tickets on alert triggers, update DynamoDB state, stream step-by-step progress comments, post final RCA summaries, and handle inbound webhooks (`/investigate`).

Together, they form a complete closed-loop incident management ecosystem.

---

## 2. EventBridge Event Lifecycle Specifications

AWS DevOps Agent emits events under the source namespace `aws.aidevops`.

### 2.1 Event: `Investigation Created`
Emitted immediately when an anomaly or incident triggers an investigation.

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
1. Creates a new Jira issue via `POST /rest/api/3/issue`.
2. Formats description using Atlassian Document Format (ADF) with deep link to AWS DevOps Agent Space.
3. Saves mapping `{ "taskId": "tsk-0987654321fedcba", "jiraIssueKey": "OPS-142", ... }` into DynamoDB.

---

### 2.2 Event: `Investigation In Progress`
Emitted periodically as the agent executes diagnostic subtasks (correlating logs, querying X-Ray traces, checking CloudTrail).

```json
{
  "detail-type": "Investigation In Progress",
  "source": "aws.aidevops",
  "detail": {
    "metadata": {
      "task_id": "tsk-0987654321fedcba"
    },
    "data": {
      "status": "IN_PROGRESS",
      "phase": "Correlating CloudWatch Metrics and analyzing ECS task stderr logs"
    }
  }
}
```

**Lambda Behavior**:
1. Looks up `jiraIssueKey` from DynamoDB using `taskId`.
2. Appends an ADF progress note comment via `POST /rest/api/3/issue/{key}/comment`.

---

### 2.3 Event: `Investigation Completed`
Emitted when diagnostic analysis finishes and Root Cause Analysis (RCA) is synthesized.

```json
{
  "detail-type": "Investigation Completed",
  "source": "aws.aidevops",
  "detail": {
    "metadata": {
      "agent_space_id": "aspc-0a1b2c3d4e5f6g7h8",
      "task_id": "tsk-0987654321fedcba",
      "execution_id": "ex-1234567890abcdef"
    },
    "data": {
      "task_type": "INVESTIGATION",
      "status": "COMPLETED",
      "root_cause": "Database connection pool exhaustion on rds-postgres-orders-prod triggered by unindexed query.",
      "affected_resources": [
        "arn:aws:rds:us-east-1:123456789012:db:rds-postgres-orders-prod"
      ],
      "recommendations": [
        "Deploy index on orders(created_at, status)",
        "Increase RDS max_connections parameter"
      ]
    }
  }
}
```

**Lambda Behavior**:
1. Queries DynamoDB for `jiraIssueKey` (with fallback correlation if triggered via Option 1 native webhook).
2. Builds structured ADF comment containing Success Panel, Findings, Affected Resources, and Action Items. Comments are automatically marked as an **Internal Note** (`sd.public.comment = internal`) when `jira_space_type` is `jsm`, or posted as a standard comment when `jira_space_type` is `kanban`.
3. Adds labels `rca-completed` and `aws-aidevops-analyzed`.
4. Transitions the ticket to the first matching active review state (`Work in progress` / `In Progress` / `Under Review` / `Investigating`), leaving final `Done` / `Resolved` / `Closed` approval to human responders.
5. Updates DynamoDB status to `COMPLETED`.

---

## 3. DynamoDB Data Model

Table Name: `devops-agent-jira-mappings`  
Billing Mode: `PAY_PER_REQUEST` (On-Demand)

| Attribute | Type | Description |
| :--- | :--- | :--- |
| `taskId` (**Partition Key**) | `String` | Unique AWS DevOps Agent task identifier (`tsk-xxxx`). |
| `jiraIssueKey` | `String` | Jira issue identifier (e.g. `OPS-142`). |
| `agentSpaceId` | `String` | DevOps Agent Space identifier. |
| `executionId` | `String` | DevOps Agent execution identifier. |
| `status` | `String` | State: `INVESTIGATION_CREATED`, `IN_PROGRESS`, `COMPLETED`, `FAILED`. |
| `summary` | `String` | Summary title of the investigation. |
| `createdAt` | `String` | ISO 8601 UTC timestamp of creation. |
| `updatedAt` | `String` | ISO 8601 UTC timestamp of last update. |

---

## 4. Idempotency Architecture & Duplicate Ticket Prevention

To operate safely at scale without creating duplicate tickets or infinite event loops, this solution enforces **five layers of idempotency guards** across both inbound options:

```mermaid
flowchart TD
    subgraph Outbound["1. Outbound: EventBridge -> Jira"]
        E1[EventBridge 'Investigation Created' Arrives] --> D1{Is taskId in DynamoDB?}
        D1 -- Yes: Already Mapped --> S1[Exit: Skip Duplicate Issue Creation]
        D1 -- No --> N1{Originating Jira key found in incidentId / title?}
        N1 -- Yes: Option 1 Native Webhook --> L1[Verify key in Jira, comment Ack & save taskId <-> KAN-X]
        N1 -- No: Non-Jira Source --> C1[Create New Jira Ticket KAN-X & save taskId <-> KAN-X]
    end

    subgraph Inbound["2. Inbound Option 2: Jira System Webhook -> Lambda"]
        J1[Jira Webhook 'issue_updated' Arrives] --> D2{Is JIRA#KAN-X active in DynamoDB?}
        D2 -- Yes & no /investigate command --> S2[Exit: Ignore Routine Field Edit]
        D2 -- No or explicit /investigate --> C2[Launch Investigation Task & save JIRA#KAN-X]
    end

    subgraph Echo["3. Echo Loop Prevention (Both Options)"]
        J3[Ticket created in Jira] --> A1[Option 1 sends incidentId OR Option 2 writes DynamoDB mapping]
        A1 --> B1[DevOps Agent emits 'Investigation Created' to EventBridge]
        B1 --> D3{EventHandler checks DynamoDB & Jira key correlation}
        D3 -- Matched to Existing Ticket --> S3[Link & Comment Only: Do NOT create duplicate ticket]
    end
```

### 1. Outbound Event Deduplication (EventBridge At-Least-Once Delivery)
Amazon EventBridge guarantees **at-least-once** delivery, meaning network retries can deliver duplicate `Investigation Created` events for the same task.
* **Mechanism**: When `Investigation Created` arrives at `event_handler.py`, Lambda queries DynamoDB for `taskId`.
* **Guard**: If a mapping record already exists for that `taskId`, Lambda logs the match and immediately exits without calling Jira.

### 2. Duplicate RCA Comment Prevention
When an investigation finishes, EventBridge delivers `Investigation Completed`.
* **Mechanism**: Lambda checks if the DynamoDB state is already `COMPLETED`.
* **Guard**: If `status == "COMPLETED"`, Lambda skips comment creation, preventing duplicate RCA comments on retries.

### 3. Native Webhook Correlation Guard (Option 1)
When Jira Automation sends an incident directly to **AWS DevOps Agent's Built-In Webhook**, there is no intermediate Lambda to write DynamoDB state ahead of time.
* **Mechanism**: Jira Automation populates `incidentId: "{{issue.key}}"` and `title: "[Jira {{issue.key}}] ..."`. When `EventHandler` receives `Investigation Created`, it inspects the event payload (and calls `get_backlog_task` if needed), verifies the Jira key exists via `GET /rest/api/3/issue/{key}`, posts an acknowledgment comment on that ticket, and saves `taskId <-> issue_key` in DynamoDB.
* **Guard**: All subsequent progress updates and the final RCA are posted directly onto the originating Jira ticket, so no duplicates are created.

### 4. Inbound Jira Update Deduplication (Option 2)
In Jira, engineers frequently edit tickets (re-assigning teammates, changing priority, moving cards across columns, or writing standard comments). Each action sends a `jira:issue_updated` webhook event.
* **Mechanism**: DynamoDB stores a reverse state record: `taskId = "JIRA#" + issue_key`.
* **Guard**: When `jira:issue_updated` arrives at `webhook_receiver.py`, it inspects `JIRA#{issue_key}`. If an active investigation (`IN_PROGRESS` or `INVESTIGATION_QUEUED`) is already running for this ticket, it suppresses duplicate task creation (`HTTP 200 {"status": "already_active"}`).
* **Override**: Only an explicit slash command (`/investigate`) overrides this to start a new investigation on demand.

### 5. Echo Loop Prevention & AWS API Client-Token Idempotency
* **Echo Loop Guard**: Both Option 1 (originating Jira key correlation) and Option 2 (pre-registered DynamoDB mapping) break the loop so a Jira-triggered investigation never opens a second Jira ticket.
* **Client-Token Idempotency**: When `webhook_receiver.py` calls `create_backlog_task`, it passes a deterministic `clientToken` so network retries never spawn duplicate backlog tasks.

---

## 5. Security & Encryption Standards

1. **Secrets at Rest**: Stored in AWS Secrets Manager, encrypted with AWS KMS. Secret strings are never printed in CloudWatch logs.
2. **Secrets in Transit**: Encrypted over HTTPS using TLS 1.3 to Jira Cloud REST API endpoints.
3. **Data Mapping Table**: DynamoDB is encrypted with AWS managed keys and has Point-In-Time Recovery (PITR) enabled.
4. **Execution Permissions**: IAM execution role strictly scoped to table ARN and secret ARN.
