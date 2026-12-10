# Step-by-Step Installation & Deployment Guide

This guide details the complete walkthrough for installing, configuring, and verifying the **AWS DevOps Agent to Jira Cloud Integration** using direct **Jira Automation -> AWS DevOps Agent Built-In Webhook** triggers (zero public AWS Lambda URLs).

---

## Prerequisites Checklist

Before beginning deployment, ensure you have the following:

- [ ] **AWS CloudShell Access**: Sign in to your AWS Management Console and launch CloudShell in your target region (e.g. `us-east-1`).
- [ ] **IAM Permissions**: Permission to create and manage:
  - AWS CloudFormation Stacks (`cloudformation:*`)
  - AWS Lambda Functions (`lambda:*`)
  - Amazon DynamoDB Tables (`dynamodb:*`)
  - AWS Secrets Manager Secrets (`secretsmanager:*`)
  - Amazon EventBridge Rules (`events:*`)
  - AWS IAM Roles & Policies (`iam:*`)
- [ ] **AWS DevOps Agent Space**: An active DevOps Agent Space in your region.
- [ ] **AWS DevOps Agent Built-In Webhook (Mandatory)**: Created under **Agent Space > Capabilities > Webhooks** using **API Key** authentication, with both the **Webhook URL** and **API Key** ready to enter during setup.
- [ ] **Atlassian Jira Cloud Space**:
  - Admin or Agent access to Atlassian Jira Cloud.
  - Either a **Jira Software (Kanban)** space (e.g. `KAN`, `ADK`) **OR** a **Jira Service Management (Incident response)** space (e.g. `INC`, `OPS`, or `ITSM`), selectable during deploy time.
  - A standard Atlassian Cloud API Token for authentication.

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
   - **Option B: Jira Service Management (`Incident response`)**: Dedicated SRE/ITSM workflow. Uses `[System] Incident` / `Incident` (auto-resolved), posts AI updates and RCA as **Internal notes** (`sd.public.comment = internal`, hidden from external customers), transitions to `Investigating` / `Work in progress`, and triggers on any new Incident without requiring manual labels.
   - Verify under **Project settings > Fields / Request types** that optional custom fields (*Affected services*, *Approvers*, *Component*, etc.) are **not** marked as strictly Required on the create screen.

3. **Generate an Atlassian API Token**:
   - Log in to **[Atlassian Security > API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens)**.
   - Click **Create API token** *(choose the standard option, not "with scopes", so it inherits basic auth permissions)*.
   - **Name**: Enter `aws_devops_agent`.
   - **Expires on**: Select your preferred expiration date (up to 1 year).

   <p align="center">
     <img src="images/create-jira-api-token.png" alt="Create Atlassian API Token" width="550" />
   </p>

   - Click **Create** and copy the generated token immediately.

4. **Verify Connectivity (Pre-Flight Check)**:
   ```bash
   # Verify authentication
   curl -s -i -u "YOUR_EMAIL:YOUR_API_TOKEN" \
     -H "Accept: application/json" \
     "https://mycompany.atlassian.net/rest/api/3/myself"

   # List available project keys
   curl -s -u "YOUR_EMAIL:YOUR_API_TOKEN" \
     -H "Accept: application/json" \
     "https://mycompany.atlassian.net/rest/api/3/project" \
     | jq -r '.[] | "\(.key) (\(.name) - \(.projectTypeKey))"'
   ```

---

## Step 2: Set Up AWS DevOps Agent Space & Built-In Webhook (Mandatory)

1. In the AWS Management Console, navigate to **AWS DevOps Agent** in your target region (e.g. `us-east-1`).
2. Open **Agent spaces** and click **Create agent space**:

   <p align="center">
     <img src="images/create-agent-space.png" alt="Create Agent Space" width="700" />
   </p>

3. **Step 1 - Agent Space Properties**:
   - **Agent space name**: Enter a name (e.g., `jira-integration`).
   - **Description**: `AWS DevOps Agent to Atlassian Jira Cloud Integration`.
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
   - Keep **Content safety guardrail** enabled and **AWS owned key** (or select a Customer managed KMS key).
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
   You can copy the Space ID directly from the console breadcrumb:

   <p align="center">
     <img src="images/aws-devops-agent-space-id.png" alt="AWS DevOps Agent Space ID Breadcrumb" width="650" />
   </p>

