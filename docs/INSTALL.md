# Step-by-Step Installation & Deployment Guide

This guide details the complete walkthrough for installing, configuring, and verifying the **AWS DevOps Agent to Jira Cloud Integration**.

---

## Prerequisites Checklist

Before beginning deployment, ensure you have the following:

- [ ] **AWS CloudShell Access**: Login to your AWS Management Console and launch CloudShell in your target region (e.g. `us-east-1`).
- [ ] **IAM Permissions**: Permission to create and manage:
  - AWS CloudFormation Stacks (`cloudformation:*`)
  - AWS Lambda Functions & Function URLs (`lambda:*`)
  - Amazon DynamoDB Tables (`dynamodb:*`)
  - AWS Secrets Manager Secrets (`secretsmanager:*`)
  - Amazon EventBridge Rules (`events:*`)
  - AWS IAM Roles & Policies (`iam:*`)
- [ ] **AWS DevOps Agent Space**: An active DevOps Agent Space in your region.
- [ ] **AWS DevOps Agent Built-In Webhook (Mandatory)**: Created under **Agent Space > Capabilities > Webhooks** with both the **Webhook URL** and your **HMAC Secret** (for Option 2) or **API Key** (for Option 1 or Option 2) ready to enter during setup.
- [ ] **Atlassian Jira Cloud Space**:
  - Admin or Agent access to Atlassian Jira Cloud.
  - Either a **Jira Software (Kanban)** space (e.g. `KAN`) **OR** a **Jira Service Management (Incident response)** space (e.g. `INC`, `OPS`, or `ITSM`), selectable during deploy time.
  - An Atlassian Cloud API Token for authentication.

---

## Step 1: Set Up Atlassian Jira Space & API Credentials

1. **Access Jira Cloud**: Sign in to your Atlassian site (e.g., `https://aws-devops-agent.atlassian.net`).
   > [!TIP]
   > You can copy your Jira Base URL directly from your browser's address bar:
   >
   > <p align="center">
   >   <img src="images/jira-base-url-address-bar.png" alt="Copy Jira Base URL from Address Bar" width="650" />
   > </p>

2. **Choose Your Jira Space Template** *(you will select this during Step 3 deployment)*:
   - **Option A: Jira Software (`Kanban`)**: Fastest setup on standard Jira. Uses `Task`/`Bug`, standard comments, and triggers via the `aws-devops-agent` label or `/investigate` comment.
   - **Option B: Jira Service Management (`Incident response`)**: Dedicated SRE/ITSM workflow. Uses `[System] Incident` / `Incident` (auto-resolved), posts AI updates and RCA as **Internal notes** (`sd.public.comment = internal`, hidden from external customers), transitions to `Investigating` / `Work in progress`, and auto-triggers on any new Incident without requiring manual labels.
   - Verify under **Project settings > Fields / Request types** that optional custom fields (*Affected services*, *Approvers*, *Component*, etc.) are **not** marked as strictly Required on the create screen.

3. **Generate an Atlassian API Token**:
   - Log in to **[Atlassian Security > API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens)**.
   - Click **Create API token** *(choose the standard option, not "with scopes", so it inherits basic auth permissions)*.
   - **Name**: Enter `aws_devops_agent`.
   - **Expires on**: Select your preferred expiration date (up to 1 year).

   <p align="center">
     <img src="images/create-jira-api-token.png" alt="Create Atlassian API Token" width="550" />
   </p>

   - Click **Create**.
   - Copy and store the generated token immediately.

4. **Verify Connectivity (Pre-Flight Check)**:
   Run these curl checks from CloudShell or your terminal to verify API authentication and project permissions:
   ```bash
   # Verify authentication
   curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" \
     -H "Accept: application/json" \
     "https://mycompany.atlassian.net/rest/api/3/myself"

   # Verify project access (replace YOUR_PROJECT_KEY with KAN or INC)
   curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" \
     -H "Accept: application/json" \
     "https://mycompany.atlassian.net/rest/api/3/project/YOUR_PROJECT_KEY"
   ```

---

## Step 2: Set Up AWS DevOps Agent Space

1. In the AWS Management Console, navigate to **AWS DevOps Agent** in your target region (e.g. `us-east-1`).
2. Open **Agent spaces** and click the **Create agent space** button:

   <p align="center">
     <img src="images/create-agent-space.png" alt="Create Agent Space" width="700" />
   </p>

