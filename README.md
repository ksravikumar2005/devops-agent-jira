# AWS DevOps Agent to Atlassian Jira Cloud Integration

[![AWS](https://img.shields.io/badge/AWS-EventBridge%20%7C%20Lambda%20%7C%20DynamoDB-orange.svg)](https://aws.amazon.com/)
[![Jira](https://img.shields.io/badge/Jira%20Cloud-REST%20API%20v3%20(ADF)-blue.svg)](https://developer.atlassian.com/cloud/jira/platform/rest/v3/intro/)
[![CloudShell Ready](https://img.shields.io/badge/AWS%20CloudShell-Interactive%20Setup-green.svg)](https://aws.amazon.com/cloudshell/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

> **Autonomous Incident Management & AI-Powered Root Cause Analysis (RCA) Bridge**  
> Connects **AWS DevOps Agent** operational investigation lifecycle events directly into **Atlassian Jira Cloud** using Amazon EventBridge, AWS Lambda, and Amazon DynamoDB.

Based on the official AWS DevOps Architecture:
- [AWS DevOps Blog: Integrate AWS DevOps Agent with third-party tools using Amazon EventBridge](https://aws.amazon.com/blogs/devops/integrate-aws-devops-agent-with-third-party-tools-using-amazon-eventbridge/)
- [aws-samples/sample-aws-devops-agent-eventbridge-integration](https://github.com/aws-samples/sample-aws-devops-agent-eventbridge-integration)

---

## Core Capabilities: Bi-Directional Closed-Loop Integration

This solution provides a complete, production-ready, bi-directional integration between **Atlassian Jira Cloud** and **AWS DevOps Agent**:

### 1. Inbound Investigation Trigger (Jira -> AWS DevOps Agent)
Choose between **two supported inbound options** when you deploy:

| Comparison | Option 1: Direct Jira Automation -> DevOps Agent Built-In Webhook | Option 2: Lambda Webhook Bridge -> DevOps Agent Webhook |
| :--- | :--- | :--- |
| **Inbound AWS infrastructure** | **None** (no public Lambda URL is created) | Lambda Function URL (`WebhookReceiver`) secured by a shared secret token |
| **DevOps Agent webhook auth** | **API Key** (`Authorization: Bearer <token>`) | **HMAC-SHA256** (`x-amzn-event-timestamp` + `x-amzn-event-signature`) OR **API Key** (`Bearer`) |
| **Ops Agent schema transform** | Formatted in Jira Automation JSON body | Lambda automatically converts raw Jira events (`created`, `updated`, `resolved`, `closed`) to the Ops Agent schema |
| **Jira setup** | **Jira Automation** ("Send web request") | **Jira System Webhooks** (`Settings > System > Webhooks`) |
| **Delivery troubleshooting** | Built-in **Jira Automation Audit Log** showing every request and HTTP response | CloudWatch Logs on `WebhookReceiver` Lambda |
| **Supported triggers** | Issue created/updated, labels, issue types, priority, or comments via Automation rules | `/investigate` comments, labels (`aws-devops-agent`), `Incident` / `[System] Incident`, or `Highest`/`Critical` priority |
| **Duplicate ticket prevention** | Outbound `EventHandler` links `incidentId` / `[Jira INC-X]` back to the original ticket automatically | Pre-registered `JIRA#INC-X` / `taskId <-> INC-X` mapping in DynamoDB |

* **Instant Tracking & Updates**: In both options, AWS DevOps Agent posts a confirmation comment on the original Jira ticket with the **Task ID** and AWS Console link, then posts progress updates and the final Root Cause Analysis (RCA) back onto that same ticket.

### 2. Outbound Ticket Creation & Updates (AWS DevOps Agent -> Jira)
* **Automated Ticket Creation from Non-Jira Sources**: Whenever a new investigation begins in AWS DevOps Agent from **any non-Jira source** (such as Amazon CloudWatch alarms, AWS Console, AWS CLI, automated EventBridge rules, or third-party monitoring), the integration automatically creates a corresponding Jira ticket in your target project (`KAN`).
* **Continuous Diagnostic & RCA Updates**: As the agent investigates your infrastructure, it streams diagnostic step updates directly into the Jira ticket comments. When the analysis concludes, it automatically appends the complete **Root Cause Analysis (RCA)**, affected AWS resource ARNs, and recommended remediation actions, and applies the `rca-completed` label.

---

## Complete End-to-End Implementation Sequence

Follow this complete step-by-step sequence to go from zero to a live, bi-directional production integration:

```mermaid
flowchart LR
    S1["1. Set Up Jira (Space, Token, Project)"] --> S2["2. Set Up DevOps Agent (Create Space)"]
    S2 --> S3["3. Deploy in CloudShell (Select Options)"]
    S3 --> S4["4. Connect Jira Trigger (Option 1 or 2)"]
    S4 --> S5["5. Live Verification (Outbound and Inbound)"]
```

| Step | Action | Description |
| :--- | :--- | :--- |
| **1** | **Set Up Atlassian Jira Cloud** | Sign up/sign in, note your target Project Key (`KAN`), and generate a standard API token from Atlassian Security. |
| **2** | **Set Up AWS DevOps Agent & Built-In Webhook** | Create or locate your Agent Space in the AWS Console (`us-east-1`), then create a Built-In Webhook under **Capabilities > Webhooks** and save the **Webhook URL** and **HMAC Secret or API Key** (mandatory prerequisite). |
| **3** | **Deploy via AWS CloudShell** | Clone this repository in CloudShell and run `bash cloudshell-setup.sh`. Choose **Option 1** (DevOps Agent built-in webhook) or **Option 2** (Lambda Webhook Receiver). |
| **4** | **Connect Jira Inbound Trigger** | **Option 1**: Create a Jira Automation rule pointing to your AWS DevOps Agent Space Webhook.<br/>**Option 2**: Paste the Secured Lambda Webhook URL (`?token=...`) into Jira **Settings > System > Webhooks**. |
| **5** | **Verify & Test Bi-Directional Flow** | Run Scenario 1 (DevOps Agent -> Jira) and Scenario 2 (Jira -> DevOps Agent) to confirm ticket creation, status updates, and RCA comments. |

---

## Verifying Your Jira API Key (Pre-Flight Check)

Before running the deployment, verify your Jira Cloud URL, user email, and API token directly from AWS CloudShell or your local terminal:

```bash
# 1. Test Jira Authentication (Returns HTTP 200 with your user profile details)
curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" \
  -H "Accept: application/json" \
  "https://YOUR_ORG.atlassian.net/rest/api/3/myself"

# 2. Test Project Access (Verify your project key, e.g. KAN or OPS)
curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" \
  -H "Accept: application/json" \
  "https://YOUR_ORG.atlassian.net/rest/api/3/project/YOUR_PROJECT_KEY"
```

> [!TIP]
> **Expected Outcome**: An `HTTP/2 200 OK` response with a JSON payload containing your `displayName` and `accountId`.  
> - If you receive `HTTP 401 Unauthorized`, verify that your email matches your Atlassian login and regenerate your API token.  
> - If you receive `HTTP 404 Not Found`, ensure your project key matches the exact uppercase code shown under the **Key** column in Jira (e.g. `KAN`).

---

## 1-Line Quickstart (AWS CloudShell)

Open **[AWS CloudShell](https://console.aws.amazon.com/cloudshell/)** in the region where your AWS DevOps Agent Space is located and paste:

```bash
git clone https://github.com/ksravikumar2005/devops-agent-jira.git && cd devops-agent-jira && bash cloudshell-setup.sh
```

The interactive wizard will:
1. Verify CloudShell dependencies and AWS STS credentials.
2. Auto-discover your active AWS DevOps Agent Space.
3. Securely prompt for and validate your Jira Cloud URL, Admin Email, and API Token via live pre-flight checks.
4. Provision AWS Secrets Manager secret, DynamoDB state tracking table, and IAM execution roles.
5. Deploy the serverless integration layer (CloudFormation template + Python 3.12 Lambda).
6. Configure the Amazon EventBridge rule filtering `aws.aidevops` lifecycle events.
7. Offer two live verification scenarios:
   - **Scenario 1**: Trigger a REAL investigation in AWS DevOps Agent and verify live Jira ticket creation and RCA updates.
   - **Scenario 2**: Create a live incident in Jira and verify inbound triggering of AWS DevOps Agent with acknowledgment.

---

## Architecture Overview

```mermaid
sequenceDiagram
    autonumber
    participant DA as AWS DevOps Agent
    participant EB as Amazon EventBridge (default bus)
    participant L as AWS Lambda (Event Handler)
    participant SM as AWS Secrets Manager
    participant DDB as Amazon DynamoDB (State Table)
    participant JIRA as Atlassian Jira Cloud

    Note over DA,EB: Incident or Anomaly Detected
    DA->>EB: Emit Event (source: "aws.aidevops", detail-type: "Investigation Created")
    EB->>L: Trigger Lambda with Event Payload
    L->>SM: Retrieve Cached Jira Credentials
    L->>JIRA: POST /rest/api/3/issue (Create Ticket with ADF Context & Console Link)
    JIRA-->>L: Returns Jira Issue Key (e.g. OPS-142)
    L->>DDB: Save Mapping (taskId <-> jiraIssueKey, status: "PENDING")

    Note over DA,EB: Autonomous Diagnostic Analysis
    DA->>EB: Emit Event ("Investigation In Progress")
    EB->>L: Trigger Lambda
    L->>DDB: Lookup Jira Issue Key by taskId
    L->>JIRA: POST /rest/api/3/issue/{key}/comment (Add Step Progress Update)

    Note over DA,EB: Diagnostics & RCA Concluded
    DA->>EB: Emit Event ("Investigation Completed", RCA & Recommendations)
    EB->>L: Trigger Lambda
    L->>DDB: Lookup Jira Issue Key
    L->>JIRA: POST /rest/api/3/issue/{key}/comment (Publish Full RCA & Action Items)
    L->>JIRA: PUT /rest/api/3/issue/{key} (Add labels: rca-completed, transition to In Progress)
    L->>DDB: Update status to "COMPLETED"
```

### Key Architectural Components

| Component | Resource | Purpose |
| :--- | :--- | :--- |
| **Event Source** | `aws.aidevops` | DevOps Agent emits lifecycle events on investigation trigger, step progress, and completion. |
| **Event Router** | **Amazon EventBridge** | Evaluates rule pattern `{"source": ["aws.aidevops"], "detail-type": [{"prefix": "Investigation"}]}`. |
| **Execution Layer** | **AWS Lambda** (Python 3.12) | Formats rich Atlassian Document Format (ADF) payloads, calls Jira Cloud REST API v3, and queries DynamoDB. Zero pip packaging dependencies. |
| **State Tracking** | **Amazon DynamoDB** | Maps DevOps Agent `taskId` to Jira `issueKey` with PITR and AWS managed encryption. |
| **Security Layer** | **AWS Secrets Manager** | Encrypts Jira Base URL, Admin Email, API Token, and project keys with KMS. |
| **Bi-directional Inbound Trigger** | **Option 1**: AWS DevOps Agent Built-In Webhook<br/>**Option 2**: Lambda Function URL (`WebhookReceiver`) | Lets Jira trigger investigations via **Jira Automation** (Option 1, no public Lambda URL) or **Jira System Webhooks** (Option 2, supports `/investigate` comments). |

### Idempotency & Duplicate Prevention Architecture

To prevent duplicate tickets, redundant comments, or infinite loops, the architecture enforces **five layers of idempotency guards** backed by Amazon DynamoDB:

1. **Outbound Event Deduplication**: When EventBridge delivers `Investigation Created`, Lambda checks DynamoDB for `taskId`. If a record already exists (for example, from an EventBridge retry), Lambda exits without calling Jira.
2. **Duplicate RCA Protection**: When `Investigation Completed` arrives, Lambda checks if DynamoDB status is already `COMPLETED`. If so, it skips posting duplicate RCA comments.
3. **Native Webhook Correlation (Option 1)**: When Jira Automation calls AWS DevOps Agent's built-in webhook directly with `incidentId: "{{issue.key}}"`, the outbound `EventHandler` detects the existing Jira key, confirms it exists in Jira, links `taskId <-> KAN-X` in DynamoDB, and comments on that ticket instead of opening a duplicate.
4. **Inbound Jira Update Deduplication (Option 2)**: When an engineer performs routine edits on a Jira ticket (changing assignees, modifying descriptions, or moving cards on a board), `WebhookReceiver` checks DynamoDB for an active investigation (`JIRA#{issue_key}`) and ignores routine edits without spawning duplicate tasks.
5. **Echo Loop Prevention (Option 2)**: When `WebhookReceiver` starts a task from Jira, it writes `taskId <-> issue_key` into DynamoDB before EventBridge fires `Investigation Created`, so `EventHandler` skips creating a second ticket.

---

## What's Getting Deployed

When you deploy this integration, the setup script provisions the following infrastructure in your AWS account and establishes the Jira Cloud bridge:

```mermaid
flowchart LR
    subgraph Option1["Option 1: Built-In DevOps Agent Webhook (No Public Lambda URL)"]
        direction LR
        J1["Atlassian Jira Cloud"] -->|"Jira Automation + Bearer API Key"| DA1["AWS DevOps Agent Space"]
        DA1 -->|"aws.aidevops events"| EB1["Amazon EventBridge Rule"]
        EB1 --> EH1["EventHandler Lambda"]
        EH1 <--> DDB1["Amazon DynamoDB"]
        EH1 <--> SM1["AWS Secrets Manager"]
        EH1 -->|"Ack, Progress, Final RCA on Same Ticket"| J1
    end

    subgraph Option2["Option 2: Lambda Webhook Bridge (HMAC-SHA256 or API Key)"]
        direction LR
        J2["Atlassian Jira Cloud"] -->|"System Webhook + ?token=..."| WH2["WebhookReceiver Lambda URL"]
        WH2 -->|"Ops Agent JSON + HMAC-SHA256 or Bearer"| DA2["AWS DevOps Agent Space"]
        WH2 -->|"Immediate Ack (when sync)"| J2
        DA2 -->|"aws.aidevops events"| EB2["Amazon EventBridge Rule"]
        EB2 --> EH2["EventHandler Lambda"]
        EH2 <--> DDB2["Amazon DynamoDB"]
        WH2 <--> DDB2
        EH2 <--> SM2["AWS Secrets Manager"]
        WH2 <--> SM2
        EH2 -->|"Issues, Comments, Final RCA"| J2
    end
```

### 1. AWS CloudFormation Stack (`devops-agent-jira-integration`)
| Provisioned AWS Resource | Resource Name / Identifier | Deployed In | Purpose |
| :--- | :--- | :--- | :--- |
| **AWS Secrets Manager Secret** | `devops-agent/jira-credentials` | Both Options | Encrypted with AWS KMS; securely stores Jira Base URL, email, API token, project key (`KAN`), issue type, and (Option 2) webhook secret token. |
| **Amazon DynamoDB Table** | `devops-agent-jira-mappings` | Both Options | Pay-per-request billing, PITR enabled, server-side encrypted; maps DevOps Agent `taskId` to Jira `issueKey`. |
| **AWS Lambda: Event Handler** | `devops-agent-jira-integration-EventHandler` | Both Options | Python 3.12 (256 MB, 60s timeout); processes EventBridge `aws.aidevops` lifecycle events, correlates native webhook triggers, and manages Jira issues via REST API v3. |
| **Amazon EventBridge Rule** | `devops-agent-jira-integration-InvestigationRule` | Both Options | Filters events with `source: ["aws.aidevops"]` and `detail-type: [{"prefix": "Investigation"}]` to trigger `EventHandler`. |
| **AWS Lambda: Webhook Receiver** | `devops-agent-jira-integration-WebhookReceiver` | Option 2 Only | Python 3.12 with HTTPS Function URL; receives inbound Jira System Webhooks (e.g. `/investigate` comments) when `DeployWebhookReceiver=true`. |
| **Lambda Function URL** | `https://<id>.lambda-url.<region>.on.aws/` | Option 2 Only | Inbound endpoint for Jira System Webhooks, protected by a 32-character shared secret token. |
| **IAM Execution Role** | `devops-agent-jira-integration-ExecutionRole` | Both Options | Least-privilege role scoped to DynamoDB table, Secrets Manager secret ARN, EventBridge, and CloudWatch Logs. |
| **CloudWatch Log Groups** | `/aws/lambda/devops-agent-jira-integration-*` | Both Options | 30-day retention logging for diagnostics and auditability. |

### 2. Atlassian Jira Cloud Resources Synchronized
| Jira Resource | Details |
| :--- | :--- |
| **Automated Investigation Issues** | Automatically created in project `KAN` with summary, context panel, and deep link to the AWS Console DevOps Agent Space. |
| **Diagnostic Journal Comments** | Appends step-by-step progress notes to the Jira ticket as the agent correlates logs, metrics, and traces. |
| **Root Cause Analysis (RCA)** | Success panel containing root cause summary, affected resource ARNs, and recommended remediations. |
| **Labels & Tags** | Attaches `aws-devops-agent`, `automated-investigation`, `rca-completed`, and `aws-<region>`. |
| **Workflow Status Transitions** | Automatically transitions ticket status (e.g. to *In Progress*). |

---

## Minimum Requirements

Before deploying this integration, ensure your environment meets the following baseline requirements:

### 1. AWS Account & Services
| Requirement | Minimum Specification | Details |
| :--- | :--- | :--- |
| **AWS Account** | Standard / Organizations Member | Access to the AWS Management Console and CloudShell. |
| **Target Region** | `us-east-1` (or supported region) | Region where your AWS DevOps Agent Space is active. |
| **AWS DevOps Agent** | Active Agent Space | Configured Agent Space (`aspc-xxxx`) in your target AWS account. |
| **DevOps Agent Webhook** | **Mandatory Prerequisite** | Built-in webhook created under **Agent Space > Capabilities > Webhooks** with its **Webhook URL** and **HMAC Secret** (for Option 2) or **API Key** (for Option 1 or Option 2). Required by the setup script. |
| **IAM Permissions** | Administrator or Custom Policy | Deployment requires permissions to provision:<br>- `cloudformation:*`<br>- `lambda:*` (including Function URLs)<br>- `dynamodb:*`<br>- `events:*` (EventBridge Rules & Bus PutEvents)<br>- `secretsmanager:*`<br>- `iam:CreateRole`, `iam:PutRolePolicy`, `iam:PassRole` |
| **Shell Environment** | **AWS CloudShell** *(Recommended)* | Native CloudShell comes pre-configured with AWS CLI v2, `jq`, `zip`, Python 3, and authenticated session credentials. |

### 2. Atlassian Jira Cloud
| Requirement | Minimum Specification | Details |
| :--- | :--- | :--- |
| **Jira Edition / Space** | **Option A: Jira Software (Kanban)**<br/>**Option B: Jira Service Management (Incident response)** | Both templates are supported and selectable at deploy time (`--jira-space kanban` or `--jira-space jsm`). |
| **User Role** | Site Administrator, Project Admin, or Service Agent | Account must have permission to create issues/incidents, add comments, update labels, transition statuses, and configure automation/webhooks. |
| **Authentication** | Atlassian API Token | Generated at [id.atlassian.com/manage-profile/security/api-tokens](https://id.atlassian.com/manage-profile/security/api-tokens). |
| **Target Space / Project** | **Kanban** (e.g. `KAN`) or **Incident response** (e.g. `INC`) | Kanban uses `Task`/`Bug`; JSM Incident response uses `[System] Incident` / `Incident` (auto-resolved during setup). |

### 3. Local Machine Tooling *(Only needed if NOT using AWS CloudShell)*
If deploying from your local workstation instead of AWS CloudShell:
- **OS**: Linux, macOS, or Windows with WSL / Git Bash.
- **AWS CLI**: v2.15.0 or higher, authenticated via `aws configure` or AWS IAM Identity Center (SSO).
- **Utilities**: `bash` (4.x+), `curl`, `jq` (1.6+), `zip`.
- **Python**: Python 3.10+ (if running synthetic simulation scripts locally).
- **Node.js & npm** *(Optional)*: Node.js 18+ and `aws-cdk` (only required if deploying via the TypeScript CDK stack).

---

## Step-by-Step Implementation Guide

Follow the five sequenced steps below to configure, deploy, secure, and verify the integration:

---

### Step 1: Set Up Atlassian Jira Space & API Credentials

1. **Access Jira Cloud**: Sign in to your Atlassian site (e.g., `https://mycompany.atlassian.net`).
   > [!TIP]
   > You can copy your Jira Base URL directly from your browser's address bar:
   >
   > <p align="center">
   >   <img src="docs/images/jira-base-url-address-bar.png" alt="Copy Jira Base URL from Address Bar" width="650" />
   > </p>

2. **Choose Your Jira Space Template** *(selectable during deployment)*:

   | Feature | Space Option 1: Jira Software (**Kanban**) | Space Option 2: Jira Service Management (**Incident response**) |
   | :--- | :--- | :--- |
   | **Best for** | Fastest setup on standard Jira Software | Dedicated SRE / ITSM incident management |
   | **Work item type** | `Task` or `Bug` | `[System] Incident` or `Incident` *(auto-resolved)* |
   | **AI comment visibility** | Standard comments | Private **Internal notes** (`sd.public.comment`), hidden from external portal customers |
   | **Workflow transitions** | `To Do` -> `In Progress` | `Open` -> `Investigating` / `Work in progress` *(human responders handle `Resolved`)* |
   | **How tickets trigger AWS** | `aws-devops-agent` label or `/investigate` comment | Any new `[System] Incident` / `Incident` *(no manual labels required)* |
   | **Deploy flag / env var** | `--jira-space kanban` (`JIRA_SPACE_TYPE=kanban`) | `--jira-space jsm` (`JIRA_SPACE_TYPE=jsm`) |

   - Create either a **Kanban** space (e.g. Project Key `KAN`) or an **Incident response** space (e.g. Project Key `INC`) in Jira.
   - **Important**: Under **Project settings > Fields / Request types**, make sure optional custom fields (*Affected services*, *Approvers*, *Component*, etc.) are **not** marked as strictly *Required* on the create screen so AWS Lambda can create tickets via REST API.

3. **Generate an Atlassian API Token**:
   - Navigate to **[Atlassian Security > API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens)**.
   - Click **Create API token** *(select the standard option, not "with scopes")*.
   - **Name**: `aws_devops_agent`.
   - **Expires on**: Select your preferred expiration (up to 1 year).

   <p align="center">
     <img src="docs/images/create-jira-api-token.png" alt="Create Atlassian API Token" width="550" />
   </p>

   - Click **Create** and copy the token immediately.

4. **Verify Connectivity (Pre-Flight Check)**:
   Run these curl checks from CloudShell or your terminal to verify API authentication and project permissions:
   ```bash
   # Test Authentication
   curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" \
     -H "Accept: application/json" \
     "https://mycompany.atlassian.net/rest/api/3/myself"

   # Test Project Access (replace YOUR_PROJECT_KEY with KAN or INC)
   curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" \
     -H "Accept: application/json" \
     "https://mycompany.atlassian.net/rest/api/3/project/YOUR_PROJECT_KEY"
   ```

---

### Step 2: Set Up AWS DevOps Agent Space

1. In the AWS Management Console, navigate to **AWS DevOps Agent** in your target region (e.g. `us-east-1`).
2. Open **Agent spaces** and click the **Create agent space** button:

   <p align="center">
     <img src="docs/images/create-agent-space.png" alt="Create Agent Space" width="700" />
   </p>

3. **Step 1 - Agent Space Properties**:
   - **Agent space name**: Enter a name (e.g., `jira-integration` or `DevOpsSpace-Prod`).
   - **Description**: Enter a description (e.g., `AWS DevOps Agent to Atlassian Jira Cloud Integration`).
   - **Enable web app**: Select *Auto-create a new DevOps Agent role*.
   - Click **Next**.

   <p align="center">
     <img src="docs/images/create-agent-space-1.png" alt="Agent Space Properties" width="700" />
   </p>

4. **Step 2 - Agent Scope**:
   - **Account scope**: Select *Individual accounts* (or Organization scope if managing across AWS Organizations).
   - **Primary account role**: Select *Auto-create a new DevOps Agent role*.
   - Click **Next**.

   <p align="center">
     <img src="docs/images/create-agent-space-2.png" alt="Agent Scope" width="700" />
   </p>

5. **Step 3 - Additional Configuration (Optional)**:
   - **Content safety guardrail**: Enabled by default to screen prompts and violations.
   - **Encryption**: Keep *AWS owned key* (or select Customer managed KMS key).
   - Click **Next**.

   <p align="center">
     <img src="docs/images/create-agent-space-3.png" alt="Additional Configuration" width="700" />
   </p>

6. **Step 4 - Review and Create**:
   - Review your settings and click **Create agent space**.

   <p align="center">
     <img src="docs/images/create-agent-space-4.png" alt="Review and Create Agent Space" width="700" />
   </p>

7. **Locate your Agent Space Name or Space ID**:
   Once created, you can use either your **Agent Space Name** (e.g., `jira-integration`) or your **Space ID UUID**:
   > [!TIP]
   > You can copy the Space ID (UUID format, e.g. `3f1e5f09-659d-4073-a7a5-2b5ca9e633bd`) directly from the console's top breadcrumb navigation:
   >
   > <p align="center">
   >   <img src="docs/images/aws-devops-agent-space-id.png" alt="AWS DevOps Agent Space ID Breadcrumb" width="650" />
   > </p>
   > *(The setup script supports entering either the Space Name or the Space ID and automatically resolves names to the underlying ID).*

8. **Create the Built-In Webhook in AWS DevOps Agent (Mandatory Prerequisite)**:
   Before running Step 3 in CloudShell, create the inbound webhook inside your Agent Space:
   - Open your Agent Space (e.g. `jira-integration`) and select the **Capabilities** tab.
   - Scroll to **Webhooks** and click **Add webhook** (generic webhook).
   - Choose your authentication type:
     - **HMAC** (shared secret for HMAC-SHA256 `x-amzn-event-timestamp` and `x-amzn-event-signature` headers; requires Option 2 Lambda Bridge).
     - **API Key** (Bearer token in `Authorization: Bearer <token>`; works with Option 1 Direct Jira Automation or Option 2 Lambda Bridge).
   - Copy and save both the **Webhook URL** and the generated **HMAC Secret / API Key**. The CloudShell setup script requires both values before deployment.

9. *(Optional)* Under **Capability Providers**, you can enable the **Atlassian Remote MCP Server** (`https://mcp.atlassian.com/v2/mcp`) so the agent's AI reasoning loop can query Jira and Confluence runbooks during investigations.

---

### Step 3: Deploy via AWS CloudShell

#### Option A: Interactive Wizard (Recommended)
1. Open **[AWS CloudShell](https://console.aws.amazon.com/cloudshell/)** in your target region (`us-east-1`).
2. Clone the repository and execute the setup wizard:
   ```bash
   git clone https://github.com/ksravikumar2005/devops-agent-jira.git
   cd devops-agent-jira
   bash cloudshell-setup.sh
   ```

   <p align="center">
     <img src="docs/images/cloudshell-setup.png" alt="CloudShell Setup Wizard Launch" width="700" />
   </p>

3. Follow the interactive prompts:
   - **Target Region**: Confirm `us-east-1`.
   - **Agent Space**: Enter your Space Name or Space ID (e.g. `jira-integration`).
   - **Inbound Trigger Option**:
     - Choose **`1`** for **Option 1: Direct Jira Automation -> AWS DevOps Agent Built-In Webhook (API Key / Bearer)** *(no public Lambda URL created)*.
     - Choose **`2`** for **Option 2: Lambda Webhook Bridge -> AWS DevOps Agent Webhook (HMAC-SHA256 or API Key)** *(required for HMAC-SHA256 signing and Jira System Webhooks)*.
   - **AWS DevOps Agent Built-In Webhook**:
     - Enter your **DevOps Agent Webhook URL** (from AWS Console: **AWS DevOps Agent > Agent Space > Capabilities > Webhooks**).
     - Select **Authentication Type**: `1` for **HMAC-SHA256** (`x-amzn-event-timestamp` + `x-amzn-event-signature` headers; automatically enables Option 2 Lambda Bridge so Lambda signs requests on Jira's behalf) or `2` for **API Key** (`Authorization: Bearer <token>`).
     - Paste your **HMAC Secret** or **API Key** (stored encrypted in AWS Secrets Manager).
   - **Jira Space Template**:
     - Choose **`1`** for **Jira Software (Kanban)** *(defaults to `Task`/`Bug` and standard comments)*.
     - Choose **`2`** for **Jira Service Management (Incident response)** *(defaults to `[System] Incident` / `Incident` and private internal responder notes)*.
   - **Jira Base URL**: Enter `https://mycompany.atlassian.net` (trailing slashes are sanitized automatically).
     > <p align="center">
     >   <img src="docs/images/jira-base-url-address-bar.png" alt="Copy Jira Base URL from Address Bar" width="650" />
     > </p>
   - **Email & Token**: Enter your Jira email and paste your API token.
   - **Project Key**: Enter your project key (e.g. `KAN` for Kanban or `INC` for Incident response).
   - **Issue Type**: Automatically resolves `Task`/`Bug` (Kanban) or `[System] Incident`/`Incident` (JSM Incident response).

   <p align="center">
     <img src="docs/images/cloudshell-setup-1.png" alt="CloudShell Interactive Setup & Verification" width="700" />
   </p>

4. **Automated Live Verification**:
   The script prompts you to run live verification. Scenario 1 submits an actual investigation to AWS DevOps Agent, routes it to EventBridge, creates a live ticket in Jira (`KAN-5`), and prints your next steps:

   <p align="center">
     <img src="docs/images/cloudshell-setup-2.png" alt="CloudShell Verification Success" width="700" />
   </p>

#### Option B: Headless Non-Interactive Mode (Zero Prompts)
```bash
export AWS_REGION="us-east-1"
export AGENT_SPACE_NAME="DevOpsSpace-Prod" # Or export AGENT_SPACE_ID="..."
export INBOUND_MODE="lambda"               # "native" (Option 1 API Key) or "lambda" (Option 2 HMAC or API Key)
export DEVOPS_AGENT_WEBHOOK_URL="https://..."
export DEVOPS_AGENT_WEBHOOK_AUTH_TYPE="hmac" # "hmac" (HMAC-SHA256) or "api_key" (Bearer token)
export DEVOPS_AGENT_WEBHOOK_SECRET="your_hmac_secret_or_api_key"
export JIRA_SPACE_TYPE="jsm"               # "kanban" (Jira Software) or "jsm" (Incident response)
export JIRA_URL="https://mycompany.atlassian.net"
export JIRA_EMAIL="admin@mycompany.com"
export JIRA_TOKEN="your_atlassian_api_token"
export JIRA_PROJECT="INC"                  # e.g. KAN for Kanban, INC for Incident response
export JIRA_ISSUE_TYPE="Incident"          # Task for Kanban, Incident/[System] Incident for JSM
export TEST_SCENARIO="1"

bash cloudshell-setup.sh --non-interactive
```

*(You can also pass CLI flags directly: `bash cloudshell-setup.sh --inbound-mode native --jira-space jsm` or `bash cloudshell-setup.sh --inbound-mode lambda --jira-space kanban`).*

#### What Gets Automated:
* Deploys the CloudFormation stack (`devops-agent-jira-integration`) with `DeployWebhookReceiver=false` (Option 1) or `DeployWebhookReceiver=true` (Option 2).
* Stores Jira credentials in AWS Secrets Manager (`devops-agent/jira-credentials`).
* Provisions the DynamoDB state table (`devops-agent-jira-mappings`) with idempotency guards.
* Configures the EventBridge rule filtering `aws.aidevops` events and deploys the `EventHandler` Lambda (plus `WebhookReceiver` Lambda if Option 2 was selected).

---

### Step 4: Connect Jira to Trigger AWS DevOps Agent

Follow the setup instructions below for the inbound option you selected in Step 3.

---

#### Option 1: AWS DevOps Agent Built-In Webhook + Jira Automation *(Recommended)*

This option connects Jira directly to your AWS DevOps Agent Space using native Bearer Token authentication, without exposing any public AWS Lambda Function URL.

##### 4A. Create the Built-In Webhook in AWS DevOps Agent
1. In the AWS Management Console, open **AWS DevOps Agent** > **Agent spaces** and select your Agent Space (e.g. `jira-integration`).
2. Open the **Capabilities** tab and scroll to **Webhooks**.
3. Click **Add webhook** (generic webhook).
4. Choose **API Key (Bearer Token)** authentication.
5. Copy both the **Webhook URL** and the generated **API Key** immediately.

##### 4B. Create a Jira Automation Rule ("Send web request")
1. In Jira, open your project (`KAN` or `INC`) and go to **Project settings** > **Automation** *(or **Settings > System > Global automation**)*, then click **Create rule**.
2. **Trigger**: Select **Work item created** *(or **Issue created**)*. You can also add a second rule for **Issue commented** (when comment contains `/investigate`).
3. **Condition** *(choose based on your Jira Space Template)*:
   - **If using Jira Service Management (`Incident response`)**: `Work Type` (or `Issue Type`) **equals** `[System] Incident` *(or `Incident`)*, with **no manual labels needed**.
   - **If using Jira Software (`Kanban`)**: `Labels` **contains any of** `aws-devops-agent`, `incident`, `alert`.
   - *(Optional for both)* Add `Labels` **does not contain** `automated-investigation` so tickets opened *by* AWS DevOps Agent do not re-trigger the automation rule.
4. **Action**: Click **Add an action** and choose **Send web request**:
   - **Web request URL**: Paste your **AWS DevOps Agent Space Webhook URL**.
   - **HTTP method**: `POST`
   - **Web request body**: Select **Custom data**.
   - **Headers**: Click **Add header**:
     - Header name: `Authorization`
     - Header value: `Bearer <YOUR_DEVOPS_AGENT_API_KEY>` *(check the **Hidden** box to mask the token in logs)*.
   - **Custom data (JSON body)**:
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
   - *(Optional)* Check **Delay execution of subsequent rule actions until we've received a response for this web request** if you want full response details visible in the rule's Audit Log.
5. Name your rule (e.g. `Trigger AWS DevOps Agent Investigation`) and click **Turn on rule**.
6. **Built-in Troubleshooting**: Whenever a ticket is created, click **Audit log** inside Jira Automation to see the exact HTTP status (`200 OK`) and response returned by AWS DevOps Agent!

> [!NOTE]
> **Automatic Ticket Correlation (Zero Duplicates)**: Because `incidentId` and `title` include `{{issue.key}}`, when AWS DevOps Agent emits `Investigation Created` and `Investigation Completed` to EventBridge, our `EventHandler` Lambda automatically links the investigation back to that exact Jira ticket and posts progress updates and the final Root Cause Analysis (RCA) directly onto it without creating a duplicate ticket.

---

#### Option 2: Lambda Webhook Bridge -> AWS DevOps Agent Webhook (HMAC-SHA256 or API Key)

Use this option if you selected **HMAC-SHA256** authentication on your AWS DevOps Agent Webhook (since Jira cannot compute dynamic HMAC-SHA256 signatures natively), or if you prefer standard Jira System Webhooks with built-in `/investigate` comment commands.

How the Lambda Bridge works:
1. Jira System Webhooks send raw Jira events (`created`, `updated`, `resolved`, `closed`, `/investigate`) to your secured Lambda URL (`?token=...`).
2. `WebhookReceiver` Lambda transforms the Jira event into the exact AWS DevOps Agent Incident Webhook schema (`eventType`, `incidentId`, `action`, `priority`, `title`, `description`, `timestamp`, `service`, `data`).
3. Lambda signs the serialized JSON payload with **HMAC-SHA256** (`base64(hmac_sha256(secret, "<timestamp>:<payload_json>"))`) in `x-amzn-event-timestamp` and `x-amzn-event-signature` headers (or attaches `Authorization: Bearer <API_KEY>` if `api_key` auth was selected) and posts it to your AWS DevOps Agent Webhook URL.

1. Retrieve your full secured URL from CloudFormation & Secrets Manager:
   ```bash
   WEBHOOK_URL=$(aws cloudformation describe-stacks \
     --stack-name devops-agent-jira-integration \
     --region us-east-1 \
     --query "Stacks[0].Outputs[?OutputKey=='JiraWebhookUrl'].OutputValue" \
     --output text)

   WEBHOOK_TOKEN=$(aws secretsmanager get-secret-value \
     --secret-id "devops-agent/jira-credentials" \
     --region us-east-1 \
     --query "SecretString" --output text | jq -r '.webhook_secret_token')

   echo -e "\nSecured Webhook URL:\n${WEBHOOK_URL}?token=${WEBHOOK_TOKEN}\n"
   ```
   *(You can also view the raw `JiraWebhookUrl` output directly in the AWS CloudFormation Console)*:

   <p align="center">
     <img src="docs/images/cloudformation-jira-webhook-1.png" alt="CloudFormation Outputs Tab JiraWebhookUrl" width="700" />
   </p>

2. In Atlassian Jira Cloud:
   - Click the gear icon (**Settings**) in the top right header.
   - Navigate to **System > Webhooks** (under *Advanced* in the left sidebar).
   - Click **+ Create a Webhook** (top right).
   - Configure:
     - **Name**: `AWS DevOps Agent Integration`
     - **Status**: `Enabled`
     - **URL**: Paste your full secured URL (including `?token=...`). Any request lacking this cryptographic token is rejected with **HTTP 403 Forbidden**.
     - **Secret**: Leave blank (*the token in the URL authenticates requests*).

     <p align="center">
       <img src="docs/images/jira-webhook-2.png" alt="Jira Webhook Configuration" width="700" />
     </p>

     - **Issue related events**:
       - Check **Issue**: `created`, `updated`
       - Check **Comment**: `created` (and `updated`)

     <p align="center">
       <img src="docs/images/jira-webhook-3.png" alt="Jira Webhook Events Checklist" width="700" />
     </p>

     - *(Optional JQL Filter)*: `project = "KAN"` (or leave blank to send all projects).
   - Scroll to the bottom of the page and click **Create**.

---

### Step 5: Live Verification & Testing

Verify both directions of the incident management lifecycle:

#### Scenario 1: Outbound Flow (AWS DevOps Agent -> Jira)
Trigger a real autonomous investigation from CloudShell using the official AWS CLI:
```bash
bash scripts/create-real-investigation.sh \
  "Investigate High Latency Anomaly on Checkout API" \
  "CloudWatch metrics indicate elevated p99 latency exceeding 4500ms on ALB target group."
```

You can view the active investigation in your **AWS DevOps Agent Incident Response Dashboard**:

<p align="center">
  <img src="docs/images/investigation-devops-agent-1.png" alt="AWS DevOps Agent Incident Response Dashboard" width="700" />
</p>

* **Observed in Jira**:
  1. A new incident ticket is automatically created in project `KAN`.
  2. Diagnostic journal updates stream into ticket comments.
  3. When complete, the full **Root Cause Analysis (RCA)**, affected resources, and remediation action items are posted directly into the Jira ticket comments, and the label `rca-completed` is applied!

#### Scenario 2: Inbound Flow (Jira -> AWS DevOps Agent)
Test triggering DevOps Agent from Jira:
* **If using Option 1 (AWS DevOps Agent Built-In Webhook + Jira Automation)**:
  1. Create a new ticket in project `KAN` with label `aws-devops-agent` (or issue type `Incident`).
  2. Open **Project settings > Automation > Audit log** to confirm Jira sent `HTTP 200 OK` to your Agent Space Webhook.
  3. Watch the Jira ticket: `EventHandler` automatically links the task to that same ticket, posts the **Task ID** and AWS Console link, and posts the final Root Cause Analysis (RCA) when done!
* **If using Option 2 (Lambda Webhook Receiver + Jira System Webhook)**:
  1. Open any existing ticket (e.g. `KAN-4`) or create a new ticket in project `KAN`.
  2. Post a comment `/investigate` *(or attach the label `aws-devops-agent` to the ticket)*.
  3. The webhook receiver authenticates the shared secret token, starts an investigation in AWS, replies immediately with the **Task ID** and AWS Console deep link, and `EventHandler` posts the final Root Cause Analysis (RCA) back to that same Jira ticket!

---

## Teardown & Cleanup Options

When you need to remove the integration and delete all provisioned AWS resources:

### Option 1: Via the Setup Script
```bash
# Interactive cleanup (prompts for confirmation)
bash cloudshell-setup.sh --cleanup

# Automated non-interactive cleanup (skips confirmation prompt)
bash cloudshell-setup.sh --cleanup --force
```

### Option 2: Using the Dedicated Cleanup Script
```bash
bash scripts/cleanup.sh
```

### Resources Cleaned Up:
- **CloudFormation Stack**: Deletes `devops-agent-jira-integration` (Lambda functions, EventBridge rule, IAM roles, log groups).
- **AWS Secrets Manager**: Permanently removes `devops-agent/jira-credentials` without recovery delay.
- **Amazon DynamoDB**: Drops the state tracking table `devops-agent-jira-mappings`.

---

### Method B: AWS CloudFormation Direct Deployment

If deploying via CI/CD or AWS CloudFormation Console:

1. Store your credentials in AWS Secrets Manager:
   ```bash
   aws secretsmanager create-secret \
     --name "devops-agent/jira-credentials" \
     --description "Jira Cloud credentials for DevOps Agent" \
     --secret-string '{"jira_base_url":"https://mycompany.atlassian.net","jira_user_email":"admin@mycompany.com","jira_api_token":"YOUR_TOKEN","jira_project_key":"OPS","jira_issue_type":"Incident"}'
   ```

2. Package and deploy `template.yaml`:
   ```bash
   # Package Lambda code
   cd src/lambda && zip -r /tmp/lambda.zip ./*.py && cd ../..

   # Option 1 (Recommended: DevOps Agent Built-In Webhook, no public Lambda URL):
   DEPLOY_WEBHOOK_RECEIVER="false"
   # Option 2 (Lambda Webhook Receiver + Jira System Webhooks):
   # DEPLOY_WEBHOOK_RECEIVER="true"

   # Deploy CloudFormation stack
   aws cloudformation deploy \
     --template-file template.yaml \
     --stack-name devops-agent-jira-integration \
     --parameter-overrides \
       SecretName="devops-agent/jira-credentials" \
       DynamoDBTableName="devops-agent-jira-mappings" \
       AgentSpaceId="default" \
       DeployWebhookReceiver="${DEPLOY_WEBHOOK_RECEIVER}" \
     --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM

   # Update EventHandler Lambda function code
   aws lambda update-function-code \
     --function-name devops-agent-jira-integration-EventHandler \
     --zip-file fileb:///tmp/lambda.zip

   # (Option 2 only) Update WebhookReceiver Lambda function code
   if [ "$DEPLOY_WEBHOOK_RECEIVER" = "true" ]; then
     aws lambda update-function-code \
       --function-name devops-agent-jira-integration-WebhookReceiver \
       --zip-file fileb:///tmp/lambda.zip
   fi
   ```

---

### Method C: AWS CDK (TypeScript) Deployment

For teams using Infrastructure as Code (IaC) pipelines:

```bash
cd cdk
npm install
npx cdk bootstrap

# Option 1: AWS DevOps Agent Built-In Webhook (no public Lambda Function URL)
npx cdk deploy \
  --context secretName="devops-agent/jira-credentials" \
  --context deployWebhookReceiver=false

# Option 2: Lambda Webhook Receiver + Jira System Webhook
npx cdk deploy \
  --context secretName="devops-agent/jira-credentials" \
  --context deployWebhookReceiver=true
```

---

## Useful Jira Filters, Queues & Dashboards (JQL)

Monitor and triage AWS DevOps Agent investigations using these JQL queries:

* **For Jira Software (Kanban, e.g. project `KAN`)**:
  ```jql
  project = "KAN" AND labels = "aws-devops-agent" AND statusCategory != Done ORDER BY created DESC
  ```
* **For Jira Service Management (Incident response, e.g. project `INC`)**:
  ```jql
  project = "INC" AND issuetype in ("[System] Incident", "Incident") AND statusCategory != Done ORDER BY priority DESC, created DESC
  ```
* **Tickets / Incidents Ready for Review (RCA Completed)**:
  ```jql
  labels = "rca-completed" AND statusCategory != Done ORDER BY updated DESC
  ```
* **High & Critical Cloud Incidents**:
  ```jql
  labels = "aws-devops-agent" AND priority in (High, Highest, Critical) ORDER BY created DESC
  ```

---

## Synthetic & Direct Testing Utilities

In addition to live AWS investigations (Step 5), the repository includes automated simulation scripts to test webhook handling and EventBridge event ingestion:

```bash
bash scripts/test-integration.sh
```

Or test Lambda directly without publishing to EventBridge:
```bash
bash scripts/test-integration.sh --direct
```

Or run the Python simulator:
```bash
python3 scripts/simulate-investigation.py --region us-east-1 --space-id 3f1e5f09-659d-4073-a7a5-2b5ca9e633bd
```

### What you will observe in Jira:
1. **Ticket Creation**: A new issue created in your project with summary `[AWS DevOps Agent] Synthetic Test: Spikeline Latency Anomaly...`
2. **Context Block**: ADF Info panel with AWS Account ID, Region, Agent Space ID, Task ID, and a direct link to the AWS DevOps Agent Console.
3. **Investigation Update**: An informational comment noting log ingestion and trace correlation.
4. **Root Cause Analysis (RCA)**: A formatted green success panel with root cause analysis, affected resources bullet list, recommended remediations, and links to trace artifacts.

---

## Repository Structure

```text
devops-agent-jira/
|-- README.md                      # Complete overview and quickstart guide
|-- cloudshell-setup.sh            # 1-line CloudShell entrypoint script
|-- setup-jira-integration.sh      # Interactive, validated bash setup wizard
|-- template.yaml                  # AWS CloudFormation deployment template
|-- .env.example                   # Environment configuration template
|-- .gitignore                     # Standard Git ignore rules
|-- LICENSE                        # MIT License
|
|-- docs/                          # Detailed operational documentation
|   |-- ARCHITECTURE.md            # Technical architecture, schemas & data models
|   |-- INSTALL.md                 # Detailed step-by-step setup guide
|   `-- JIRA_CONFIGURATION.md      # Jira issue types, fields & webhook guides
|
|-- src/
|   `-- lambda/                    # Production serverless source code (Python 3.12)
|       |-- event_handler.py       # Main EventBridge consumer & router
|       |-- jira_client.py         # Zero-dependency Jira Cloud REST API v3 client (ADF)
|       |-- webhook_receiver.py    # Inbound Jira webhook listener
|       `-- requirements.txt       # Python runtime dependencies
|
|-- cdk/                           # AWS CDK TypeScript alternative deployment
|   |-- bin/cdk.ts                 # CDK entry point
|   |-- lib/devops-agent-jira-stack.ts  # CDK Stack definition
|   |-- package.json               # Node.js dependencies
|   |-- tsconfig.json              # TypeScript configuration
|   `-- cdk.json                   # CDK toolkit configuration
|
|-- events/                        # Sample EventBridge test payloads
|   |-- sample-investigation-created.json
|   |-- sample-investigation-in-progress.json
|   |-- sample-investigation-completed.json
|   `-- sample-investigation-failed.json
|
`-- scripts/                       # Operational & testing utilities
    |-- test-integration.sh        # End-to-end EventBridge test emitter
    |-- simulate-investigation.py  # Python simulation & verification utility
    `-- cleanup.sh                 # Safe teardown & resource removal script
```

---

## Security & Compliance

- **No Hardcoded Credentials**: API tokens, base URLs, and emails are strictly stored in AWS Secrets Manager and retrieved dynamically at runtime.
- **Least Privilege IAM**: The Lambda execution role has targeted policies restricted to the designated Secrets Manager secret, DynamoDB table ARN, and EventBridge buses.
- **Data Protection**: DynamoDB is configured with Point-In-Time Recovery (PITR) and AES-256 AWS managed encryption at rest. All API communication with Atlassian Cloud occurs over HTTPS (TLS 1.3).

---

## Contributing

Contributions, feature requests, and issue reports are welcome! Please open an issue or pull request to [https://github.com/ksravikumar2005/devops-agent-jira](https://github.com/ksravikumar2005/devops-agent-jira).

---

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