8. **Create the Built-In Webhook (Mandatory Prerequisite)**:
   Before running Step 3 in CloudShell, create the inbound webhook in your Agent Space:
   - Open your Agent Space and click the **Capabilities** tab.
   - Scroll to **Webhooks** and click **Add webhook** (generic webhook).
   - Select **API Key** authentication (Bearer token).
   - Copy and save both the **Webhook URL** (e.g. `https://event-ai.us-east-1.api.aws/webhook/generic/<id>`) and the **API Key**. The CloudShell wizard requires both values.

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
3. **AWS DevOps Agent Built-In Webhook (Required)**: Paste your **Webhook URL** (`https://...`) and **API Key** from Step 2.8.
4. **Jira Space Template**:
   - Choose **`1`** for **Jira Software (Kanban)** *(defaults to `Task`/`Bug` and standard comments)*.
   - Choose **`2`** for **Jira Service Management (Incident response)** *(defaults to `[System] Incident`/`Incident` and private internal responder notes)*.
5. **Jira Base URL, User Email, API Token, Project Key, Issue Type**: Validated via live pre-flight checks.

   <p align="center">
     <img src="images/cloudshell-setup-1.png" alt="CloudShell Interactive Setup" width="700" />
   </p>

### 3.3: Automated Live Verification
At the end of deployment, select:
- **1** to run **Outbound Flow** (real AWS DevOps Agent investigation -> EventBridge -> live Jira ticket).
- **2** to run **Inbound Flow** (creates a live Jira ticket and sends the Ops Agent JSON directly to your AWS DevOps Agent Webhook URL with Bearer API Key auth).

   <p align="center">
     <img src="images/cloudshell-setup-2.png" alt="CloudShell Verification Success" width="700" />
   </p>

---

## Step 4: Configure Jira Automation (Direct to AWS DevOps Agent Webhook)

1. In Jira, open your project (`ADK`, `KAN`, or `INC`) > **Project settings > Automation** *(or **Settings > System > Global automation**)* and click **Create rule**.
2. **Trigger**: Select **Work item created** *(or **Issue created**)*.
3. **Condition** *(choose based on your Jira Space Template)*:
   - **Kanban**: `Labels` **contains any of** `aws-devops-agent`, `incident`, `alert`.
   - **Jira Service Management (`Incident response`)**: `Work Type` (or `Issue Type`) **equals** `[System] Incident` *(or `Incident`)*, with no manual label needed.
   - **Loop guard (recommended for both)**: `Labels` **does not contain** `automated-investigation`.
4. **Action**: Select **Send web request**:
   - **Web request URL**: Your AWS DevOps Agent Webhook URL (`https://event-ai.<region>.api.aws/webhook/generic/<id>`).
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
5. Click **Turn on rule** and check the **Audit log** tab inside Jira Automation to inspect HTTP `200 OK` deliveries.

---

## Step 5: Live Verification & Testing

### Scenario 1: Outbound Flow (AWS DevOps Agent -> Jira)
```bash
bash scripts/create-real-investigation.sh \
  "Investigate High Latency Anomaly on Checkout API" \
  "CloudWatch metrics indicate elevated p99 latency exceeding 4500ms on ALB target group."
```

View the active investigation inside your **AWS DevOps Agent Incident Response Dashboard**:

<p align="center">
  <img src="images/investigation-devops-agent-1.png" alt="AWS DevOps Agent Incident Response Dashboard" width="700" />
</p>

### Scenario 2: Inbound Flow (Jira -> AWS DevOps Agent)
1. Create a new ticket in Jira (with label `aws-devops-agent` on Kanban, or as an `Incident` on JSM Incident response).
2. Open **Project settings > Automation > Audit log** in Jira to confirm the `200 OK` delivery to AWS DevOps Agent.
3. Watch the Jira ticket: `EventHandler` links the task back to that exact ticket, posts the **Task ID** and AWS Console link, and appends the final Root Cause Analysis (RCA) when finished.

---

## CloudWatch Logs Inspection

To observe live `EventHandler` Lambda processing and API payloads:

```bash
aws logs tail "/aws/lambda/devops-agent-jira-integration-EventHandler" --region us-east-1 --follow
```

---

## Teardown & Clean Up

To delete all created AWS resources (CloudFormation stack, Secrets Manager secret, DynamoDB table):

```bash
# Interactive confirmation
bash cloudshell-setup.sh --cleanup

# Automated (skip confirmation prompt)
bash cloudshell-setup.sh --cleanup --force

# Or via standalone script
bash scripts/cleanup.sh
```
