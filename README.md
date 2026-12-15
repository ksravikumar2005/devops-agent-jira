# AWS Ops Agent and Atlassian Jira Cloud Integration

[![AWS](https://img.shields.io/badge/AWS-EventBridge%20%7C%20Lambda%20%7C%20DynamoDB-orange.svg)](https://aws.amazon.com/)
[![Jira](https://img.shields.io/badge/Jira%20Cloud-REST%20API%20v3-blue.svg)](https://developer.atlassian.com/cloud/jira/platform/rest/v3/intro/)
[![CloudShell](https://img.shields.io/badge/AWS%20CloudShell-Guided%20Setup-green.svg)](https://aws.amazon.com/cloudshell/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

Bi-directional integration between **AWS Ops Agent** and **Atlassian Jira Cloud**. Jira tickets start Ops Agent investigations. Ops Agent investigations open Jira tickets and post progress notes and a root cause analysis (RCA) on them.

> [!NOTE]
> AWS renamed **AWS DevOps Agent** to **AWS Ops Agent**. The repository name (`devops-agent-jira`) and the AWS resource names (`devops-agent-*`) are unchanged so existing deployments keep working.

## Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Installation](#installation)
- [Troubleshooting](#troubleshooting)
- [Cleanup](#cleanup)
- [Reference](#reference)

## Overview

| Direction | Trigger | Result |
| :--- | :--- | :--- |
| **Jira to AWS** | A Jira Automation rule sends a ticket to the Ops Agent built-in webhook (API key auth). | Ops Agent investigates the AWS account. `EventHandler` posts the task ID, progress, and RCA on the same ticket. |
| **AWS to Jira** | An alarm, console action, CLI call, or other non-Jira source starts an Ops Agent investigation. | `EventHandler` creates a Jira ticket labeled `automated-investigation`, then posts progress and the RCA. |

Key characteristics:

- **No public AWS endpoint.** Jira calls the Ops Agent managed webhook directly. The Lambda function has no function URL and is invoked only by EventBridge.
- **API key auth for the webhook.** Jira Automation cannot sign requests with HMAC, so the webhook uses an `Authorization: Bearer <API key>` header.
- **Idempotent.** A DynamoDB table maps `taskId` to the Jira issue key, so retries and duplicate events do not create duplicate tickets or comments.
- **Two Jira space templates.** Jira Software Kanban, or Jira Service Management (JSM) Incident response, where updates are posted as internal notes.
- **Infrastructure as code.** CloudFormation and AWS CDK (TypeScript) templates define the same resources.

## Architecture

```mermaid
flowchart LR
    SRC["Non-Jira Alert Sources (CloudWatch, Console, CLI)"] -->|"Triggers Investigation"| DA["AWS Ops Agent Space (Built-In Webhook)"]
    JIRA["Atlassian Jira Cloud"] -->|"Jira Automation (Bearer API Key + Ops Agent JSON)"| DA
    DA -->|"aws.aidevops Lifecycle Events"| EB["Amazon EventBridge Rule (Retries + DLQ)"]
    EB --> EH["EventHandler Lambda (arm64, X-Ray, No Public URL)"]
    EB -.->|"Delivery Failure"| DLQ["Amazon SQS Dead-Letter Queue (14d)"]
    EH -.->|"Persistent Failure"| DLQ
    EH <--> DDB["Amazon DynamoDB (PITR + 90d TTL)"]
    EH <--> SM["AWS Secrets Manager"]
    EH -->|"Create or Correlate Ticket, Progress Notes, Final RCA"| JIRA
    EH -.->|"JSON Logs & Metrics"| CW["CloudWatch Alarms & X-Ray"]
    DLQ -.->|"Queue Depth Metric"| CW
```

### Event Lifecycle

```mermaid
sequenceDiagram
    autonumber
    participant JIRA as Atlassian Jira Cloud
    participant DA as AWS Ops Agent
    participant EB as Amazon EventBridge (default bus)
    participant L as AWS Lambda (EventHandler)
    participant SM as AWS Secrets Manager
    participant DDB as Amazon DynamoDB (State Table)

    JIRA->>DA: POST Built-In Webhook (Bearer API Key + Ops Agent JSON with incidentId)
    DA->>EB: Emit Event (source: "aws.aidevops", detail-type: "Investigation Created")
    EB->>L: Trigger EventHandler Lambda
    L->>SM: Retrieve Cached Jira Credentials
    L->>DDB: Check taskId (Idempotency Guard)
    alt Originated from Jira (incidentId / Jira key verified)
        L->>JIRA: POST /rest/api/3/issue/{key}/comment (Ack with Task ID & Console Link)
        L->>DDB: Save Mapping (taskId <-> {key})
    else Originated from Non-Jira Source
        L->>JIRA: POST /rest/api/3/issue (Create Ticket with label automated-investigation)
        JIRA-->>L: Returns Jira Issue Key
        L->>DDB: Save Mapping (taskId <-> {key})
    end
    DA->>EB: Emit Event ("Investigation In Progress")
    EB->>L: Trigger EventHandler Lambda
    L->>JIRA: POST /rest/api/3/issue/{key}/comment (Progress Update)
    DA->>EB: Emit Event ("Investigation Completed")
    EB->>L: Trigger EventHandler Lambda
    L->>DA: Query get-backlog-task, list-recommendations, list-journal-records
    L->>JIRA: POST /rest/api/3/issue/{key}/comment (Full RCA & Recommendations)
    L->>JIRA: PUT /rest/api/3/issue/{key} (Add rca-completed label & transition status)
    L->>DDB: Update status to "COMPLETED"
```

## Prerequisites

| Requirement | Details |
| :--- | :--- |
| AWS account | Permission to create CloudFormation, Lambda, EventBridge, DynamoDB, SQS, Secrets Manager, and IAM resources. |
| AWS Ops Agent space | With a built-in webhook that uses **API Key** authentication (created in Step 2). |
| Jira Cloud site | Project admin rights, including permission to create automation rules. |
| Jira API token | Standard token (not scoped) for an account with Browse, Create, Comment, Edit, and Transition permissions. |
| Jira project key | The ticket prefix, for example `ADK`, `KAN`, `INC`, or `SUP`. |

No local tooling is required. The setup runs in AWS CloudShell.

```mermaid
flowchart LR
    S1["1. Jira and API token"] --> S2["2. Ops Agent space and webhook"]
    S2 --> S3["3. CloudShell guided setup"]
    S3 --> S4["4. Jira Automation rule"]
    S4 --> S5["5. Verify both directions"]
```

## Installation

Collect these values in Steps 1 and 2. Step 3 asks for them.

1. Jira site URL and login email, for example `https://mycompany.atlassian.net`.
2. Jira API token.
3. Jira project key.
4. Ops Agent webhook URL and API key.

### Step 1: Set Up Jira and Create an API Token

1. Sign in to Jira. The base URL is in the browser address bar:

   <p align="center">
     <img src="docs/images/jira-base-url-address-bar.png" alt="Copy Jira Base URL from Address Bar" width="650" />
   </p>

2. Pick or create a Jira space. You choose the template again in Step 3.

   | | Jira Software (**Kanban**) | Jira Service Management (**Incident response**) |
   | :--- | :--- | :--- |
   | **Best for** | Standard Jira projects | IT and SRE incident teams |
   | **Ticket type** | `Task` or `Bug` | `[System] Incident` or `Incident` (auto-detected) |
   | **Comment visibility** | Visible to project members | Internal notes, hidden from external customers |
   | **Jira trigger** | Label `aws-ops-agent` | Any new `Incident` ticket |

   In **Project settings > Fields**, confirm that optional custom fields (for example *Affected services* or *Approvers*) are not Required on the create screen. A required field makes automated ticket creation fail.

3. Create an API token:
   - Open [Atlassian Security > API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens).
   - Click **Create API token** (the standard option, not "with scopes").
   - Name: `aws_ops_agent`. Set an expiration date (up to 1 year).

   <p align="center">
     <img src="docs/images/create-jira-api-token.png" alt="Create Atlassian API Token" width="550" />
   </p>

   Copy the token immediately. Jira shows it once.

### Step 2: Create the Ops Agent Space and Webhook

1. Sign in to the AWS Management Console, select your region (for example `us-east-1`), and open **AWS Ops Agent**.
2. Click **Agent spaces**, then **Create agent space**. Skip to sub-step 7 if you already have a space.

   <p align="center">
     <img src="docs/images/create-agent-space.png" alt="Create Agent Space" width="700" />
   </p>

3. **Agent Space Properties**: Enter a name (for example `jira-integration`), keep *Auto-create a new role*, and click **Next**.

   <p align="center">
     <img src="docs/images/create-agent-space-1.png" alt="Agent Space Properties" width="700" />
   </p>

4. **Agent Scope**: Select *Individual accounts*, keep *Auto-create a new role*, and click **Next**.

   <p align="center">
     <img src="docs/images/create-agent-space-2.png" alt="Agent Scope" width="700" />
   </p>

5. **Additional Configuration**: Keep the defaults (content safety guardrail enabled, AWS owned key) and click **Next**.

   <p align="center">
     <img src="docs/images/create-agent-space-3.png" alt="Additional Configuration" width="700" />
   </p>

6. **Review and Create**: Click **Create agent space**.

   <p align="center">
     <img src="docs/images/create-agent-space-4.png" alt="Review and Create Agent Space" width="700" />
   </p>

7. Note the space name or the space ID from the top breadcrumb.

   <p align="center">
     <img src="docs/images/aws-devops-agent-space-id.png" alt="AWS Ops Agent Space ID Breadcrumb" width="650" />
   </p>

8. Create the webhook. This is required before Step 3.
   - In the agent space, open the **Capabilities** tab.
   - Under **Webhooks**, click **Add webhook** (generic webhook).
   - Select **API Key** authentication. Do not select HMAC. Jira Automation cannot sign requests, and HMAC-signed webhooks reject its calls with `403`.
   - Copy the **Webhook URL** (`https://event-ai.us-east-1.api.aws/webhook/generic/...`) and the **API Key**.

9. Optional: under **Capability Providers**, enable the **Atlassian Remote MCP Server** (`https://mcp.atlassian.com/v2/mcp`) so the agent can search Confluence runbooks and Jira comments during investigations. To let the agent create Jira issues itself, see [Section 7 of the Jira configuration guide](docs/JIRA_CONFIGURATION.md#7-let-the-agent-create-jira-issues-during-an-investigation).

### Step 3: Run the Guided Setup in AWS CloudShell

1. Open [AWS CloudShell](https://console.aws.amazon.com/cloudshell/). The region in the top-right corner must match your agent space region.
2. Run:
   ```bash
   git clone https://github.com/ksravikumar2005/devops-agent-jira.git && cd devops-agent-jira && bash cloudshell-setup.sh
   ```

   <p align="center">
     <img src="docs/images/cloudshell-setup.png" alt="CloudShell Setup Wizard Launch" width="700" />
   </p>

3. Answer the prompts:
   - **AWS Region**: Press Enter to accept the current region.
   - **Agent Space**: Press Enter to accept the discovered space.
   - **Ops Agent Webhook URL and API Key**: Paste the values from Step 2.8.
   - **Jira Space Template**: `1` for Kanban, `2` for Incident response (JSM).
   - **Jira URL, Email, API Token, Project Key**: The wizard tests the login and lists available project keys if the key is not found.
4. At step `[6/6]`, enter `1` to test **Ops Agent to Jira**. The wizard creates a real test ticket, then prints the JSON body needed for Step 4.

### Step 4: Create the Jira Automation Rule

The rule sends matching tickets to the Ops Agent webhook.

1. In Jira, open the project and go to **Project settings > Automation**, then click **Create rule**.
2. **Trigger**: **Work item created** (or **Issue created**).
3. **Conditions** (**IF: Add a condition > Work item fields condition**):
   - **Condition 1**, pick one:
     - **Kanban**: `Labels` **contains any of** `aws-ops-agent`
     - **Incident response (JSM)**: `Work Type` (or `Issue Type`) **equals** `[System] Incident` (or `Incident`)
     - **Every new ticket in a project (for example a `SUP` service desk)**: `Project` **equals** `SUP`, with no label or type condition. Use this when tickets arrive as portal requests (not Incidents) and carry no labels.
   - **Condition 2 (loop guard)**: `Labels` **does not contain** `automated-investigation`. This keeps tickets created by AWS from triggering another investigation.
4. **Action**: **Send web request**:
   - **Web request URL**: The webhook URL from Step 2.8.
   - **HTTP method**: `POST`
   - **Header**: Name `Authorization`, value `Bearer YOUR_OPS_AGENT_API_KEY`. Include the word `Bearer` and one space. Check **Hidden** to mask the key in logs.
   - **Web request body**: **Custom data**:
     ```json
     {
       "eventType": "incident",
       "incidentId": "{{issue.key}}",
       "action": "created",
       "priority": "HIGH",
       "title": "[Jira {{issue.key}}] {{issue.summary.jsonEncode}}",
       "description": "{{issue.description.jsonEncode}}",
       "timestamp": "{{now.format("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'")}}",
       "service": "{{issue.project.key}}",
       "data": {
         "jiraIssueKey": "{{issue.key}}",
         "projectKey": "{{issue.project.key}}"
       }
     }
     ```
   - Check **Delay execution of subsequent rule actions until we've received a response for this web request** so the response appears in the Audit log.
5. Click **Validate your web request configuration**, enter an existing ticket key, and confirm `200 OK`.
6. Click **Next**, name the rule `Send Incidents to AWS Ops Agent`, and click **Turn on rule**.

### Step 5: Verify Both Directions

**Jira to Ops Agent**

1. Create a ticket in the project (label `aws-ops-agent` on Kanban, type `Incident` on JSM, or any ticket if you used the project-wide condition).
2. Check **Project settings > Automation > Audit log** for a Success entry.
3. After 15 to 30 seconds, the ticket receives a comment with the task ID and AWS Console link. The RCA follows when the investigation completes.

**Ops Agent to Jira**

Run in CloudShell:
```bash
bash scripts/create-real-investigation.sh \
  "Investigate High Latency on Checkout API" \
  "CloudWatch metrics show elevated response times on ALB target group."
```
A Jira ticket is created and updated as the investigation progresses:

<p align="center">
  <img src="docs/images/investigation-devops-agent-1.png" alt="AWS Ops Agent Incident Response Dashboard" width="700" />
</p>

## Troubleshooting

| Symptom | Likely cause | Fix |
| :--- | :--- | :--- |
| Jira ticket created, no investigation in AWS | Rule is disabled or the condition did not match | Open **Project settings > Automation > Audit log**. Confirm the rule is enabled and the ticket has the `aws-ops-agent` label (Kanban) or type `Incident` (JSM). |
| Ticket in a project such as `SUP` did not start an investigation | The rule matches only the label or the `Incident` type, and the ticket has neither | Use the "Every new ticket in a project" condition in Step 4 (`Project` equals `SUP`). Keep the loop guard. |
| Audit log shows `401` or `403` | Missing `Bearer ` prefix, wrong API key, or the webhook was created with HMAC | Confirm the `Authorization` value is `Bearer ` followed by the exact API key. Confirm the webhook uses API Key authentication. |
| Audit log shows `400 Bad Request` | Malformed JSON body | Re-copy the JSON from Step 4. Keep `.jsonEncode` on `summary` and `description`. Use **Validate**. |
| Investigation finished, no comment in Jira | Lambda error or wrong region | `aws logs tail "/aws/lambda/devops-agent-jira-integration-EventHandler" --region us-east-1 --since 30m` |
| Log shows "field is required" | A custom field is Required on the Jira create screen | In **Project settings > Fields**, make optional custom fields not required. |

Check the Jira login from CloudShell:
```bash
curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" -H "Accept: application/json" "https://YOUR_ORG.atlassian.net/rest/api/3/myself"
```

## Cleanup

Delete the CloudFormation stack, Secrets Manager secret, and DynamoDB table:

```bash
bash cloudshell-setup.sh --cleanup
```

## Reference

### Deployed AWS Resources (`devops-agent-jira-integration`)

| AWS Resource | Name | Purpose |
| :--- | :--- | :--- |
| **AWS Secrets Manager** | `devops-agent/jira-credentials` | KMS-encrypted Jira credentials, space type (`kanban` / `jsm`), and Ops Agent webhook URL and API key. |
| **Amazon DynamoDB** | `devops-agent-jira-mappings` | On-demand billing, PITR enabled, encrypted at rest, 90-day TTL (`expiresAt`), `DeletionPolicy: Retain`. Maps `taskId` to `jiraIssueKey` to prevent duplicates. |
| **AWS Lambda** | `devops-agent-jira-integration-EventHandler` | Python 3.12 on Graviton2 (`arm64`), 256 MB, 60 s timeout, X-Ray active tracing, structured JSON logs, exponential backoff on HTTP 429/503, no public URL. |
| **Amazon EventBridge Rule** | `devops-agent-jira-integration-InvestigationRule` | Matches `source: ["aws.aidevops"]` and `detail-type: [{"prefix": "Investigation"}]`. 5 retries, 1 hour max event age, SQS DLQ fallback. |
| **Amazon SQS DLQ** | `devops-agent-jira-integration-EventHandler-DLQ` | SSE-SQS encrypted, TLS enforced, 14-day retention. Captures failed EventBridge or Lambda events. |
| **CloudWatch Alarms and SNS** | `Errors`, `Throttles`, `DLQ-Messages` | Alerts on Lambda failures, throttling, and DLQ messages. Optional SNS email through the `AlertEmail` parameter. |
| **IAM Execution Role** | `devops-agent-jira-integration-ExecutionRole` | Least privilege: scoped to the DynamoDB table, Secrets Manager secret, SQS DLQ, X-Ray, and read-only Ops Agent telemetry APIs. |
| **CloudWatch Log Group** | `/aws/lambda/devops-agent-jira-integration-EventHandler` | 30-day retention, JSON logs for CloudWatch Logs Insights. |

### AWS Well-Architected Framework Alignment

- **Security**: No public AWS endpoints, KMS-encrypted Secrets Manager, read-only Ops Agent IAM actions, TLS-only SQS and SNS policies, JSM internal notes.
- **Reliability**: EventBridge retries, Lambda async `OnFailure` destination to an SQS DLQ, exponential backoff with jitter for Jira HTTP `429`, `502`, `503`, `504`, 4-layer idempotency guards, DynamoDB PITR, `DeletionPolicy: Retain`.
- **Operational Excellence**: CloudFormation and CDK parity, three CloudWatch alarms (Errors, Throttles, DLQ depth) with optional SNS email, X-Ray active tracing, structured JSON logs.
- **Performance Efficiency**: Python standard library only (no external dependencies), warm-container client caching, DynamoDB key lookups, Graviton2 (`arm64`).
- **Cost Optimization and Sustainability**: Event-driven pay-per-use, Graviton2, 30-day log retention, 90-day DynamoDB TTL.

### Headless and CI/CD Deployment

#### Headless CloudShell Mode
```bash
export AWS_REGION="us-east-1"
export AGENT_SPACE_NAME="jira-integration"
export OPS_AGENT_WEBHOOK_URL="https://event-ai.us-east-1.api.aws/webhook/generic/your-webhook-id"
export OPS_AGENT_WEBHOOK_API_KEY="your_ops_agent_api_key"
export JIRA_SPACE_TYPE="jsm"
export JIRA_URL="https://mycompany.atlassian.net"
export JIRA_EMAIL="admin@mycompany.com"
export JIRA_TOKEN="your_atlassian_api_token"
export JIRA_PROJECT="INC"
export JIRA_ISSUE_TYPE="Incident"
export TEST_SCENARIO="1"

bash cloudshell-setup.sh --non-interactive
```

#### AWS CloudFormation
```bash
cd src/lambda && zip -r /tmp/lambda.zip ./*.py && cd ../..
aws cloudformation deploy \
  --template-file template.yaml \
  --stack-name devops-agent-jira-integration \
  --parameter-overrides SecretName="devops-agent/jira-credentials" DynamoDBTableName="devops-agent-jira-mappings" AgentSpaceId="your-space-id" \
  --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM
aws lambda update-function-code --function-name devops-agent-jira-integration-EventHandler --zip-file fileb:///tmp/lambda.zip
```

#### AWS CDK (TypeScript)
```bash
cd cdk && npm install && npx cdk bootstrap && npx cdk deploy --context secretName="devops-agent/jira-credentials"
```

### Useful Jira Filters (JQL)
```jql
# Kanban open Ops Agent tickets
project = "ADK" AND labels = "aws-ops-agent" AND statusCategory != Done ORDER BY created DESC

# Jira Service Management open incidents
project = "INC" AND issuetype in ("[System] Incident", "Incident") AND statusCategory != Done ORDER BY priority DESC, created DESC

# Tickets ready for review (RCA completed)
labels = "rca-completed" AND statusCategory != Done ORDER BY updated DESC
```

### Documentation

- [docs/INSTALL.md](docs/INSTALL.md): Step-by-step installation guide
- [docs/JIRA_CONFIGURATION.md](docs/JIRA_CONFIGURATION.md): Jira space templates, Automation rules (including `/investigate` comments and ticket close sync), agent-created issues, and JQL queues
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): Architecture, Ops Agent payload schema, DynamoDB data model, and idempotency guards

### AWS References

- [AWS DevOps Blog: Integrate AWS DevOps Agent with third-party tools using Amazon EventBridge (now AWS Ops Agent)](https://aws.amazon.com/blogs/devops/integrate-aws-devops-agent-with-third-party-tools-using-amazon-eventbridge/)
- [aws-samples/sample-aws-devops-agent-eventbridge-integration](https://github.com/aws-samples/sample-aws-devops-agent-eventbridge-integration)

### License

MIT.
