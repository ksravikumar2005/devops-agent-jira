# Jira Cloud Configuration & Incident Management Guide

This guide details all configuration steps required inside **Atlassian Jira Cloud** to enable seamless, bi-directional incident management with **AWS DevOps Agent**.

---

## 1. Atlassian API Token Creation

The integration authenticates using HTTP Basic Authentication with your Atlassian account email and an API token.

1. Navigate to: **[Atlassian Security > API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens)**.
2. Click **Create API token** *(choose the standard option, not "with scopes")*.
3. In the modal:
   - **Name**: `aws_devops_agent`
   - **Expires on**: Select your preferred expiration date (up to 1 year).
4. Click **Create** and copy the token immediately.

<p align="center">
  <img src="images/create-jira-api-token.png" alt="Create Jira API Token" width="550" />
</p>

---

## 2. Jira Project Permissions

Ensure the Atlassian user account associated with the API token has sufficient permissions in your target project (e.g. `KAN`, `OPS`, or `INC`):

1. In Jira, navigate to your project.
2. Click **Project settings** (in the left navigation sidebar).
3. Select **Access** (in Team-managed projects) or **Permissions** (in Company-managed projects).
4. Verify your user has at least **Member** or **Administrator** role with the following permissions:
   - ✅ **Browse Projects**: View the project and verify existence.
   - ✅ **Create Issues**: Open automated incident and investigation tickets.
   - ✅ **Add Comments**: Post step-by-step telemetry updates and Root Cause Analysis (RCA) findings.
   - ✅ **Edit Issues**: Update issue labels (e.g. `rca-completed`, `aws-us-east-1`).
   - ✅ **Transition Issues**: Move tickets from *To Do* to *In Progress* / *Done*.

---

## 3. Recommended Space Template: Jira Service Management (`Incident response`)

This integration is tailored for the **Jira Service Management — Incident response** space template:

### A. Jira Service Management (`Incident response`) — *Recommended*
1. In Jira, click **Create space** (or **Projects > Create project**) and select **Incident response** (*Jira Service Management*).
2. Built-in ITSM work types include **`[System] Incident`** (or **`Incident`**) and **`[System] Problem`**.
3. When running the setup script, press Enter for **`Incident`** — the setup script and Lambda functions automatically resolve it to **`[System] Incident`** if your JSM space uses the `[System]` prefix.
4. **Zero Manual Labels Needed**: Creating any `[System] Incident` or `Incident` automatically qualifies to trigger an AWS DevOps Agent investigation.
5. **Internal Responder Notes**: All AWS DevOps Agent progress updates and Root Cause Analysis (RCA) panels are posted with `sd.public.comment` (`internal: true`), so AWS account IDs, ARNs, and logs remain strictly **Internal Notes** visible only to your SRE/on-call team — never emailed to external portal customers.
6. **Automatic ITSM Transitions**: Incidents automatically transition to **`Investigating`** or **`Work in progress`** when analysis begins, while leaving final **`Resolved`** / **`Closed`** approval to your human responders.

### B. Standard Jira Software Projects (Kanban / Scrum) — *Also Supported*
If you use a Team-managed Kanban project instead of Jira Service Management, the setup script automatically falls back to **`Task`** or **`Bug`**, and you can trigger investigations using the `aws-devops-agent` label or `/investigate` comment.

---

## 4. Issue Creation Screen Fields (Avoid Blocking Required Fields)

When the AWS Lambda function creates an incident via REST API v3, it sends:
- **Project**: Target Project Key (e.g. `INC`, `OPS`, or `ITSM`)
- **Summary**: Investigation title with symptom
- **Description**: Rich Atlassian Document Format (ADF) context block
- **Issue Type**: `[System] Incident` (or `Incident`, auto-resolved)
- **Priority**: `Highest` (Critical/Sev-1/Outage), `High` (5xx/Latency/Alarm), or `Medium`
- **Labels**: `aws-devops-agent`, `incident-management`, `automated-investigation`

> [!IMPORTANT]
> **Check Required JSM Fields**:  
> In **Project settings > Request types / Fields**, verify that optional ITSM custom fields (such as *Affected services*, *Approvers*, *Impact*, or *Urgency*) are **NOT** marked as strictly **Required** on the create screen. If a custom field is strictly required, Jira will reject automated API creation unless that field is populated.

---

## 5. Inbound Trigger Setup (Choose Option 1 or Option 2)

To let engineers trigger AWS DevOps Agent investigations directly from Jira, configure **either** of the two supported inbound options:

---

### Option 1: AWS DevOps Agent Built-In Webhook + Jira Automation *(Recommended)*

This option requires **no public AWS Lambda URL**, uses native AWS DevOps Agent **Bearer API Key** authentication, and provides a built-in **Audit Log** inside Jira so you can inspect every delivery.

#### Step 5.1A: Create the Built-In Webhook in AWS DevOps Agent
1. In the AWS Management Console, open **AWS DevOps Agent** > **Agent spaces** > your Agent Space.
2. Open the **Capabilities** tab and scroll to **Webhooks**.
3. Click **Add webhook** (generic webhook).
4. Select **API Key (Bearer Token)** authentication and copy both the **Webhook URL** and **API Key**.

#### Step 5.2A: Create a Jira Automation Rule ("Send web request")
1. In Jira Service Management, open your **Incident response** project (e.g. `INC`) and go to **Project settings > Automation** *(or **Settings ⚙️ > System > Global automation**)*.
2. Click **Create rule**.
3. **Trigger**: Choose **Work item created** *(or **Issue created**)*.
4. **Condition (Tailored for JSM Incident Response)**: Add an **IF** condition:
   - **Work item fields condition**: `Work Type` (or `Issue Type`) **equals** `[System] Incident` *(or `Incident`)* — no manual label needed!
   - *(Optional)* Add `Labels` **does not contain** `automated-investigation` so incidents created by AWS DevOps Agent do not re-trigger the rule.
