# AWS DevOps Agent to Atlassian Jira Cloud Integration

[![AWS](https://img.shields.io/badge/AWS-EventBridge%20%7C%20Lambda%20%7C%20DynamoDB-orange.svg)](https://aws.amazon.com/)
[![Jira](https://img.shields.io/badge/Jira%20Cloud-REST%20API%20v3%20(ADF)-blue.svg)](https://developer.atlassian.com/cloud/jira/platform/rest/v3/intro/)
[![CloudShell Ready](https://img.shields.io/badge/AWS%20CloudShell-Interactive%20Setup-green.svg)](https://aws.amazon.com/cloudshell/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

> **Bi-Directional Incident Management and Root Cause Analysis (RCA) Bridge**  
> Connects **Atlassian Jira Cloud** directly to **AWS DevOps Agent's built-in Webhook** via **Jira Automation** (zero public Lambda URLs), and streams live investigation progress and Root Cause Analysis back into Jira via **Amazon EventBridge**, **AWS Lambda**, and **Amazon DynamoDB**.

Based on the official AWS DevOps Architecture:
- [AWS DevOps Blog: Integrate AWS DevOps Agent with third-party tools using Amazon EventBridge](https://aws.amazon.com/blogs/devops/integrate-aws-devops-agent-with-third-party-tools-using-amazon-eventbridge/)
- [aws-samples/sample-aws-devops-agent-eventbridge-integration](https://github.com/aws-samples/sample-aws-devops-agent-eventbridge-integration)

---

## Core Capabilities: Bi-Directional Closed-Loop Integration

### 1. Inbound Investigation Trigger (Jira -> AWS DevOps Agent)
* **Direct to AWS DevOps Agent Built-In Webhook**: **Jira Automation** ("Send web request") sends the Ops Agent incident JSON payload directly to your **AWS DevOps Agent Space Webhook** (`https://event-ai.<region>.api.aws/webhook/generic/<id>`) using **API Key (Bearer Token)** authentication (`Authorization: Bearer <API_KEY>`).
* **Zero Public AWS Endpoints**: No public AWS Lambda Function URL or API Gateway is provisioned in your AWS account.
* **Built-In Delivery Audit Log**: Every outgoing call from Jira to AWS DevOps Agent is logged inside **Jira Automation > Audit log** with exact HTTP status codes and responses.
* **Automatic Ticket Correlation (Zero Duplicates)**: Because Jira Automation passes `incidentId: "{{issue.key}}"` and `title: "[Jira {{issue.key}}] ..."`, the outbound `EventHandler` Lambda automatically links the investigation back to that exact Jira ticket and posts confirmation, progress updates, and the final RCA onto that same ticket.

### 2. Outbound Ticket Creation & Updates (AWS DevOps Agent -> Jira)
* **Automated Ticket Creation from Non-Jira Sources**: Whenever a new investigation begins in AWS DevOps Agent from any non-Jira source (such as Amazon CloudWatch alarms, AWS Console, AWS CLI, automated EventBridge rules, or third-party monitoring), `EventHandler` Lambda automatically creates a corresponding Jira ticket in your project.
* **Continuous Diagnostic & RCA Updates**: As the agent investigates your infrastructure, it posts step-by-step diagnostic updates into the Jira ticket comments. When finished, it queries AWS DevOps Agent APIs (`get-backlog-task`, `list-recommendations`, `list-journal-records`), publishes the full **Root Cause Analysis (RCA)**, affected resource ARNs, and recommended remediation steps, and applies the `rca-completed` label.
* **Two Jira Space Templates Supported at Deploy Time**:
  * **Jira Software (Kanban)**: Uses `Task`/`Bug`, standard comments, and `To Do -> In Progress -> Done` workflow.
  * **Jira Service Management (Incident response)**: Automatically resolves `[System] Incident` / `Incident`, posts AWS details as private **Internal notes** (`sd.public.comment = internal`, hidden from external portal customers), and moves incidents to `Investigating` / `Work in progress`.

---

## Complete End-to-End Implementation Sequence

```mermaid
flowchart LR
    S1["1. Set Up Jira Space and API Token"] --> S2["2. Create DevOps Agent Space and API Key Webhook"]
    S2 --> S3["3. Deploy EventBridge Stack in CloudShell"]
    S3 --> S4["4. Configure Jira Automation Rule"]
    S4 --> S5["5. Verify Outbound and Inbound Flows"]
```

| Step | Action | Description |
| :--- | :--- | :--- |
| **1** | **Set Up Atlassian Jira Cloud** | Create a **Kanban** or **Incident response** space, note your Project Key (e.g. `KAN`, `ADK`, or `INC`), and generate a standard Atlassian API token. |
| **2** | **Set Up AWS DevOps Agent & Built-In Webhook** | Create or locate your Agent Space (`us-east-1`), then create a **Built-In Webhook** under **Capabilities > Webhooks** using **API Key** auth and save the **Webhook URL** and **API Key** (mandatory prerequisite). |
| **3** | **Deploy via AWS CloudShell** | Clone this repository in CloudShell and run `bash cloudshell-setup.sh`. Enter your DevOps Agent Webhook URL + API Key, select Kanban or Incident response, and deploy EventBridge + `EventHandler` Lambda + DynamoDB. |
| **4** | **Create Jira Automation Rule** | In Jira **Project settings > Automation**, add a **Send web request** rule pointing directly to your AWS DevOps Agent Webhook URL with `Authorization: Bearer <API_KEY>` and the Ops Agent JSON body. |
| **5** | **Verify & Test Bi-Directional Flow** | Run Scenario 1 (DevOps Agent -> Jira) and Scenario 2 (Jira -> DevOps Agent Webhook) to verify ticket creation, correlation, status updates, and RCA comments. |

---

## Verifying Your Jira API Key (Pre-Flight Check)

Before running the deployment, verify your Jira Cloud URL, user email, and API token from AWS CloudShell or your local terminal:

```bash
# 1. Test Jira Authentication (Returns HTTP 200 with your user profile details)
curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" \
  -H "Accept: application/json" \
  "https://YOUR_ORG.atlassian.net/rest/api/3/myself"

# 2. List Available Project Keys in Your Jira Site
curl -s -u "YOUR_EMAIL:YOUR_API_TOKEN" \
  -H "Accept: application/json" \
  "https://YOUR_ORG.atlassian.net/rest/api/3/project" \
  | jq -r '.[] | "\(.key) (\(.name) - \(.projectTypeKey))"'
```

> [!TIP]
> **Expected Outcome**: An `HTTP/2 200 OK` response with your `displayName` and `accountId`, followed by your active Jira project keys.
> - If you receive `HTTP 401 Unauthorized`, verify that your email matches your Atlassian login and regenerate your API token.

---

## 1-Line Quickstart (AWS CloudShell)

Open **[AWS CloudShell](https://console.aws.amazon.com/cloudshell/)** in the region where your AWS DevOps Agent Space is located and paste:

```bash
git clone https://github.com/ksravikumar2005/devops-agent-jira.git && cd devops-agent-jira && bash cloudshell-setup.sh
```

The interactive wizard will:
1. Verify CloudShell dependencies and AWS STS credentials.
2. Auto-discover your active AWS DevOps Agent Space and collect your mandatory **AWS DevOps Agent Webhook URL** and **API Key**.
3. Prompt you to choose **Kanban** or **Jira Service Management (Incident response)** and validate your Jira credentials and project key via live pre-flight checks.
4. Store encrypted credentials in AWS Secrets Manager (`devops-agent/jira-credentials`).
5. Deploy CloudFormation (`EventHandler` Lambda, Amazon EventBridge rule, Amazon DynamoDB state table, least-privilege IAM role, with zero public Lambda URLs).
6. Run live verification:
   - **Scenario 1**: Trigger a real investigation in AWS DevOps Agent and verify live Jira ticket creation and RCA updates.
   - **Scenario 2**: Create a live Jira ticket and send the Ops Agent incident JSON directly to your AWS DevOps Agent Webhook URL with Bearer API Key authentication.

---

## Architecture Overview

```mermaid
flowchart LR
    SRC["Non-Jira Alert Sources (CloudWatch, Console, CLI)"] -->|"Triggers Investigation"| DA["AWS DevOps Agent Space (Built-In Webhook)"]
    JIRA["Atlassian Jira Cloud"] -->|"Jira Automation + Authorization: Bearer API Key"| DA
    DA -->|"aws.aidevops Lifecycle Events"| EB["Amazon EventBridge Rule"]
    EB --> EH["EventHandler Lambda (No Public URL)"]
    EH <--> DDB["Amazon DynamoDB (State Table)"]
    EH <--> SM["AWS Secrets Manager"]
    EH -->|"Create or Correlate Ticket, Progress Notes, Final RCA"| JIRA
```

### Event Sequence (Outbound & Correlation Lifecycle)

```mermaid
sequenceDiagram
    autonumber
    participant JIRA as Atlassian Jira Cloud
    participant DA as AWS DevOps Agent
    participant EB as Amazon EventBridge (default bus)
    participant L as AWS Lambda (EventHandler)
    participant SM as AWS Secrets Manager
    participant DDB as Amazon DynamoDB (State Table)

    Note over JIRA,DA: Inbound Path (Direct via Jira Automation)
    JIRA->>DA: POST Built-In Webhook (Bearer API Key + Ops Agent JSON with incidentId: INC-12)

    Note over DA,EB: Investigation Lifecycle Events
    DA->>EB: Emit Event (source: "aws.aidevops", detail-type: "Investigation Created")
    EB->>L: Trigger EventHandler Lambda
    L->>SM: Retrieve Cached Jira Credentials
    L->>DDB: Check taskId (Idempotency Guard)
    alt Originated from Jira (incidentId / Jira key found)
        L->>JIRA: POST /rest/api/3/issue/INC-12/comment (Ack with Task ID & Console Link)
        L->>DDB: Save Mapping (taskId <-> INC-12)
    else Originated from Non-Jira Source (CloudWatch, Console, CLI)
        L->>JIRA: POST /rest/api/3/issue (Create Ticket with ADF Context & Console Link)
        JIRA-->>L: Returns Jira Issue Key (e.g. INC-13)
        L->>DDB: Save Mapping (taskId <-> INC-13)
    end

    Note over DA,EB: Autonomous Diagnostic Analysis
    DA->>EB: Emit Event ("Investigation In Progress")
    EB->>L: Trigger EventHandler Lambda
    L->>DDB: Lookup Jira Issue Key by taskId
    L->>JIRA: POST /rest/api/3/issue/{key}/comment (Add Step Progress Update)

    Note over DA,EB: Diagnostics & RCA Concluded
    DA->>EB: Emit Event ("Investigation Completed")
    EB->>L: Trigger EventHandler Lambda
    L->>DA: Query get-backlog-task, list-recommendations, list-journal-records
    L->>DDB: Lookup Jira Issue Key & verify not already COMPLETED
    L->>JIRA: POST /rest/api/3/issue/{key}/comment (Publish Full RCA & Recommendations)
    L->>JIRA: PUT /rest/api/3/issue/{key} (Add rca-completed label & transition workflow)
    L->>DDB: Update status to "COMPLETED"
```

### Key Architectural Components

| Component | Resource | Purpose |
| :--- | :--- | :--- |
| **Inbound Trigger** | **Jira Automation -> AWS DevOps Agent Built-In Webhook** | Sends Ops Agent schema JSON directly from Jira to AWS DevOps Agent using `Authorization: Bearer <API_KEY>`. No public AWS Lambda URL is created. |
| **Event Source** | `aws.aidevops` | AWS DevOps Agent emits lifecycle events on investigation start, progress, completion, and failure. |
| **Event Router** | **Amazon EventBridge** | Evaluates rule pattern `{"source": ["aws.aidevops"], "detail-type": [{"prefix": "Investigation"}]}`. |
| **Execution Layer** | **AWS Lambda (`EventHandler`, Python 3.12)** | Correlates Jira-originated tasks, creates new tickets for non-Jira alerts, fetches deep RCA findings via AWS APIs, and posts formatted Atlassian Document Format (ADF) comments. Zero pip dependencies. |
| **State Tracking** | **Amazon DynamoDB** | Maps DevOps Agent `taskId` to Jira `issueKey` with Point-In-Time Recovery (PITR) and AWS-managed encryption. |
| **Security Layer** | **AWS Secrets Manager** | Encrypts Jira credentials, Jira space type, and DevOps Agent Webhook URL/API Key with KMS. |

### Idempotency & Duplicate Prevention

To prevent duplicate tickets, redundant comments, or infinite loops, the architecture enforces four layers of idempotency guards backed by Amazon DynamoDB:

1. **Outbound Event Deduplication**: When EventBridge delivers `Investigation Created`, `EventHandler` checks DynamoDB for `taskId`. If a record already exists (for example, from an EventBridge retry), Lambda exits without calling Jira.
2. **Jira Automation Correlation Guard**: When Jira Automation calls AWS DevOps Agent's built-in webhook directly with `incidentId: "{{issue.key}}"`, `EventHandler` extracts the Jira key (inspecting both the EventBridge event and `get_backlog_task`), verifies the ticket exists in Jira, links `taskId <-> issue_key` in DynamoDB, and comments on that ticket instead of creating a duplicate.
3. **Automation Re-Trigger Guard**: In Jira Automation, adding the condition `Labels does not contain automated-investigation` ensures tickets created by AWS DevOps Agent for non-Jira alerts never loop back into AWS.
4. **Duplicate RCA Protection**: When `Investigation Completed` arrives, `EventHandler` checks whether the DynamoDB status is already `COMPLETED` and skips duplicate RCA comments on EventBridge retries.

---

## What's Getting Deployed

### 1. AWS CloudFormation Stack (`devops-agent-jira-integration`)
| Provisioned AWS Resource | Resource Name / Identifier | Purpose |
| :--- | :--- | :--- |
| **AWS Secrets Manager Secret** | `devops-agent/jira-credentials` | Encrypted with AWS KMS; stores Jira Base URL, email, API token, project key, issue type, space type (`kanban` or `jsm`), and DevOps Agent Webhook URL/API Key. |
| **Amazon DynamoDB Table** | `devops-agent-jira-mappings` | Pay-per-request billing, PITR enabled, server-side encrypted; maps DevOps Agent `taskId` to Jira `issueKey`. |
| **AWS Lambda: Event Handler** | `devops-agent-jira-integration-EventHandler` | Python 3.12 (256 MB, 60s timeout, **no public URL**); processes EventBridge `aws.aidevops` lifecycle events and updates Jira via REST API v3. |
| **Amazon EventBridge Rule** | `devops-agent-jira-integration-InvestigationRule` | Filters events with `source: ["aws.aidevops"]` and `detail-type: [{"prefix": "Investigation"}]` to invoke `EventHandler`. |
| **IAM Execution Role** | `devops-agent-jira-integration-ExecutionRole` | Least-privilege role scoped to DynamoDB table, Secrets Manager secret ARN, DevOps Agent read APIs, and CloudWatch Logs. |
| **CloudWatch Log Group** | `/aws/lambda/devops-agent-jira-integration-EventHandler` | 30-day retention logging for diagnostics and auditability. |

### 2. Atlassian Jira Cloud Resources Synchronized
| Jira Resource | Details |
| :--- | :--- |
| **Automated Tickets / Incidents** | Created automatically for non-Jira alerts, or correlated to existing tickets triggered by Jira Automation. |
| **Diagnostic Progress Notes** | Step-by-step progress updates posted as standard comments (Kanban) or private Internal Notes (Jira Service Management). |
| **Root Cause Analysis (RCA)** | Success panel containing root cause summary, diagnostic evidence, affected resource ARNs, and recommended remediations. |
| **Labels & Workflow Transitions** | Attaches `aws-devops-agent`, `automated-investigation`, `rca-completed`, and `aws-<region>`, and transitions active work to `Investigating` / `Work in progress` / `In Progress`. |

---

## Minimum Requirements

### 1. AWS Account & Services
| Requirement | Minimum Specification | Details |
| :--- | :--- | :--- |
| **AWS Account** | Standard / Organizations Member | Access to the AWS Management Console and CloudShell. |
| **Target Region** | `us-east-1` (or supported region) | Region where your AWS DevOps Agent Space is active. |
| **AWS DevOps Agent** | Active Agent Space | Configured Agent Space (`aspc-xxxx`) in your target AWS account. |
| **DevOps Agent Built-In Webhook** | **Mandatory Prerequisite** | Created under **Agent Space > Capabilities > Webhooks** with **API Key** authentication. Both the **Webhook URL** and **API Key** are required during setup. |
| **IAM Permissions** | Administrator or Custom Policy | Permissions to provision:<br>- `cloudformation:*`<br>- `lambda:*`<br>- `dynamodb:*`<br>- `events:*`<br>- `secretsmanager:*`<br>- `iam:CreateRole`, `iam:PutRolePolicy`, `iam:PassRole` |
| **Shell Environment** | **AWS CloudShell** *(Recommended)* | Comes pre-configured with AWS CLI v2, `jq`, `zip`, Python 3, and authenticated session credentials. |

### 2. Atlassian Jira Cloud
| Requirement | Minimum Specification | Details |
| :--- | :--- | :--- |
| **Jira Space Template** | **Option 1: Jira Software (Kanban)**<br/>**Option 2: Jira Service Management (Incident response)** | Both templates are supported and selectable at deploy time (`--jira-space kanban` or `--jira-space jsm`). |
| **User Role** | Site Administrator, Project Admin, or Service Agent | Permission to create issues/incidents, add comments, update labels, transition statuses, and create Jira Automation rules. |
| **Authentication** | Atlassian API Token | Generated at [id.atlassian.com/manage-profile/security/api-tokens](https://id.atlassian.com/manage-profile/security/api-tokens). |
| **Target Space / Project** | **Kanban** (e.g. `KAN`, `ADK`) or **Incident response** (e.g. `INC`) | Kanban uses `Task`/`Bug`; JSM Incident response uses `[System] Incident` / `Incident` (auto-resolved during setup). |

### 3. Local Machine Tooling *(Only needed if NOT using AWS CloudShell)*
- **OS**: Linux, macOS, or Windows with WSL / Git Bash.
- **AWS CLI**: v2.15.0 or higher, authenticated via `aws configure` or AWS IAM Identity Center (SSO).
- **Utilities**: `bash` (4.x+), `curl`, `jq` (1.6+), `zip`, Python 3.10+.
- **Node.js & npm** *(Optional)*: Node.js 18+ and `aws-cdk` (only required for TypeScript CDK deployment).

---

## Step-by-Step Implementation Guide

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
   | **Jira Automation condition** | `Labels` contains `aws-devops-agent`, `incident`, or `alert` | `Work Type` equals `[System] Incident` or `Incident` *(no manual labels required)* |
   | **Deploy flag / env var** | `--jira-space kanban` (`JIRA_SPACE_TYPE=kanban`) | `--jira-space jsm` (`JIRA_SPACE_TYPE=jsm`) |

   - Create either a **Kanban** space or an **Incident response** space and note its uppercase **Project Key** (e.g. `KAN`, `ADK`, or `INC`).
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

---

### Step 2: Set Up AWS DevOps Agent Space & Built-In Webhook (Mandatory)

1. In the AWS Management Console, navigate to **AWS DevOps Agent** in your target region (e.g. `us-east-1`).
2. Open **Agent spaces** and click **Create agent space**:

   <p align="center">
     <img src="docs/images/create-agent-space.png" alt="Create Agent Space" width="700" />
   </p>

3. **Step 1 - Agent Space Properties**:
   - **Agent space name**: Enter a name (e.g., `jira-integration`).
   - **Description**: `AWS DevOps Agent to Atlassian Jira Cloud Integration`.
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
   - Keep **Content safety guardrail** enabled and **AWS owned key** (or select a Customer managed KMS key).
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
   You can copy the Space ID directly from the console breadcrumb (or enter the Space Name in the setup wizard):

   <p align="center">
     <img src="docs/images/aws-devops-agent-space-id.png" alt="AWS DevOps Agent Space ID Breadcrumb" width="650" />
   </p>

8. **Create the Built-In Webhook (Mandatory Prerequisite)**:
   Before running Step 3 in CloudShell, create the inbound webhook in your Agent Space:
   - Open your Agent Space (e.g. `jira-integration`) and click the **Capabilities** tab.
   - Scroll to **Webhooks** and click **Add webhook** (generic webhook).
   - Select **API Key** authentication (Bearer token).
   - Copy and store both the **Webhook URL** (e.g. `https://event-ai.us-east-1.api.aws/webhook/generic/<id>`) and the **API Key**. Both are required by the CloudShell wizard and by Jira Automation.

9. *(Optional)* Under **Capability Providers**, you can also enable the **Atlassian Remote MCP Server** (`https://mcp.atlassian.com/v2/mcp`) so the agent can read Jira comments and Confluence runbooks during investigations.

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
   - **AWS DevOps Agent Webhook URL & API Key (Required)**: Paste the Webhook URL and API Key copied in Step 2.8.
   - **Jira Space Template**:
     - Choose **`1`** for **Jira Software (Kanban)** *(defaults to `Task`/`Bug` and standard comments)*.
     - Choose **`2`** for **Jira Service Management (Incident response)** *(defaults to `[System] Incident` / `Incident` and private internal responder notes)*.
   - **Jira Base URL, Email, API Token, Project Key, Issue Type**: Validated via live pre-flight check (if a project key is not found, the wizard automatically lists all active project keys in your Jira site).

   <p align="center">
     <img src="docs/images/cloudshell-setup-1.png" alt="CloudShell Interactive Setup" width="700" />
   </p>

4. **Automated Live Verification**:
   Select Scenario 1 (real outbound investigation) or Scenario 2 (live Jira ticket + direct Bearer POST to your AWS DevOps Agent Webhook URL):

   <p align="center">
     <img src="docs/images/cloudshell-setup-2.png" alt="CloudShell Verification Success" width="700" />
   </p>

#### Option B: Headless Non-Interactive Mode (Zero Prompts)
```bash
export AWS_REGION="us-east-1"
export AGENT_SPACE_NAME="jira-integration"
export DEVOPS_AGENT_WEBHOOK_URL="https://event-ai.us-east-1.api.aws/webhook/generic/your-webhook-id"
export DEVOPS_AGENT_WEBHOOK_API_KEY="your_devops_agent_api_key"
export JIRA_SPACE_TYPE="jsm"               # "kanban" or "jsm"
export JIRA_URL="https://mycompany.atlassian.net"
export JIRA_EMAIL="admin@mycompany.com"
export JIRA_TOKEN="your_atlassian_api_token"
export JIRA_PROJECT="INC"                  # e.g. KAN/ADK for Kanban, INC for Incident response
export JIRA_ISSUE_TYPE="Incident"          # Task for Kanban, Incident/[System] Incident for JSM
export TEST_SCENARIO="1"

bash cloudshell-setup.sh --non-interactive
```

---

### Step 4: Configure Jira Automation (Direct to AWS DevOps Agent Webhook)

Configure Jira Automation so Jira sends matching incidents directly to your **AWS DevOps Agent Built-In Webhook** with Bearer API Key authentication and the exact Ops Agent incident JSON schema:

1. In Atlassian Jira Cloud, open your project (e.g. `ADK` or `INC`) and go to **Project settings > Automation** *(or **Settings > System > Global automation**)*, then click **Create rule**.
2. **Trigger**: Select **Work item created** *(or **Issue created**)*.
   - *(Optional)* You can also create a second rule with the **Issue commented** trigger checking if `{{comment.body}}` contains `/investigate` using the same **Send web request** action.
3. **Condition** *(choose based on your Jira Space Template)*:
   - **If using Jira Software (`Kanban`)**:
     - `Labels` **contains any of** `aws-devops-agent`, `incident`, `alert`.
   - **If using Jira Service Management (`Incident response`)**:
     - `Work Type` (or `Issue Type`) **equals** `[System] Incident` *(or `Incident`)*, with no manual labels required.
   - **Recommended loop guard (both templates)**:
     - Add a second condition: `Labels` **does not contain** `automated-investigation` (prevents tickets opened by AWS DevOps Agent from re-triggering the rule).
4. **Action**: Click **Add an action** > **Send web request**:
   - **Web request URL**: Paste your **AWS DevOps Agent Webhook URL** (e.g. `https://event-ai.us-east-1.api.aws/webhook/generic/<your-webhook-id>`).
   - **HTTP method**: `POST`
   - **Headers**: Click **Add header**:
     - Header name: `Authorization`
     - Header value: `Bearer <YOUR_DEVOPS_AGENT_API_KEY>` *(check **Hidden** to mask the key in logs)*.
   - **Web request body**: Select **Custom data** and paste the exact Ops Agent incident JSON schema:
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
   - *(Optional)* Check **Delay execution of subsequent rule actions until we've received a response for this web request** to inspect full HTTP responses in Jira Automation's Audit Log.
5. Name the rule (e.g. `Trigger AWS DevOps Agent Investigation`) and click **Turn on rule**.

> [!NOTE]
> **Why `incidentId` and `title` include `{{issue.key}}`**: When AWS DevOps Agent starts the investigation and emits `Investigation Created` and `Investigation Completed` to EventBridge, `EventHandler` Lambda detects `{{issue.key}}`, verifies the ticket exists in Jira, links `taskId <-> issue_key` in DynamoDB, and posts all updates and the final Root Cause Analysis directly onto that exact ticket without creating a duplicate.

---

### Step 5: Live Verification & Testing

#### Scenario 1: Outbound Flow (AWS DevOps Agent -> Jira)
Trigger a real investigation from CloudShell:
```bash
bash scripts/create-real-investigation.sh \
  "Investigate High Latency Anomaly on Checkout API" \
  "CloudWatch metrics indicate elevated p99 latency exceeding 4500ms on ALB target group."
```

View the active investigation in your **AWS DevOps Agent Incident Response Dashboard**:

<p align="center">
  <img src="docs/images/investigation-devops-agent-1.png" alt="AWS DevOps Agent Incident Response Dashboard" width="700" />
</p>

* **Observed in Jira**:
  1. A new ticket/incident is automatically created in your project.
  2. Diagnostic progress notes stream into ticket comments.
  3. When complete, the full **Root Cause Analysis (RCA)**, affected resources, and remediation action items are posted directly into the ticket comments, and the `rca-completed` label is added.

#### Scenario 2: Inbound Flow (Jira -> AWS DevOps Agent)
1. Create a new ticket in Jira (with label `aws-devops-agent` on Kanban, or as an `Incident` on Jira Service Management).
2. Open **Project settings > Automation > Audit log** in Jira and confirm the **Send web request** step returned `HTTP 200 OK`.
3. Watch the Jira ticket: `EventHandler` links the AWS DevOps Agent task back to that exact ticket, posts the **Task ID** and AWS Console link, and publishes the final **Root Cause Analysis (RCA)** when finished.

---

## Teardown & Cleanup Options

Remove all provisioned AWS resources (`devops-agent-jira-integration` CloudFormation stack, Secrets Manager secret, and DynamoDB table):

```bash
# Interactive cleanup (prompts for confirmation)
bash cloudshell-setup.sh --cleanup

# Automated non-interactive cleanup (skips confirmation prompt)
bash cloudshell-setup.sh --cleanup --force

# Or using the standalone cleanup script
bash scripts/cleanup.sh
```

---

## Alternative Deployment Methods (CloudFormation Direct & AWS CDK)

### Method B: AWS CloudFormation Direct Deployment
1. Store your credentials in AWS Secrets Manager:
   ```bash
   aws secretsmanager create-secret \
     --name "devops-agent/jira-credentials" \
     --description "Jira Cloud and AWS DevOps Agent credentials" \
     --secret-string '{"jira_base_url":"https://mycompany.atlassian.net","jira_user_email":"admin@mycompany.com","jira_api_token":"YOUR_TOKEN","jira_project_key":"INC","jira_issue_type":"Incident","jira_space_type":"jsm","devops_agent_webhook_url":"https://event-ai.us-east-1.api.aws/webhook/generic/YOUR_ID","devops_agent_webhook_auth_type":"api_key","devops_agent_webhook_api_key":"YOUR_API_KEY"}'
   ```
2. Package and deploy `template.yaml`:
   ```bash
   cd src/lambda && zip -r /tmp/lambda.zip ./*.py && cd ../..

   aws cloudformation deploy \
     --template-file template.yaml \
     --stack-name devops-agent-jira-integration \
     --parameter-overrides \
       SecretName="devops-agent/jira-credentials" \
       DynamoDBTableName="devops-agent-jira-mappings" \
       AgentSpaceId="your-agent-space-id" \
     --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM

   aws lambda update-function-code \
     --function-name devops-agent-jira-integration-EventHandler \
     --zip-file fileb:///tmp/lambda.zip
   ```

### Method C: AWS CDK (TypeScript) Deployment
```bash
cd cdk
npm install
npx cdk bootstrap
npx cdk deploy --context secretName="devops-agent/jira-credentials"
```

---

## Useful Jira Filters, Queues & Dashboards (JQL)

* **For Jira Software (Kanban, e.g. project `ADK` or `KAN`)**:
  ```jql
  project = "ADK" AND labels = "aws-devops-agent" AND statusCategory != Done ORDER BY created DESC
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

In addition to live AWS investigations (Step 5), the repository includes simulation scripts for testing EventBridge ingestion:

```bash
bash scripts/test-integration.sh
bash scripts/test-integration.sh --direct
python3 scripts/simulate-investigation.py --region us-east-1 --space-id YOUR_SPACE_ID
```

---

## Repository Structure

```text
devops-agent-jira/
|-- README.md                      # Complete overview and quickstart guide
|-- cloudshell-setup.sh            # 1-line CloudShell entrypoint script
|-- setup-jira-integration.sh      # Interactive, validated bash setup wizard
|-- template.yaml                  # AWS CloudFormation deployment template (no public URLs)
|-- .env.example                   # Environment configuration template
|-- .gitignore                     # Standard Git ignore rules
|-- LICENSE                        # MIT License
|
|-- docs/                          # Detailed operational documentation
|   |-- ARCHITECTURE.md            # Technical architecture, schemas & data models
|   |-- INSTALL.md                 # Detailed step-by-step setup guide
|   `-- JIRA_CONFIGURATION.md      # Jira space setup, Automation rule & JQL guides
|
|-- src/
|   `-- lambda/                    # Production serverless source code (Python 3.12)
|       |-- event_handler.py       # EventBridge consumer, correlation & RCA publisher
|       |-- jira_client.py         # Zero-dependency Jira Cloud REST API v3 client (ADF)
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
    |-- create-real-investigation.sh
    |-- create-jira-ticket.sh
    |-- create_jira_ticket.py
    |-- post-rca-to-jira.py
    |-- test-integration.sh
    |-- simulate-investigation.py
    `-- cleanup.sh
```

---

## Security & Compliance

- **Zero Public AWS Inbound Endpoints**: No public Lambda Function URL or API Gateway is exposed. Jira calls AWS DevOps Agent's managed Built-In Webhook directly using Bearer API Key authentication.
- **No Hardcoded Credentials**: API tokens, Jira URLs, emails, and DevOps Agent Webhook keys are stored encrypted in AWS Secrets Manager and retrieved dynamically at runtime.
- **Least Privilege IAM**: The `EventHandler` Lambda execution role is scoped strictly to the designated Secrets Manager secret ARN, DynamoDB table ARN, and DevOps Agent read APIs.
- **Private Responder Notes (JSM)**: On Jira Service Management spaces, all AWS account IDs, ARNs, and RCA details are posted as private Internal Notes (`sd.public.comment = internal`), hidden from external customers.
- **Data Protection**: DynamoDB uses Point-In-Time Recovery (PITR) and AES-256 AWS-managed encryption at rest. All traffic uses HTTPS (TLS 1.3).

---

## Contributing

Contributions, feature requests, and issue reports are welcome! Please open an issue or pull request at [https://github.com/ksravikumar2005/devops-agent-jira](https://github.com/ksravikumar2005/devops-agent-jira).

---

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
