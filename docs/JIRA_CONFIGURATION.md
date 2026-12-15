# Jira Cloud Configuration & Incident Management Guide

This guide details all configuration steps required inside **Atlassian Jira Cloud** to connect directly to **AWS Ops Agent's Built-In Webhook** via **Jira Automation** and receive automated Root Cause Analysis (RCA) updates back from AWS.

---

## 1. Atlassian API Token Creation

The outbound `EventHandler` Lambda authenticates to Jira using HTTP Basic Authentication with your Atlassian account email and a standard API token.

1. Navigate to: **[Atlassian Security > API Tokens](https://id.atlassian.com/manage-profile/security/api-tokens)**.
2. Click **Create API token** *(choose the standard option, not "with scopes")*.
3. In the modal:
   - **Name**: `aws_ops_agent`
   - **Expires on**: Select your preferred expiration date (up to 1 year).
4. Click **Create** and copy the token immediately.

<p align="center">
  <img src="images/create-jira-api-token.png" alt="Create Jira API Token" width="550" />
</p>

---

## 2. Jira Project Permissions

Ensure the Atlassian user account associated with the API token has sufficient permissions in your target project (e.g. `ADK`, `KAN`, `INC`, or `OPS`):

1. In Jira, navigate to your project.
2. Click **Project settings** in the left navigation sidebar.
3. Select **Access** (in Team-managed projects) or **Permissions** (in Company-managed projects).
4. Verify your user has at least **Member**, **Service Desk Team**, or **Administrator** permissions:
   - **Browse Projects**: View the project and verify existence.
   - **Create Issues**: Open automated incident and investigation tickets for non-Jira alerts.
   - **Add Comments**: Post step-by-step telemetry updates and Root Cause Analysis (RCA) findings.
   - **Edit Issues**: Update issue labels (e.g. `rca-completed`, `aws-us-east-1`).
   - **Transition Issues**: Move tickets from *To Do* / *Open* to *Investigating* / *Work in progress* / *In Progress*.

---

## 3. Supported Jira Space Templates (Selectable at Deploy Time)

During deployment (`setup-jira-integration.sh` or `--jira-space kanban|jsm`), pick whichever Jira space template matches your team:

### A. Jira Software: `Kanban` (`--jira-space kanban`)
- **Best for**: Fastest setup on standard Jira Software (no Jira Service Management plan needed).
- **Work types**: Uses **`Task`** or **`Bug`** (automatically detected).
- **Comments**: Standard Jira comments visible to project members.
- **Workflow**: Moves tickets from `To Do` -> `In Progress` when analysis runs.
- **Triggering AWS**: Jira Automation triggers when a ticket carries the label `aws-ops-agent` (or `incident` / `alert`), or when someone posts `/investigate` in a comment.

### B. Jira Service Management: `Incident response` (`--jira-space jsm`)
- **Best for**: Dedicated SRE and ITSM incident workflows.
- **Work types**: Built-in **`[System] Incident`** (or **`Incident`**) and **`[System] Problem`**, automatically resolved when you press Enter for `Incident` during setup.
- **Private Internal Notes**: All AWS Ops Agent updates and Root Cause Analysis (RCA) panels are posted with `sd.public.comment` (`internal: true`), keeping AWS account IDs, ARNs, and logs private to your SRE/on-call responders and hidden from external customers.
- **Workflow**: Automatically transitions incidents to **`Investigating`** or **`Work in progress`**, while leaving final **`Resolved`** / **`Closed`** approval to human responders.
- **Triggering AWS**: Jira Automation triggers on any new `[System] Incident` or `Incident`, with no manual labels required.

---

## 4. Issue Creation Screen Fields (Avoid Blocking Required Fields)

When `EventHandler` Lambda creates a ticket for non-Jira AWS alerts via REST API v3, it sends:
- **Project**: Target Project Key (e.g. `ADK`, `KAN`, or `INC`)
- **Summary**: Investigation title with symptom
- **Description**: Rich Atlassian Document Format (ADF) context block
- **Issue Type**: `Task`/`Bug` (Kanban) or `[System] Incident`/`Incident` (JSM Incident response)
- **Priority**: `Highest` (Critical/Sev-1/Outage), `High` (5xx/Latency/Alarm), or `Medium`
- **Labels**: `aws-ops-agent`, `incident-management`, `automated-investigation`

> [!IMPORTANT]
> **Check Required Fields**:  
> In **Project settings > Request types / Fields**, verify that optional custom fields (such as *Affected services*, *Approvers*, *Affects Version*, or *Component*) are **NOT** marked as strictly **Required** on the create screen. If a custom field is strictly required, Jira will reject automated API creation unless that field is populated.

---

## 5. Direct Inbound Trigger Setup (Jira Automation -> AWS Ops Agent Webhook)

> [!IMPORTANT]
> **Mandatory Prerequisite**: Before configuring Jira Automation or running the CloudShell deployment script, create a Built-In Webhook in **AWS Ops Agent > Agent Space > Capabilities > Webhooks** using **API Key** authentication, and save both the **Webhook URL** and **API Key**.

### Step 5.1: Create the Rule on Ticket Creation
1. In Jira, open your project (`ADK`, `KAN`, or `INC`) and go to **Project settings > Automation** *(or **Settings > System > Global automation**)*.
2. Click **Create rule**.
3. **Trigger**: Choose **Work item created** *(or **Issue created**)*.
4. **Condition** *(choose based on your Jira Space Template)*:
   - **Kanban**: `Labels` **contains any of** `aws-ops-agent`, `incident`, `alert`.
   - **Jira Service Management (`Incident response`)**: `Work Type` (or `Issue Type`) **equals** `[System] Incident` *(or `Incident`)*, with no manual label needed.
   - **Every new ticket in a project (for example a `SUP` service desk)**: `Project` **equals** `SUP`, with no label or work type condition. Use this when tickets arrive as portal requests (such as `[System] Service request`) and carry no labels. If a project has high ticket volume, narrow it with `Request Type` **equals** a specific request type to limit the number of investigations.
   - **Loop guard (all options)**: Add `Labels` **does not contain** `automated-investigation` so tickets opened by AWS Ops Agent for CloudWatch/Console alerts do not re-trigger the automation rule.
5. **Action**: Add **Send web request**:
   - **Web request URL**: Paste your **AWS Ops Agent Space Webhook URL** (`https://event-ai.<region>.api.aws/webhook/generic/<id>`).
   - **HTTP method**: `POST`
   - **Headers**: Add `Authorization` with value `Bearer <YOUR_OPS_AGENT_API_KEY>` *(check **Hidden** to mask the token in logs)*.
   - **Web request body**: Select `Custom data` and paste the exact Ops Agent incident JSON schema:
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
6. Click **Turn on rule**.
7. Open the rule's **Audit log** tab inside Jira Automation after creating a test ticket to verify `HTTP 200 OK` delivery directly to AWS Ops Agent.

### Step 5.2: Optional Second Rule for `/investigate` Comments
To allow engineers to trigger an AWS Ops Agent investigation on any existing ticket by commenting `/investigate`:
1. Click **Create rule** in **Project settings > Automation**.
2. **Trigger**: **Issue commented**.
3. **Condition**: **Smart values condition**:
   - First value: `{{comment.body}}`
   - Condition: `contains`
   - Second value: `/investigate`
4. **Action**: Use the exact same **Send web request** configuration from Step 5.1, setting `"action": "updated"` in the JSON body.
5. Click **Turn on rule**.

### Step 5.3: Optional Third Rule to Notify AWS When Tickets Close
To notify AWS Ops Agent when an engineer resolves or closes a ticket:
1. Click **Create rule** in **Project settings > Automation**.
2. **Trigger**: **Work item transitioned** (to `Done`, `Resolved`, or `Closed`).
3. **Condition**: `Labels` **contains** `aws-ops-agent`.
4. **Action**: Use the same **Send web request** configuration from Step 5.1, setting `"action": "resolved"` in the JSON body.
5. Click **Turn on rule**.

---

## 6. How Engineers Use the Bi-Directional Integration

### 1. Inbound: Trigger AWS Ops Agent from Jira
* **Direct Delivery**: Creating a matching ticket (or commenting `/investigate`) fires Jira Automation directly to your AWS Ops Agent Built-In Webhook with Bearer API Key authentication.
* **Automatic Correlation**: When AWS Ops Agent starts the investigation and emits `Investigation Created` to EventBridge, `EventHandler` matches `incidentId` (`{{issue.key}}`) back to the original Jira ticket, posts the **Task ID** and AWS Console link, and streams progress and final RCA comments onto that exact same ticket.

### 2. Outbound: Automatically Create & Update Tickets from Non-Jira Sources
* **Automated Creation**: Whenever a new investigation begins in AWS Ops Agent from a non-Jira source (CloudWatch alarms, AWS Console, CLI, EventBridge rules, or third-party monitoring), `EventHandler` creates a new Jira ticket with label `automated-investigation`.
* **Live Updates & RCA**: As analysis progresses, `EventHandler` posts progress notes and then appends the full RCA findings, affected resource ARNs, and recommended remediations with the `rca-completed` label.

---

## 7. Let the Agent Create Jira Issues During an Investigation

By default, only the `EventHandler` Lambda creates Jira issues, and only when an investigation starts from a non-Jira source. The agent itself does not create issues even if its Jira account has the Create Issues permission, because it is not told to and may not have a write tool. Three things are needed.

1. **Register the Atlassian Remote MCP Server** as a Capability Provider in the Agent Space (`https://mcp.atlassian.com/v2/mcp`). Sign in with an Atlassian account that has **Create Issues** in the target project (see Section 2).
2. **Allow the create-issue tool.** In the Capability Provider settings, make sure the tool that creates Jira work items is enabled and not limited to read-only tools. The tool name depends on the current Atlassian MCP release, so confirm it in the tool list shown in the console.
3. **Tell the agent when to create issues.** Add this to the Agent Space custom instructions (or skill):

   ```text
   When an investigation finds a problem that needs follow-up work (a fix, a
   configuration change, or a postmortem), create a Jira issue in project SUP
   using the Atlassian tool. Set the summary to the finding, put the evidence and
   recommended steps in the description, and add the label
   automated-investigation. Add a link to the originating Jira ticket when there
   is one. Do not create a duplicate if an open issue with the same summary
   already exists.
   ```

   Replace `SUP` with your project key. The label `automated-investigation` keeps the loop guard in Section 5 working, so the new issue does not start another investigation.

Check the result by starting an investigation that has a clear follow-up action, then confirm a new issue appears in the project. If none appears, look in the investigation journal for a tool permission error. Required fields on the create screen can also block creation (see Section 4).

---

## 8. Useful Jira Filters, Queues & Dashboards (JQL)

### For Jira Software (Kanban, e.g. project `ADK` or `KAN`):
```jql
project = "ADK" AND labels = "aws-ops-agent" AND statusCategory != Done ORDER BY created DESC
```

### For Jira Service Management (Incident response, e.g. project `INC`):
```jql
project = "INC" AND issuetype in ("[System] Incident", "Incident") AND statusCategory != Done ORDER BY priority DESC, created DESC
```

### Investigations with Completed RCA:
```jql
labels = "rca-completed" AND statusCategory != Done ORDER BY updated DESC
```

### Failed or Incomplete Investigations:
```jql
labels = "investigation-failed" ORDER BY updated DESC
```