3. **Step 1 - Agent Space Properties**:
   - **Agent space name**: Enter a name (e.g., `jira-integration` or `DevOpsSpace-Prod`).
   - **Description**: Enter a description (e.g., `AWS DevOps Agent to Atlassian Jira Cloud Integration`).
   - **Enable web app**: Select *Auto-create a new DevOps Agent role*.
   - Click **Next**.

   <p align="center">
     <img src="images/create-agent-space-1.png" alt="Agent Space Properties" width="700" />
   </p>

4. **Step 2 - Agent Scope**:
   - **Account scope**: Select *Individual accounts* (or Organization scope if managing across AWS Organizations).
   - **Primary account role**: Select *Auto-create a new DevOps Agent role*.
   - Click **Next**.

   <p align="center">
     <img src="images/create-agent-space-2.png" alt="Agent Scope" width="700" />
   </p>

5. **Step 3 - Additional Configuration (Optional)**:
   - **Content safety guardrail**: Enabled by default to screen prompts and violations.
   - **Encryption**: Keep *AWS owned key* (or select Customer managed KMS key).
   - Click **Next**.

   <p align="center">
     <img src="images/create-agent-space-3.png" alt="Additional Configuration" width="700" />
   </p>

6. **Step 4 - Review and Create**:
   - Review your settings and click **Create agent space**.

   <p align="center">
     <img src="images/create-agent-space-4.png" alt="Review and Create Agent Space" width="700" />
   </p>

7. **Locate your Agent Space Name or Space ID**:
   Once created, you can use either your **Agent Space Name** (e.g., `jira-integration`) or your **Space ID UUID**:
   > [!TIP]
   > You can copy the Space ID (UUID format, e.g. `072535e6-319a-4b35-a9c4-57607fca96ee`) directly from the console's top breadcrumb navigation:
   >
   > <p align="center">
   >   <img src="images/aws-devops-agent-space-id.png" alt="AWS DevOps Agent Space ID Breadcrumb" width="650" />
   > </p>
   > *(The setup script supports entering either the Space Name or the Space ID and automatically resolves names to the underlying ID).*

8. **Create the Built-In Webhook in AWS DevOps Agent (Mandatory Prerequisite)**:
   Before running Step 3 in CloudShell, create the inbound webhook in your Agent Space:
   - Open your Agent Space and click the **Capabilities** tab.
   - Scroll to **Webhooks** and click **Add webhook** (generic webhook).
   - Select **HMAC** (requires Option 2 Lambda Bridge to sign requests) or **API Key** (works with Option 1 Jira Automation or Option 2 Lambda Bridge).
   - Copy and save both the **Webhook URL** and the **HMAC Secret / API Key**. The CloudShell wizard requires both values.

---

## Step 3: Deploy via AWS CloudShell

