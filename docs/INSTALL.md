# Step-by-Step Installation & Deployment Guide

This plain-English guide walks you through connecting **Atlassian Jira Cloud** and **AWS Ops Agent** in 5 steps. No local software installation is needed because everything runs inside your web browser using **AWS CloudShell**.

> [!NOTE]
> **Product Name Note**: AWS renamed **AWS DevOps Agent** to **AWS Ops Agent**. Repository and AWS stack names (`devops-agent-jira`) remain unchanged for backward compatibility.

---

## Before You Start: 4 Items to Collect on a Notepad

You will gather these 4 items in Steps 1 and 2 before running the CloudShell wizard:

- [ ] **Jira Website URL & Login Email** (e.g. `https://mycompany.atlassian.net` and `you@company.com`)
- [ ] **Jira API Token** (created in Step 1)
- [ ] **Jira Project Key** (the short uppercase letters on your tickets, like `ADK`, `KAN`, or `INC`)
- [ ] **AWS Ops Agent Built-In Webhook URL & API Key** (mandatory prerequisite, created in Step 2)

---

## Step 1: Set Up Atlassian Jira Space & API Token

1. **Sign in to Jira Cloud** (e.g. `https://mycompany.atlassian.net`).
   > [!TIP]
   > Copy your Jira Base URL directly from your browser's address bar:
   >
   > <p align="center">
   >   <img src="images/jira-base-url-address-bar.png" alt="Copy Jira Base URL from Address Bar" width="650" />
   > </p>

2. **Pick or Create Your Jira Space** *(you will select which one during Step 3)*:
   - **Option A: Jira Software (`Kanban`)**: Fastest setup on standard Jira. Uses `Task`/`Bug`, standard comments, and triggers when a ticket has the `aws-ops-agent` label.
   - **Option B: Jira Service Management (`Incident response`)**: Dedicated SRE/ITSM workflow. Uses `[System] Incident` / `Incident` (auto-detected), posts AWS updates and RCA as private **Internal notes** (hidden from external customers), and triggers automatically on any new Incident.
   - In **Project settings > Fields**, make sure optional custom fields (*Affected services*, *Approvers*, *Component*) are **not** marked as strictly Required when creating tickets.

3. **Create a Jira API Token**:
   - Open **[Atlassian Security > API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens)**.
   - Click **Create API token** *(choose the standard option, NOT "with scopes")*.
   - **Name**: `aws_ops_agent`.
   - **Expires on**: Choose an expiration date (up to 1 year).

   <p align="center">
     <img src="images/create-jira-api-token.png" alt="Create Atlassian API Token" width="550" />
   </p>

   - Click **Create** and copy the token to your notepad immediately (Jira only shows it once).

---

## Step 2: Set Up AWS Ops Agent Space & Built-In Webhook (Mandatory)

1. In the **AWS Management Console**, select your region (e.g. `us-east-1`) and open **AWS Ops Agent**.
2. Click **Agent spaces**, then click **Create agent space** *(skip to step 7 if you already have a space)*:

   <p align="center">
     <img src="images/create-agent-space.png" alt="Create Agent Space" width="700" />
   </p>

3. **Properties**: Name your space (e.g. `jira-integration`), keep *Auto-create a new role*, and click **Next**:

   <p align="center">
     <img src="images/create-agent-space-1.png" alt="Agent Space Properties" width="700" />
   </p>

4. **Scope**: Select *Individual accounts*, keep *Auto-create a new role*, and click **Next**:

   <p align="center">
     <img src="images/create-agent-space-2.png" alt="Agent Scope" width="700" />
   </p>

5. **Additional Configuration**: Keep the defaults and click **Next**:

   <p align="center">
     <img src="images/create-agent-space-3.png" alt="Additional Configuration" width="700" />
   </p>

6. **Review and Create**: Click **Create agent space**:

   <p align="center">
     <img src="images/create-agent-space-4.png" alt="Review and Create Agent Space" width="700" />
   </p>

7. **Note your Space Name or Space ID**: Copy the Space ID from the top breadcrumb (or simply type the Space Name in Step 3):

   <p align="center">
     <img src="images/aws-devops-agent-space-id.png" alt="AWS Ops Agent Space ID Breadcrumb" width="650" />
   </p>

8. **Create the Built-In Webhook (Mandatory Prerequisite)**:
   - Open your Agent Space and click the **Capabilities** tab.
   - Scroll down to **Webhooks** and click **Add webhook** (generic webhook).
   - Select **API Key** authentication *(do not choose HMAC, because Jira Automation sends Bearer API Keys directly)*.
   - Copy both the **Webhook URL** (`https://event-ai.<region>.api.aws/webhook/generic/...`) and the **API Key** onto your notepad.

---

## Step 3: Run the Guided Setup in AWS CloudShell