5. **Action**: Add **Send web request**:
   - **Web request URL**: Paste your **AWS DevOps Agent Space Webhook URL**.
   - **HTTP method**: `POST`
   - **Web request body**: `Custom data`
   - **Headers**: Add `Authorization` with value `Bearer <YOUR_DEVOPS_AGENT_API_KEY>` (check **Hidden** to mask it in logs).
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
6. Click **Turn on rule**.
7. Use the rule's **Audit log** tab inside Jira Automation to verify every outgoing HTTP `200 OK` call.

> [!TIP]
> You can also add a second Jira Automation rule with the **Issue commented** trigger (checking if `{{comment.body}}` contains `/investigate`) using the exact same **Send web request** action!

---

### Option 2: Lambda Webhook Receiver + Jira System Webhook

Use this option if you deployed the stack with `DeployWebhookReceiver=true` (`INBOUND_MODE=lambda`) and prefer Jira System Webhooks with built-in `/investigate` comment handling.

#### Step 5.1B: Retrieve the Secured Webhook URL
The Lambda Function URL is protected with a **cryptographic shared secret token** stored in AWS Secrets Manager (`devops-agent/jira-credentials`). Any incoming webhook request lacking this valid token is immediately rejected with **HTTP 403 Forbidden**.

Retrieve the full secured URL from Secrets Manager and CloudFormation:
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

echo "Secured Webhook URL: ${WEBHOOK_URL}?token=${WEBHOOK_TOKEN}"
```

*(Example: `https://3ra5eo6jjd5orsf4xvtwy6onbe0dvkyr.lambda-url.us-east-1.on.aws/?token=a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p6`)*

#### Step 5.2B: Register the Webhook in Jira
1. In Jira, click the **Settings icon** (gear ⚙️ in the top right header).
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
6. Scroll to the bottom of the page and click **Create**.

---

## 6. How Engineers Use the Bi-Directional Integration

This solution supports two core operational workflows:

### 1. Inbound: Trigger AWS DevOps Agent from Jira
* **Trigger on Incident Submission**: Whenever an incident or alert ticket is submitted in Jira (with issue type `Incident`/`Alert`, priority `Highest`/`Critical`, or label `aws-devops-agent`), the solution automatically prompts AWS DevOps Agent to initiate an autonomous diagnostic investigation on your AWS environment.
* **Trigger via Slash Command**: On any existing Jira ticket, comment:
  ```text
  /investigate
  ```
* **Instant Acknowledgment**: The webhook receiver immediately responds to the Jira ticket with an informational comment confirming the assigned AWS DevOps Agent Task ID and console tracking link.

### 2. Outbound: Automatically Create & Update Tickets from Non-Jira Sources
* **Automated Creation from Non-Jira Triggers**: Whenever a new investigation begins in AWS DevOps Agent triggered by **non-Jira sources** (such as Amazon CloudWatch alarms, AWS Console, AWS CLI, automated EventBridge rules, or third-party monitoring), the integration automatically creates a new Jira ticket in your project.
* **Live Investigation Updates**: As the agent analyzes the infrastructure, it posts step-by-step diagnostic progress notes.
* **Root Cause Analysis (RCA)**: When the investigation concludes, the integration appends the full RCA findings, affected resource ARNs, and recommended remediation actions, and attaches the `rca-completed` label.

### 3. What Happens When Someone Updates a Jira Ticket (`jira:issue_updated`)
When engineers interact with or modify an existing Jira ticket, the webhook receiver processes the update according to the action taken:

| Jira Update Action | System Behavior |
| :--- | :--- |
| **Comment with `/investigate`** | **Explicit Trigger**: Dispatches a fresh autonomous AWS DevOps Agent investigation task for the ticket. |
| **Add Label `aws-devops-agent`** | **Initial Launch**: If the ticket was not previously mapped to an active investigation, launches an investigation task and links the ticket. |
| **Ticket Resolved / Closed** | **Lifecycle Sync**: When the status transitions to *Done*, *Resolved*, or *Closed*, the integration updates the tracking state in DynamoDB to `RESOLVED`. |
| **Routine Edits (Assignee, Description, Move Columns)** | **Idempotency Guard**: If the ticket already has an active investigation in progress, routine edits are safely acknowledged (`HTTP 200 already_active`) without spawning duplicate investigations. |
| **Engineer Adds Comments / Details** | **In-Investigation AI Context**: If the **Atlassian Remote MCP Server** is enabled in your DevOps Agent Space, AWS DevOps Agent actively reads newly added comments, rollback notes, and attachments via MCP tools during its live reasoning loop. |

---

## 7. Useful Jira Service Management Queues & Dashboards (JQL)

Create saved queues and dashboard gadgets in your **Incident response** project (replace `INC` with your project key):

### Open AWS DevOps Agent Incidents:
```jql
project = "INC" AND issuetype in ("[System] Incident", "Incident") AND statusCategory != Done ORDER BY priority DESC, created DESC
```

### Incidents Ready for Responder Review (RCA Completed):
```jql
project = "INC" AND labels = "rca-completed" AND statusCategory != Done ORDER BY updated DESC
```

### Failed or Incomplete Investigations:
```jql
project = "INC" AND labels = "investigation-failed" ORDER BY updated DESC
```