### 3.1: Launch CloudShell & Run Setup
1. Open the [AWS Management Console](https://console.aws.amazon.com/) in your target region (`us-east-1`).
2. Click the **CloudShell icon** (`>_`) in the top navigation bar.
3. Clone the repository and execute the setup wizard:
   ```bash
   git clone https://github.com/ksravikumar2005/devops-agent-jira.git
   cd devops-agent-jira
   bash cloudshell-setup.sh
   ```

   <p align="center">
     <img src="images/cloudshell-setup.png" alt="CloudShell Setup Wizard Launch" width="700" />
   </p>

### 3.2: Follow the Interactive Prompts
1. **Target Region**: Confirm your AWS region (`us-east-1`).
2. **Agent Space**: Enter your Space Name (`jira-integration`) or Space ID.
3. **Inbound Trigger Option & DevOps Agent Webhook**:
   - Choose **`1`** for **Option 1: Direct Jira Automation -> AWS DevOps Agent Built-In Webhook (API Key / Bearer)** *(no public Lambda URL created)*.
   - Choose **`2`** for **Option 2: Lambda Webhook Bridge -> AWS DevOps Agent Webhook (HMAC-SHA256 or API Key)** *(required for HMAC-SHA256 signing and Jira System Webhooks)*.
   - Enter your **AWS DevOps Agent Webhook URL** (from **Agent Space > Capabilities > Webhooks**), select **HMAC-SHA256** or **API Key** authentication, and paste your secret/key (stored encrypted in AWS Secrets Manager). If you select HMAC-SHA256 while in Option 1, the wizard automatically switches to Option 2 so Lambda signs Jira payloads on Jira's behalf.
4. **Jira Space Template**:
   - Choose **`1`** for **Jira Software (Kanban)** *(defaults to `Task`/`Bug` and standard comments)*.
   - Choose **`2`** for **Jira Service Management (Incident response)** *(defaults to `[System] Incident`/`Incident` and private internal responder notes)*.
5. **Jira Base URL**: Enter your Atlassian Cloud domain (e.g., `https://aws-devops-agent.atlassian.net`).
6. **Jira User Email**: Enter your Atlassian login email (`admin@mycompany.com`).
7. **Jira API Token**: Paste your generated Atlassian API token.
8. **Jira Project Key**: Enter your target project key (e.g., `KAN` for Kanban or `INC` for Incident response).
9. **Jira Issue Type**: The script detects available types and automatically resolves `Task`/`Bug` (Kanban) or `[System] Incident`/`Incident` (JSM Incident response).

   <p align="center">
     <img src="images/cloudshell-setup-1.png" alt="CloudShell Interactive Setup & Verification" width="700" />
   </p>

### 3.3: Automated Live Verification
At the end of deployment, the wizard presents verification options:
- Select **1** to run **Outbound Flow**: Triggers a real investigation in AWS DevOps Agent, routes it to EventBridge, creates a live ticket in Jira (`KAN-5`), and outputs your secured Webhook URL!

   <p align="center">
     <img src="images/cloudshell-setup-2.png" alt="CloudShell Verification Success" width="700" />
   </p>

---

## Step 4: Connect Jira to Trigger AWS DevOps Agent

Follow the instructions below for the inbound option you selected in Step 3.

---

### Option 1: AWS DevOps Agent Built-In Webhook + Jira Automation *(Recommended)*

1. **Create the Webhook in AWS DevOps Agent**:
   - In the AWS Management Console, open **AWS DevOps Agent** > **Agent spaces** > your Agent Space.
   - Click the **Capabilities** tab, scroll to **Webhooks**, and click **Add webhook**.
   - Select **API Key (Bearer Token)** authentication and copy the **Webhook URL** and **API Key**.

2. **Create a Jira Automation Rule**:
   - In Jira, open your project (`KAN` or `INC`) > **Project settings > Automation** *(or **Settings > System > Global automation**)* and click **Create rule**.
   - **Trigger**: Select **Work item created** *(or **Issue created**)*.
   - **Condition** *(choose based on your Jira Space Template)*:
     - **Kanban**: `Labels` **contains any of** `aws-devops-agent`, `incident`, `alert`.
     - **Jira Service Management (`Incident response`)**: `Work Type` (or `Issue Type`) **equals** `[System] Incident` *(or `Incident`)*, with no manual label needed.
     - *(Optional for both)* `Labels` **does not contain** `automated-investigation` so AWS-created tickets do not re-trigger the rule.
   - **Action**: Select **Send web request**:
     - **Web request URL**: Your AWS DevOps Agent Space Webhook URL.
     - **HTTP method**: `POST`
     - **Header**: `Authorization` = `Bearer <YOUR_DEVOPS_AGENT_API_KEY>` *(check **Hidden**)*.
     - **Web request body**: `Custom data`:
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
   - Click **Turn on rule** and check the **Audit log** tab inside Jira Automation to inspect deliveries!

---

### Option 2: Lambda Webhook Bridge -> AWS DevOps Agent Webhook (HMAC-SHA256 or API Key)

Use this option when your AWS DevOps Agent Webhook uses **HMAC-SHA256** (`x-amzn-event-timestamp` + `x-amzn-event-signature`) or when using Jira System Webhooks. The Lambda receiver validates Jira's shared secret token, transforms the Jira payload into the exact AWS DevOps Agent incident schema (`eventType`, `incidentId`, `action`, `priority`, `title`, `description`, `timestamp`, `service`, `data`), signs it with HMAC-SHA256 or Bearer API Key, and forwards it to your DevOps Agent Webhook URL.

#### 4.1: Retrieve the Secured Webhook URL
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

*(You can also verify the raw `JiraWebhookUrl` output directly in the AWS CloudFormation Console)*:

<p align="center">
  <img src="images/cloudformation-jira-webhook-1.png" alt="CloudFormation Outputs Tab JiraWebhookUrl" width="700" />
</p>

#### 4.2: Register the Webhook in Jira
1. In Jira, click the **Settings icon** (gear icon in the top right header).
2. Click **System**.
3. In the left sidebar, scroll down to **Advanced** and click **Webhooks**.
4. Click **+ Create a Webhook** (top right).
5. Configure the webhook settings:
   - **Name**: `AWS DevOps Agent Integration`
   - **Status**: `Enabled`
   - **URL**: Paste your **Secured Webhook URL** (including the `?token=...` parameter).
   - **Secret**: Leave blank (*"Leave blank for no secret"*, as the cryptographic token in the URL authenticates the payload).

   <p align="center">
     <img src="images/jira-webhook-2.png" alt="Jira Webhook Configuration" width="700" />
   </p>

   - **Issue related events**:
     - Check **Issue**: `created`, `updated`
     - Check **Comment**: `created` (and `updated`)

   <p align="center">
     <img src="images/jira-webhook-3.png" alt="Jira Webhook Events Checklist" width="700" />
   </p>

   - *(Optional JQL Filter)*: Restrict events to your project (or leave blank to send all projects):
     ```jql
     project = "KAN"
     ```
6. Scroll to the bottom of the page and click **Create**. Any incoming requests without this secret token are immediately blocked with **HTTP 403 Forbidden**.

---

## Step 5: Live Verification & Testing

Verify both directions of the incident management lifecycle:

### Scenario 1: Outbound Flow (AWS DevOps Agent -> Jira)
Trigger a real autonomous investigation from CloudShell using the official AWS CLI:
```bash
bash scripts/create-real-investigation.sh \
  "Investigate High Latency Anomaly on Checkout API" \
  "CloudWatch metrics indicate elevated p99 latency exceeding 4500ms on ALB target group."
```

You can view the active investigation directly inside your **AWS DevOps Agent Incident Response Dashboard**:

<p align="center">
  <img src="images/investigation-devops-agent-1.png" alt="AWS DevOps Agent Incident Response Dashboard" width="700" />
</p>

* **Observed in Jira**:
  1. A new incident ticket is automatically created in project `KAN`.
  2. Diagnostic journal updates stream into ticket comments.
  3. When complete, the full **Root Cause Analysis (RCA)**, affected resources, and remediation action items are posted directly into the Jira ticket comments, and the label `rca-completed` is applied!

### Scenario 2: Inbound Flow (Jira -> AWS DevOps Agent)
Test triggering DevOps Agent from Jira:
* **Option 1 (DevOps Agent Built-In Webhook + Jira Automation)**:
  1. Create a new ticket in project `KAN` with label `aws-devops-agent` (or issue type `Incident`).
  2. Open **Project settings > Automation > Audit log** in Jira to confirm the `200 OK` delivery to AWS DevOps Agent.
  3. Watch the Jira ticket: `EventHandler` links the task back to that exact ticket, posts the **Task ID** and AWS Console link, and appends the final Root Cause Analysis (RCA) when finished.
* **Option 2 (Lambda Webhook Receiver + Jira System Webhook)**:
  1. Open any existing ticket (e.g. `KAN-4`) or create a new ticket in project `KAN`.
  2. Post a comment `/investigate` *(or attach the label `aws-devops-agent` to the ticket)*.
  3. The webhook receiver authenticates the shared secret token, starts an investigation in AWS, replies immediately with the **Task ID** and AWS Console link, and `EventHandler` posts the final Root Cause Analysis (RCA) back to that same Jira ticket.

---

## CloudWatch Logs Inspection

To observe live Lambda processing and API payloads in real time:

```bash
aws logs tail "/aws/lambda/devops-agent-jira-integration-EventHandler" --follow
aws logs tail "/aws/lambda/devops-agent-jira-integration-WebhookReceiver" --follow
```

---

## Teardown & Clean Up

To delete all created resources (CloudFormation stack, Secrets Manager secret, DynamoDB table):

### Via Setup Script:
```bash
# Interactive confirmation
bash cloudshell-setup.sh --cleanup

# Automated (skip confirmation prompt)
bash cloudshell-setup.sh --cleanup --force
```

### Via Cleanup Script:
```bash
bash scripts/cleanup.sh
```