1. Open **[AWS CloudShell](https://console.aws.amazon.com/cloudshell/)** in the same AWS region as your Agent Space (`us-east-1`).
2. Paste this command and press **Enter**:
   ```bash
   git clone https://github.com/ksravikumar2005/devops-agent-jira.git
   cd devops-agent-jira
   bash cloudshell-setup.sh
   ```

   <p align="center">
     <img src="images/cloudshell-setup.png" alt="CloudShell Setup Wizard Launch" width="700" />
   </p>

3. Follow the prompts using your 4 notepad items:
   - **AWS Region**: Press Enter to accept your region (`us-east-1`).
   - **Agent Space**: Press Enter to accept your discovered space.
   - **AWS Ops Agent Webhook URL & API Key**: Paste the URL and API Key from Step 2.8.
   - **Jira Space Template**: Choose `1` for **Kanban** or `2` for **Incident response**.
   - **Jira URL, Email, API Token, Project Key**: Paste your details. The wizard verifies your Jira login automatically and prints your available project keys if a key is not found.
4. At the end, choose **1** to verify an outbound AWS investigation -> Jira ticket, and keep the printed Jira Automation JSON ready for Step 4.

---

## Step 4: Configure Jira Automation (Direct to AWS Ops Agent Webhook)

1. In Jira, open your project (`ADK`, `KAN`, or `INC`) > **Project settings > Automation** and click **Create rule**.
2. **Trigger**: Select **Work item created** *(or **Issue created**)*.
3. **Conditions**:
   - **Condition 1**:
     - **Kanban**: `Labels` **contains any of** `aws-ops-agent`, `incident`, `alert`.
     - **Incident response (JSM)**: `Work Type` (or `Issue Type`) **equals** `[System] Incident` *(or `Incident`)*, no label needed.
     - **Every new ticket in a project (for example `SUP`)**: Use `Project` **equals** `SUP` and no label or type condition. Use this for service desk requests that are not Incidents.
   - **Condition 2 (Loop guard)**: `Labels` **does not contain** `automated-investigation`.
4. **Action**: Select **Send web request**:
   - **Web request URL**: Your AWS Ops Agent Webhook URL (`https://event-ai.us-east-1.api.aws/webhook/generic/...`).
   - **HTTP method**: `POST`
   - **Headers**: Add `Authorization` with value `Bearer <YOUR_OPS_AGENT_API_KEY>` *(include `Bearer ` with a space, and check **Hidden**)*.
   - **Web request body**: Select **Custom data** and paste:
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
   - Check **Delay execution of subsequent rule actions until we've received a response for this web request**.
5. **Validate Before Saving**: Click **Validate your web request configuration**, type an existing ticket key (e.g. `ADK-2`), click **Validate**, and confirm **`200 OK`**.
6. Click **Next**, name the rule, and click **Turn on rule**.

---

## Step 5: Verify Both Directions

### Test 1: Jira -> AWS Ops Agent
1. Create a new ticket in Jira (add label `aws-ops-agent` on Kanban, or create an `Incident` on Incident response).
2. Check **Project settings > Automation > Audit log** in Jira and confirm **Success (200 OK)**.
3. Refresh your Jira ticket after 15-30 seconds to see the AWS Ops Agent Task ID, AWS Console link, and final Root Cause Analysis (RCA).

### Test 2: AWS Ops Agent -> Jira
```bash
bash scripts/create-real-investigation.sh \
  "Investigate High Latency Anomaly on Checkout API" \
  "CloudWatch metrics indicate elevated p99 latency on ALB target group."
```

<p align="center">
  <img src="images/investigation-devops-agent-1.png" alt="AWS Ops Agent Incident Response Dashboard" width="700" />
</p>

---

## Troubleshooting

| Symptom | Fix |
| :--- | :--- |
| Jira ticket did not trigger AWS | Open **Project settings > Automation > Audit log**. Verify the rule is turned on and your ticket matches the condition (`aws-ops-agent` label or `Incident` type). |
| A `SUP` ticket did not start an investigation | The rule matched only a label or the `Incident` type. Change Condition 1 to `Project` equals `SUP`. |
| Audit log shows `401` or `403` | Confirm the `Authorization` header starts with `Bearer ` (capital B + space) followed by your exact AWS Ops Agent API Key. |
| Audit log shows `400 Bad Request` | Re-copy the exact JSON block from Step 4 with `.jsonEncode` and test using **Validate**. |
| AWS finished investigating, no Jira comment | Run `aws logs tail "/aws/lambda/devops-agent-jira-integration-EventHandler" --region us-east-1 --since 30m` in CloudShell to inspect the exact error. |

---

## Teardown & Clean Up

To remove all created AWS resources (CloudFormation stack, Secrets Manager secret, and DynamoDB table):

```bash
bash cloudshell-setup.sh --cleanup
```
