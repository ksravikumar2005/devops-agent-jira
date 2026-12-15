# AWS Ops Agent to Atlassian Jira Cloud Integration

[![AWS](https://img.shields.io/badge/AWS-EventBridge%20%7C%20Lambda%20%7C%20DynamoDB-orange.svg)](https://aws.amazon.com/)
[![Jira](https://img.shields.io/badge/Jira%20Cloud-REST%20API%20v3-blue.svg)](https://developer.atlassian.com/cloud/jira/platform/rest/v3/intro/)
[![CloudShell Ready](https://img.shields.io/badge/AWS%20CloudShell-Guided%20Setup-green.svg)](https://aws.amazon.com/cloudshell/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

## What This Integration Does (In Plain English)

This tool connects **Atlassian Jira** and **AWS Ops Agent** so both sides stay in sync automatically:

1. **From Jira to AWS**: When someone creates a Jira ticket for an AWS issue, Jira notifies AWS Ops Agent automatically. AWS Ops Agent investigates your AWS account and posts the root cause and fix directly back onto that same Jira ticket.
2. **From AWS to Jira**: When an AWS alarm or outage starts an AWS Ops Agent investigation automatically, this tool opens a new Jira ticket for your team and posts live progress updates and the final root cause on it.

> [!NOTE]
> **Product Name Note**: AWS renamed **AWS DevOps Agent** to **AWS Ops Agent**. The repository URL (`devops-agent-jira`) and internal AWS stack/secret names (`devops-agent-*`) remain unchanged for backward compatibility.

---

## Before You Start: 4 Things to Copy to a Notepad

You do not need to install any software on your computer. Everything runs inside your web browser using **AWS CloudShell**. Before starting, you will collect four items in Steps 1 and 2:

1. **Jira Website URL & Email**: e.g. `https://mycompany.atlassian.net` and your Jira login email.
2. **Jira API Token**: Created in Step 1 (a password-like token so AWS can post comments in Jira).
3. **Jira Project Key**: The short uppercase prefix on your Jira tickets (e.g. `ADK`, `KAN`, or `INC`).
4. **AWS Ops Agent Webhook URL & API Key**: Created in Step 2 (mandatory so Jira can send tickets to AWS Ops Agent).

---

## 5-Step Setup Overview

```mermaid
flowchart LR
    S1["1. Set Up Jira and API Token"] --> S2["2. Create Ops Agent Space and API Key Webhook"]
    S2 --> S3["3. Run Guided Setup in AWS CloudShell"]
    S3 --> S4["4. Paste Rule in Jira Automation"]
    S4 --> S5["5. Test Both Directions"]
```

---

## Step 1: Set Up Atlassian Jira & Create an API Token

1. **Sign in to Jira** (e.g. `https://mycompany.atlassian.net`).
   > [!TIP]
   > Copy your Jira Base URL straight from your browser address bar:
   >
   > <p align="center">
   >   <img src="docs/images/jira-base-url-address-bar.png" alt="Copy Jira Base URL from Address Bar" width="650" />
   > </p>

2. **Pick or Create Your Jira Space** *(you will choose which one you use during Step 3)*:

   | Feature | Option 1: Jira Software (**Kanban**) | Option 2: Jira Service Management (**Incident response**) |
   | :--- | :--- | :--- |
   | **Best for** | Fastest setup on standard Jira | Dedicated IT / SRE incident teams |
   | **Ticket type** | `Task` or `Bug` | `[System] Incident` or `Incident` *(auto-detected)* |
   | **Comment privacy** | Standard comments visible to project members | Private **Internal notes** (hidden from external customers) |
   | **How Jira triggers AWS** | Ticket has label `aws-ops-agent` | Any new `Incident` ticket (no label needed) |

   * Note your **Project Key** (the short uppercase letters on your tickets, like `ADK`, `KAN`, or `INC`).
   * In **Project settings > Fields**, make sure extra optional fields (like *Affected services* or *Approvers*) are **not** marked as strictly Required when creating a ticket.

3. **Create a Jira API Token**:
   * Open **[Atlassian Security > API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens)**.
   * Click **Create API token** *(pick the standard option, NOT "with scopes")*.
   * **Name**: `aws_ops_agent`
   * **Expires on**: Choose an expiration date (up to 1 year).

   <p align="center">
     <img src="docs/images/create-jira-api-token.png" alt="Create Atlassian API Token" width="550" />
   </p>

   * Click **Create** and copy the token to your notepad immediately (Jira only shows it once).

---

## Step 2: Set Up AWS Ops Agent Space & Built-In Webhook (Mandatory)

1. Sign in to the **AWS Management Console**, select your region (e.g. `us-east-1`), and open **AWS Ops Agent**.
2. Click **Agent spaces**, then click **Create agent space** *(skip to sub-step 7 if you already have a space)*:

   <p align="center">
     <img src="docs/images/create-agent-space.png" alt="Create Agent Space" width="700" />
   </p>

3. **Agent Space Properties**: Enter a name (e.g. `jira-integration`), keep *Auto-create a new role*, and click **Next**:

   <p align="center">
     <img src="docs/images/create-agent-space-1.png" alt="Agent Space Properties" width="700" />
   </p>

4. **Agent Scope**: Select *Individual accounts*, keep *Auto-create a new role*, and click **Next**:

   <p align="center">
     <img src="docs/images/create-agent-space-2.png" alt="Agent Scope" width="700" />
   </p>

5. **Additional Configuration**: Keep the defaults (**Content safety guardrail** enabled, **AWS owned key**) and click **Next**:

   <p align="center">
     <img src="docs/images/create-agent-space-3.png" alt="Additional Configuration" width="700" />
   </p>

6. **Review and Create**: Click **Create agent space**:

   <p align="center">
     <img src="docs/images/create-agent-space-4.png" alt="Review and Create Agent Space" width="700" />
   </p>

7. **Note your Space Name or Space ID**: You can use the Space Name (`jira-integration`) or copy the Space ID from the top breadcrumb:

   <p align="center">
     <img src="docs/images/aws-devops-agent-space-id.png" alt="AWS Ops Agent Space ID Breadcrumb" width="650" />
   </p>

8. **Create the Built-In Webhook (Mandatory Before Step 3)**:
   * Inside your Agent Space, click the **Capabilities** tab.
   * Scroll down to **Webhooks** and click **Add webhook** (generic webhook).
   * Select **API Key** authentication *(do not select HMAC, because Jira Automation uses Bearer API Keys directly)*.
   * Copy both the **Webhook URL** (looks like `https://event-ai.us-east-1.api.aws/webhook/generic/...`) and the **API Key** onto your notepad.

9. *(Optional)* Under **Capability Providers**, you can enable the **Atlassian Remote MCP Server** (`https://mcp.atlassian.com/v2/mcp`) so AWS Ops Agent can also search Confluence runbooks and Jira comments during investigations. To let the agent also create Jira issues itself, follow [Section 7 of the Jira configuration guide](docs/JIRA_CONFIGURATION.md#7-let-the-agent-create-jira-issues-during-an-investigation).

---

## Step 3: Run the Guided Setup in AWS CloudShell

1. Open **[AWS CloudShell](https://console.aws.amazon.com/cloudshell/)** in your browser (make sure the top-right AWS region matches your Agent Space region, e.g. `us-east-1`).
2. Paste this 1-line command and press **Enter**:
   ```bash
   git clone https://github.com/ksravikumar2005/devops-agent-jira.git && cd devops-agent-jira && bash cloudshell-setup.sh
   ```

   <p align="center">
     <img src="docs/images/cloudshell-setup.png" alt="CloudShell Setup Wizard Launch" width="700" />
   </p>

3. Answer the wizard prompts using the 4 items from your notepad:
   * **AWS Region**: Press Enter to accept your current region (e.g. `us-east-1`).
   * **Agent Space**: Press Enter to accept your discovered space (e.g. `jira-integration`).
   * **AWS Ops Agent Webhook URL & API Key**: Paste the URL and API Key from Step 2.8.
   * **Jira Space Template**: Press `1` for **Kanban** or `2` for **Incident response (Jira Service Management)**.
   * **Jira URL, Email, API Token, Project Key**: Paste your details. The wizard automatically tests your login and lists your available project keys if a key is mistyped.
4. When the wizard asks which test to run in Step `[6/6]`:
   * Press **1** to verify **AWS Ops Agent -> Jira** (creates a real test ticket in your Jira project automatically).
   * At the end, the wizard prints the exact JSON block you need for Step 4.

---

## Step 4: Connect Jira Automation to AWS Ops Agent (5 Minutes)

This step tells Jira to send matching tickets straight to your AWS Ops Agent Webhook URL.

1. In Jira, open your project (e.g. `ADK` or `INC`) and click **Project settings** > **Automation** in the left sidebar.
2. Click **Create rule** (top right).
3. **Choose Trigger**: Select **Work item created** *(or **Issue created**)* and click **Next**.
4. **Add Conditions** *(click **IF: Add a condition** > **Work item fields condition**)*:
   * **Condition 1** *(pick based on your Jira space)*:
     * **Kanban**: `Labels` **contains any of** `aws-ops-agent`
     * **Incident response (JSM)**: `Work Type` (or `Issue Type`) **equals** `[System] Incident` *(or `Incident`)*
     * **Every new ticket in a project (for example a `SUP` service desk)**: Remove the label/type condition and add `Project` **equals** `SUP` instead. Use this when customers or staff create tickets through the portal as requests (not Incidents) and do not add labels.
   * **Condition 2 (Important loop prevention)**:
     * `Labels` **does not contain** `automated-investigation`
     *(This ensures tickets automatically created by AWS do not trigger another loop back to AWS.)*
5. **Add Action**: Click **THEN: Add an action** > **Send web request**:
   * **Web request URL**: Paste your **AWS Ops Agent Webhook URL** from Step 2.8 (`https://event-ai.us-east-1.api.aws/webhook/generic/...`).
   * **HTTP method**: `POST`
   * **Headers**: Click **Add header**:
     * **Header name**: `Authorization`
     * **Header value**: `Bearer YOUR_OPS_AGENT_API_KEY`
     * *(Common mistake: do not forget the word `Bearer` followed by a single space before your key! Check the **Hidden** checkbox so the key is masked in logs.)*
   * **Web request body**: Select **Custom data** and paste this exact JSON:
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
   * Check **Delay execution of subsequent rule actions until we've received a response for this web request** so Jira logs the full response in its Audit Log.
6. **Test Before Turning On**:
   * Inside the **Send web request** box, click **Validate your web request configuration**.
   * Enter an existing ticket key (like `ADK-2` or `INC-1`) and click **Validate**.
   * Confirm you see **`200 OK`**!
7. Click **Next**, name the rule `Send Incidents to AWS Ops Agent`, and click **Turn on rule**.

---

## Step 5: Test Both Directions

### Test 1: Jira -> AWS Ops Agent
1. Create a new ticket in your Jira project (add label `aws-ops-agent` on Kanban, or create an `Incident` on Incident response).
2. Open **Project settings > Automation > Audit log** in Jira to see the green **Success** entry.
3. Wait 15-30 seconds and refresh your Jira ticket: AWS Ops Agent posts a confirmation comment with the **Task ID** and AWS Console link, followed by the full **Root Cause Analysis (RCA)** when finished.

### Test 2: AWS Ops Agent -> Jira
Run this command in AWS CloudShell to simulate an AWS alert:
```bash
bash scripts/create-real-investigation.sh \
  "Investigate High Latency on Checkout API" \
  "CloudWatch metrics show elevated response times on ALB target group."
```
Open your **AWS Ops Agent Dashboard** and your Jira board to watch the ticket get created and updated automatically:

<p align="center">
  <img src="docs/images/investigation-devops-agent-1.png" alt="AWS Ops Agent Incident Response Dashboard" width="700" />
</p>

---

## Troubleshooting (What If Something Does Not Work?)

| What Happened | Likely Cause | How to Fix It |
| :--- | :--- | :--- |
| **Created a Jira ticket, nothing happened in AWS** | Automation rule is turned off, or condition did not match | Open **Project settings > Automation > Audit log**. Confirm the rule is **Enabled** and your Kanban ticket has the `aws-ops-agent` label (or JSM ticket is type `Incident`). |
| **A ticket in a project like `SUP` did not start an investigation** | The rule only matches the `aws-ops-agent` label or the `Incident` type, and the ticket has neither | Use the "Every new ticket in a project" condition in Step 4 (`Project` equals `SUP`), keep the `automated-investigation` loop guard, then check **Audit log** for the rule run. |
| **Jira Audit log shows `401` or `403`** | Missing `Bearer ` prefix or wrong API Key | Edit the **Send web request** action. Make sure the `Authorization` header value starts with `Bearer ` (capital B + one space) followed by your exact AWS Ops Agent API Key. |
| **Jira Audit log shows `400 Bad Request`** | Broken JSON payload | Re-copy the exact JSON block from Step 4 (make sure `.jsonEncode` is included on summary and description) and test with the **Validate** button. |
| **Investigation finished in AWS, no comment in Jira** | Lambda error or wrong AWS region | Run `aws logs tail "/aws/lambda/devops-agent-jira-integration-EventHandler" --region us-east-1 --since 30m` in CloudShell to view the exact error message. |
| **Jira ticket says "field is required" in CloudWatch logs** | Custom field set to Required on Jira create screen | In Jira **Project settings > Fields**, mark optional custom fields as not required on issue creation. |

To check Jira login manually from CloudShell:
```bash
curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" -H "Accept: application/json" "https://YOUR_ORG.atlassian.net/rest/api/3/myself"
```

---

## Cleanup / Uninstall

To permanently delete all AWS resources created by this solution (CloudFormation stack, Secrets Manager secret, and DynamoDB table):

```bash
bash cloudshell-setup.sh --cleanup
```

---

## Technical Reference (For Cloud Engineers)

### Architecture Overview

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

### Outbound Event Lifecycle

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

### Deployed AWS Resources (`devops-agent-jira-integration`)
| AWS Resource | Name | Purpose |
| :--- | :--- | :--- |
| **AWS Secrets Manager** | `devops-agent/jira-credentials` | KMS-encrypted Jira credentials, space type (`kanban` / `jsm`), and Ops Agent Webhook URL/API Key. |
| **Amazon DynamoDB** | `devops-agent-jira-mappings` | On-demand billing, PITR enabled, encrypted at rest, 90-day TTL (`expiresAt`), `DeletionPolicy: Retain`; maps `taskId <-> jiraIssueKey` to prevent duplicates. |
| **AWS Lambda** | `devops-agent-jira-integration-EventHandler` | Python 3.12 on **AWS Graviton2 (`arm64`)**, 256 MB, 60s timeout, **AWS X-Ray Active Tracing**, structured JSON logs, HTTP 429/503 exponential backoff, **no public URL**. |
| **Amazon EventBridge Rule** | `devops-agent-jira-integration-InvestigationRule` | Matches `source: ["aws.aidevops"]` and `detail-type: [{"prefix": "Investigation"}]` with 5 retries, 1h max event age, and SQS DLQ fallback. |
| **Amazon SQS DLQ** | `devops-agent-jira-integration-EventHandler-DLQ` | SSE-SQS encrypted, TLS-enforced Dead-Letter Queue (14-day retention) capturing failed EventBridge or Lambda events so RCA findings are never lost. |
| **CloudWatch Alarms & SNS** | `Errors`, `Throttles`, `DLQ-Messages` | Automated alerting on Lambda failures, throttling, or DLQ messages (optional SNS email via `AlertEmail`). |
| **IAM Execution Role** | `devops-agent-jira-integration-ExecutionRole` | Least-privilege permissions scoped to DynamoDB table ARN, Secrets Manager secret ARN, SQS DLQ ARN, X-Ray, and read-only Ops Agent telemetry APIs. |
| **CloudWatch Log Group** | `/aws/lambda/devops-agent-jira-integration-EventHandler` | 30-day retention structured JSON logs for CloudWatch Logs Insights. |

### AWS Well-Architected Framework Alignment
- **Security**: Zero public AWS endpoints, KMS-encrypted Secrets Manager, least-privilege read-only Ops Agent IAM actions, TLS-only SQS/SNS policies, and private JSM Internal Notes.
- **Reliability**: EventBridge retry policy + Lambda async `OnFailure` destination to an SQS Dead-Letter Queue (14-day retention), exponential backoff with jitter for Jira HTTP `429`/`502`/`503`/`504`, 4-layer idempotency guards, DynamoDB PITR, and `DeletionPolicy: Retain`.
- **Operational Excellence**: CloudFormation + CDK parity, 3 CloudWatch Alarms (Errors, Throttles, DLQ depth) with optional SNS email alerts, AWS X-Ray Active Tracing, and structured JSON logs.
- **Performance Efficiency**: Pure Python standard-library Lambda (zero external dependencies), warm-container client caching, single-digit ms DynamoDB lookups, and **AWS Graviton2 (`arm64`)**.
- **Cost Optimization & Sustainability**: 100% event-driven pay-per-use serverless, Graviton2 (`arm64`) energy/cost efficiency, 30-day log retention, and 90-day DynamoDB TTL auto-expiration.

### Headless / CI-CD Deployment Options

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

#### AWS CloudFormation Direct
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

### Detailed Documentation
* [docs/INSTALL.md](docs/INSTALL.md) - Full step-by-step installation guide
* [docs/JIRA_CONFIGURATION.md](docs/JIRA_CONFIGURATION.md) - Jira space templates, Automation rules (including `/investigate` comments and ticket close sync), and JQL queues
* [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) - Technical architecture, Ops Agent payload schema, DynamoDB data model, and idempotency guards

### Official AWS References
- [AWS DevOps Blog: Integrate AWS DevOps Agent with third-party tools using Amazon EventBridge (now AWS Ops Agent)](https://aws.amazon.com/blogs/devops/integrate-aws-devops-agent-with-third-party-tools-using-amazon-eventbridge/)
- [aws-samples/sample-aws-devops-agent-eventbridge-integration](https://github.com/aws-samples/sample-aws-devops-agent-eventbridge-integration)

### License
This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
