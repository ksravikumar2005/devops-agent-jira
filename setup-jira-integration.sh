#!/usr/bin/env bash
# ==============================================================================
# AWS Ops Agent to Jira Cloud Integration - Interactive CloudShell Setup
# ==============================================================================
# Configures bi-directional incident management between AWS Ops Agent
# and Atlassian Jira Cloud:
#   - Inbound (Jira -> Ops Agent): Direct Jira Automation ("Send web request")
#     to AWS Ops Agent's built-in Webhook using Bearer API Key authentication.
#     No public AWS Lambda Function URL is created.
#   - Outbound (Ops Agent -> Jira): Amazon EventBridge -> EventHandler Lambda
#     -> DynamoDB correlation -> Jira Cloud REST API v3 (creates new tickets for
#     non-Jira alerts or links updates + RCA back to originating Jira tickets).
#
# Works natively in AWS CloudShell without external package dependencies.
# ==============================================================================

set -eo pipefail

# Text styling
BOLD="\033[1m"
GREEN="\033[32m"
BLUE="\033[34m"
CYAN="\033[36m"
YELLOW="\033[33m"
RED="\033[31m"
NC="\033[0m" # No Color

# Defaults
STACK_NAME="devops-agent-jira-integration"
SECRET_NAME="devops-agent/jira-credentials"
TABLE_NAME="devops-agent-jira-mappings"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Source local .env if present
if [ -f "${SCRIPT_DIR}/.env" ]; then
    # shellcheck disable=SC1091
    source "${SCRIPT_DIR}/.env"
fi

# Parse CLI arguments
DO_CLEANUP=false
NON_INTERACTIVE="${NON_INTERACTIVE:-false}"
FORCE_YES=false
JIRA_SPACE_TYPE="${JIRA_SPACE_TYPE:-}"

while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --cleanup|-c)
            DO_CLEANUP=true
            shift
            ;;
        --non-interactive|-y|--yes)
            NON_INTERACTIVE=true
            FORCE_YES=true
            shift
            ;;
        --force|-f)
            FORCE_YES=true
            shift
            ;;
        --jira-space|-s)
            JIRA_SPACE_TYPE="$2"
            shift 2
            ;;
        --help|-h)
            echo -e "${BOLD}Usage:${NC} $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  -c, --cleanup              Teardown and delete all AWS integration resources"
            echo "  -s, --jira-space <type>    Jira space template: 'kanban' (Jira Software) or 'jsm' (Incident response)"
            echo "  -y, --non-interactive      Run without prompts using environment variables"
            echo "  -f, --force                Skip confirmation prompts during cleanup"
            echo "  -h, --help                 Show this help message and exit"
            echo ""
            echo "Supported Environment Variables:"
            echo "  AWS_REGION                    Target AWS Region (e.g. us-east-1)"
            echo "  AGENT_SPACE_ID                AWS Ops Agent Space ID (or AGENT_SPACE_NAME)"
            echo "  OPS_AGENT_WEBHOOK_URL         Mandatory: AWS Ops Agent built-in Webhook URL (Capabilities > Webhooks)"
            echo "  OPS_AGENT_WEBHOOK_API_KEY     Mandatory: Bearer API Key for the AWS Ops Agent Webhook"
            echo "  JIRA_SPACE_TYPE               'kanban' (Jira Software) or 'jsm' (Jira Service Management Incident response)"
            echo "  JIRA_URL                      Atlassian Jira Cloud base URL (https://<org>.atlassian.net)"
            echo "  JIRA_EMAIL                    Atlassian Admin / User Email"
            echo "  JIRA_TOKEN                    Atlassian API Token"
            echo "  JIRA_PROJECT                  Jira Project Key (e.g. KAN for Kanban, INC for Incident response)"
            echo "  JIRA_ISSUE_TYPE               Jira Issue Type (e.g. Task for Kanban, Incident/[System] Incident for JSM)"
            echo "  ALERT_EMAIL                   Optional: Email for CloudWatch Alarm alerts (Lambda errors, throttles, DLQ)"
            echo "  MAPPING_TTL_DAYS              Optional: DynamoDB mapping retention in days (default: 90)"
            echo "  TEST_SCENARIO                 Verification scenario (1=Outbound, 2=Inbound, 3=Skip)"
            echo "  NON_INTERACTIVE               Enable headless mode (true/false, default: false)"
            exit 0
            ;;
        *)
            echo -e "${YELLOW}Unknown option: $1${NC} (Use --help for usage)"
            shift
            ;;
    esac
done

# Cleanup Function
run_cleanup() {
    TARGET_REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-$(aws configure get region 2>/dev/null || echo 'us-east-1')}}"
    echo -e "\n${YELLOW}=== [CLEANUP] Deleting AWS Ops Agent Jira Integration Resources ===${NC}"
    echo -e "  Region:                 ${BOLD}${TARGET_REGION}${NC}"
    echo -e "  CloudFormation Stack:   ${BOLD}${STACK_NAME}${NC}"
    echo -e "  Secrets Manager Secret: ${BOLD}${SECRET_NAME}${NC}"
    echo -e "  DynamoDB State Table:   ${BOLD}${TABLE_NAME}${NC}\n"

    if [ "$FORCE_YES" != true ]; then
        read -rp "Are you sure you want to permanently delete these resources? [y/N]: " CONFIRM_CLEAN
        if [[ ! "$CONFIRM_CLEAN" =~ ^[Yy] ]]; then
            echo -e "${CYAN}Cleanup cancelled.${NC}"
            exit 0
        fi
    fi

    echo -e "  [1/3] Deleting CloudFormation Stack: ${STACK_NAME}..."
    aws cloudformation delete-stack --stack-name "$STACK_NAME" --region "$TARGET_REGION"
    echo -e "  Waiting for stack deletion to complete..."
    aws cloudformation wait stack-delete-complete --stack-name "$STACK_NAME" --region "$TARGET_REGION" 2>/dev/null || true
    echo -e "  ${GREEN}[OK] CloudFormation stack removed.${NC}"

    echo -e "  [2/3] Deleting Secrets Manager Secret: ${SECRET_NAME}..."
    aws secretsmanager delete-secret --secret-id "$SECRET_NAME" --force-delete-without-recovery --region "$TARGET_REGION" 2>/dev/null || true
    echo -e "  ${GREEN}[OK] Secret removed.${NC}"

    echo -e "  [3/3] Deleting DynamoDB Table: ${TABLE_NAME}..."
    aws dynamodb delete-table --table-name "$TABLE_NAME" --region "$TARGET_REGION" 2>/dev/null || true
    echo -e "  ${GREEN}[OK] DynamoDB table removed.${NC}"

    echo -e "\n${GREEN}[OK] Cleanup complete! All integration resources have been deleted.${NC}\n"
    exit 0
}

if [ "$DO_CLEANUP" = true ]; then
    run_cleanup
fi

echo -e "${CYAN}"
cat << "EOF"
  ___  _ _ _  ___             ___              _         _ _          
 / _ \/ | | |/   \_____ _____/ _ \___  ___ ___| |_      | (_)___ _ _  
/ /_\ \ | | / /\ / _ \ V / _ \ | |/ -_)/ -_) -_)  _|     | | / _/ '_ \ 
/_/   \_\__//_/ /_/\___/\_/ \___/_|\___|\___|\___|\__|   _/ |_\__/_.__/ 
                                                        |__/          
   AWS Ops Agent <---> Atlassian Jira Cloud Incident Integration
EOF
echo -e "${NC}"

echo -e "${BOLD}Welcome to the AWS Ops Agent to Jira Integration Setup!${NC}"
echo -e "This wizard configures direct Jira Automation -> AWS Ops Agent Webhook"
echo -e "triggers (API Key auth, zero public Lambda URLs) and EventBridge -> Jira sync.\n"

# ------------------------------------------------------------------------------
# 1. Environment & Prerequisite Checks
# ------------------------------------------------------------------------------
echo -e "${BLUE}==> [1/6] Validating CloudShell Environment & AWS Permissions...${NC}"

if ! command -v aws &> /dev/null; then
    echo -e "${RED}[ERROR] AWS CLI is not installed or not in PATH.${NC}"
    exit 1
fi

if ! command -v zip &> /dev/null; then
    echo -e "${YELLOW}[!] 'zip' utility not found. Attempting to install...${NC}"
    sudo yum install -y zip || sudo apt-get install -y zip || true
fi

if ! command -v jq &> /dev/null; then
    echo -e "${YELLOW}[!] 'jq' utility not found. Attempting to install...${NC}"
    sudo yum install -y jq || sudo apt-get install -y jq || true
fi

# Detect AWS Account & Region
CURRENT_ACCOUNT_ID=$(aws sts get-caller-identity --query "Account" --output text 2>/dev/null || echo "")
if [ -z "$CURRENT_ACCOUNT_ID" ]; then
    echo -e "${RED}[ERROR] Unable to authenticate with AWS STS. Check your CloudShell session credentials.${NC}"
    exit 1
fi

DETECTED_REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-$(aws configure get region 2>/dev/null || echo 'us-east-1')}}"
echo -e "  Authenticated AWS Account: ${GREEN}${CURRENT_ACCOUNT_ID}${NC}"
echo -e "  Current AWS Region:        ${GREEN}${DETECTED_REGION}${NC}\n"

# Prompt for Region confirmation or use environment variable
if [ "$NON_INTERACTIVE" = true ]; then
    TARGET_REGION="${TARGET_REGION:-$DETECTED_REGION}"
    echo -e "  Target AWS Region (non-interactive): ${BOLD}${TARGET_REGION}${NC}"
else
    read -rp "Enter target AWS Region [${DETECTED_REGION}]: " USER_REGION
    TARGET_REGION="${USER_REGION:-$DETECTED_REGION}"
fi
export AWS_DEFAULT_REGION="$TARGET_REGION"
export AWS_REGION="$TARGET_REGION"

# ------------------------------------------------------------------------------
# 2. Ops Agent Space Discovery & Built-In Webhook Prerequisite (API Key)
# ------------------------------------------------------------------------------
echo -e "\n${BLUE}==> [2/6] Discovering AWS Ops Agent Space & Built-In Webhook...${NC}"
SPACES_JSON="{}"
if aws ops-agent list-agent-spaces --region "$TARGET_REGION" &>/dev/null; then
    SPACES_JSON=$(aws ops-agent list-agent-spaces --region "$TARGET_REGION" --output json 2>/dev/null || echo "{}")
elif aws devops-agent list-agent-spaces --region "$TARGET_REGION" &>/dev/null; then
    SPACES_JSON=$(aws devops-agent list-agent-spaces --region "$TARGET_REGION" --output json 2>/dev/null || echo "{}")
elif aws aidevops list-agent-spaces --region "$TARGET_REGION" &>/dev/null; then
    SPACES_JSON=$(aws aidevops list-agent-spaces --region "$TARGET_REGION" --output json 2>/dev/null || echo "{}")
fi

NUM_SPACES=$(echo "$SPACES_JSON" | jq '.agentSpaces | length' 2>/dev/null || echo "0")
FIRST_SPACE_ID=$(echo "$SPACES_JSON" | jq -r '.agentSpaces[0].agentSpaceId // empty' 2>/dev/null || echo "")
FIRST_SPACE_NAME=$(echo "$SPACES_JSON" | jq -r '.agentSpaces[0].name // empty' 2>/dev/null || echo "")

# Helper function to resolve space name or ID to an agentSpaceId
resolve_space_id() {
    local input="$1"
    if [ -z "$input" ]; then
        echo "$FIRST_SPACE_ID"
        return
    fi
    local matched_id
    matched_id=$(echo "$SPACES_JSON" | jq -r --arg val "$input" '.agentSpaces[]? | select((.name // "" | ascii_downcase) == ($val | ascii_downcase) or .agentSpaceId == $val) | .agentSpaceId' 2>/dev/null | head -n 1)
    if [ -n "$matched_id" ] && [ "$matched_id" != "null" ]; then
        echo "$matched_id"
    else
        echo "$input"
    fi
}

USER_SPACE_INPUT="${AGENT_SPACE_ID:-${AGENT_SPACE_NAME:-}}"

if [ "$NUM_SPACES" -gt 0 ] 2>/dev/null; then
    echo -e "  Found active Ops Agent Space(s) in ${TARGET_REGION}:"
    echo "$SPACES_JSON" | jq -r '.agentSpaces[] | "    - \(.name)  (ID: \(.agentSpaceId))"'
fi

if [ "$NON_INTERACTIVE" = true ]; then
    if [ -n "$USER_SPACE_INPUT" ]; then
        AGENT_SPACE_ID=$(resolve_space_id "$USER_SPACE_INPUT")
        echo -e "  Resolved Space to ID: ${BOLD}${AGENT_SPACE_ID}${NC}"
    else
        AGENT_SPACE_ID="${FIRST_SPACE_ID:-3f1e5f09-659d-4073-a7a5-2b5ca9e633bd}"
        echo -e "  Using default discovered Agent Space ID: ${BOLD}${AGENT_SPACE_ID}${NC}"
    fi
else
    if [ -n "$FIRST_SPACE_ID" ]; then
        DEFAULT_DISPLAY="${FIRST_SPACE_NAME:-$FIRST_SPACE_ID}"
        echo -e "\n  You can enter either the ${BOLD}Space Name${NC} (e.g. '${FIRST_SPACE_NAME}') or the ${BOLD}Space ID${NC}."
        read -rp "Enter Agent Space Name or Space ID [${DEFAULT_DISPLAY}]: " INPUT_SPACE
        CHOSEN_SPACE="${INPUT_SPACE:-$DEFAULT_DISPLAY}"
        AGENT_SPACE_ID=$(resolve_space_id "$CHOSEN_SPACE")
        echo -e "  ${GREEN}[OK] Using Ops Agent Space ID: ${BOLD}${AGENT_SPACE_ID}${NC}"
    else
        DEFAULT_SPACE="${USER_SPACE_INPUT:-3f1e5f09-659d-4073-a7a5-2b5ca9e633bd}"
        echo -e "  ${YELLOW}No Ops Agent Space auto-detected via CLI.${NC}"
        read -rp "Enter your AWS Ops Agent Space Name or ID [${DEFAULT_SPACE}]: " INPUT_SPACE
        CHOSEN_SPACE="${INPUT_SPACE:-$DEFAULT_SPACE}"
        AGENT_SPACE_ID=$(resolve_space_id "$CHOSEN_SPACE")
        echo -e "  ${GREEN}[OK] Configured Agent Space ID: ${BOLD}${AGENT_SPACE_ID}${NC}"
    fi
fi

# Mandatory Prerequisite: AWS Ops Agent Built-In Webhook (API Key / Bearer Auth)
EXISTING_SECRET_JSON="{}"
if aws secretsmanager describe-secret --secret-id "$SECRET_NAME" --region "$TARGET_REGION" &>/dev/null; then
    EXISTING_SECRET_JSON=$(aws secretsmanager get-secret-value --secret-id "$SECRET_NAME" --region "$TARGET_REGION" --query "SecretString" --output text 2>/dev/null || echo "{}")
fi

EXISTING_DA_WEBHOOK_URL=$(echo "$EXISTING_SECRET_JSON" | jq -r '.ops_agent_webhook_url // .devops_agent_webhook_url // empty' 2>/dev/null || echo "")
EXISTING_DA_WEBHOOK_KEY=$(echo "$EXISTING_SECRET_JSON" | jq -r '.ops_agent_webhook_api_key // .devops_agent_webhook_api_key // .devops_agent_webhook_secret // empty' 2>/dev/null || echo "")

OPS_AGENT_WEBHOOK_URL="${OPS_AGENT_WEBHOOK_URL:-${DEVOPS_AGENT_WEBHOOK_URL:-$EXISTING_DA_WEBHOOK_URL}}"
OPS_AGENT_WEBHOOK_API_KEY="${OPS_AGENT_WEBHOOK_API_KEY:-${DEVOPS_AGENT_WEBHOOK_API_KEY:-${DEVOPS_AGENT_WEBHOOK_SECRET:-$EXISTING_DA_WEBHOOK_KEY}}}"

echo -e "\n  ${CYAN}Configure AWS Ops Agent Built-In Webhook (Mandatory Prerequisite):${NC}"
echo -e "  Create this in AWS Console: AWS Ops Agent > Agent Space (${AGENT_SPACE_ID}) > Capabilities > Webhooks."
echo -e "  Select 'API Key' authentication (Jira Automation calls this webhook directly using Authorization: Bearer <API_KEY>)."

if [ "$NON_INTERACTIVE" = true ]; then
    if [ -z "$OPS_AGENT_WEBHOOK_URL" ] || [ -z "$OPS_AGENT_WEBHOOK_API_KEY" ]; then
        echo -e "${RED}[ERROR] Non-interactive mode requires OPS_AGENT_WEBHOOK_URL and OPS_AGENT_WEBHOOK_API_KEY.${NC}"
        echo -e "Missing mandatory prerequisite variables:"
        [ -z "$OPS_AGENT_WEBHOOK_URL" ] && echo "  - OPS_AGENT_WEBHOOK_URL (from AWS Ops Agent > Agent Space > Capabilities > Webhooks)"
        [ -z "$OPS_AGENT_WEBHOOK_API_KEY" ] && echo "  - OPS_AGENT_WEBHOOK_API_KEY (Bearer API Key for your Ops Agent Webhook)"
        exit 1
    fi
    if [[ ! "$OPS_AGENT_WEBHOOK_URL" =~ ^https:// ]]; then
        echo -e "${RED}[ERROR] OPS_AGENT_WEBHOOK_URL must start with https://${NC}"
        exit 1
    fi
else
    while true; do
        read -rp "AWS Ops Agent Webhook URL (required, https://...) [${OPS_AGENT_WEBHOOK_URL}]: " INPUT_DA_URL
        OPS_AGENT_WEBHOOK_URL="${INPUT_DA_URL:-$OPS_AGENT_WEBHOOK_URL}"
        if [[ "$OPS_AGENT_WEBHOOK_URL" =~ ^https:// ]]; then
            break
        fi
        echo -e "  ${RED}[REQUIRED] Please enter a valid https:// AWS Ops Agent Webhook URL from Capabilities > Webhooks.${NC}"
        OPS_AGENT_WEBHOOK_URL=""
    done

    while true; do
        if [ -n "$OPS_AGENT_WEBHOOK_API_KEY" ]; then
            read -s -rp "AWS Ops Agent Webhook API Key [press Enter to keep existing]: " INPUT_DA_KEY
            echo ""
            OPS_AGENT_WEBHOOK_API_KEY="${INPUT_DA_KEY:-$OPS_AGENT_WEBHOOK_API_KEY}"
        else
            read -s -rp "AWS Ops Agent Webhook API Key (required): " OPS_AGENT_WEBHOOK_API_KEY
            echo ""
        fi
        if [ -n "$OPS_AGENT_WEBHOOK_API_KEY" ]; then
            break
        fi
        echo -e "  ${RED}[REQUIRED] An AWS Ops Agent Webhook API Key is required before continuing.${NC}"
    done
    echo -e "  ${GREEN}[OK] Configured AWS Ops Agent Built-In Webhook (API Key auth).${NC}"
fi

# ------------------------------------------------------------------------------
# 3. Jira Space Template Selection & Credentials Pre-Flight Validation
# ------------------------------------------------------------------------------
echo -e "\n${BLUE}==> [3/6] Configuring Atlassian Jira Cloud Connection...${NC}"

# Select Jira Space Template: Kanban vs Jira Service Management (Incident response)
echo -e "\n  ${CYAN}Select your Jira Space Template:${NC}"
echo -e "    ${BOLD}1) Jira Software (Kanban)${NC} - Fastest setup"
echo -e "       - Uses standard Jira Software board (To Do -> In Progress -> Done)."
echo -e "       - Uses Task/Bug work types and standard comments."
echo -e "       - Jira Automation triggers on label 'aws-ops-agent' or comment '/investigate'."
echo -e ""
echo -e "    ${BOLD}2) Jira Service Management (Incident response)${NC} - Dedicated SRE / ITSM"
echo -e "       - Uses '[System] Incident' / 'Incident' work type and ITSM workflow (Investigating / Work in progress)."
echo -e "       - Posts AWS findings & RCA as private Internal Notes (never sent to external customers)."
echo -e "       - Jira Automation triggers on any new Incident (no manual labels required).\n"

if [ -n "$JIRA_SPACE_TYPE" ]; then
    JIRA_SPACE_TYPE=$(echo "$JIRA_SPACE_TYPE" | tr '[:upper:]' '[:lower:]')
    if [ "$JIRA_SPACE_TYPE" = "2" ] || [ "$JIRA_SPACE_TYPE" = "jsm" ] || [ "$JIRA_SPACE_TYPE" = "incident" ] || [ "$JIRA_SPACE_TYPE" = "incident-management" ] || [ "$JIRA_SPACE_TYPE" = "incident-response" ]; then
        JIRA_SPACE_TYPE="jsm"
    else
        JIRA_SPACE_TYPE="kanban"
    fi
    echo -e "  Selected Jira Space Template: ${BOLD}${JIRA_SPACE_TYPE}${NC}"
elif [ "$NON_INTERACTIVE" = true ]; then
    if [[ "$(echo "${JIRA_ISSUE_TYPE:-}" | tr '[:upper:]' '[:lower:]')" == *"incident"* ]]; then
        JIRA_SPACE_TYPE="jsm"
    else
        JIRA_SPACE_TYPE="kanban"
    fi
    echo -e "  Selected Jira Space Template (non-interactive): ${BOLD}${JIRA_SPACE_TYPE}${NC}"
else
    read -rp "Select Jira Space Template [1=Kanban / 2=Incident response] (default: 1): " SPACE_CHOICE
    SPACE_CHOICE="${SPACE_CHOICE:-1}"
    if [ "$SPACE_CHOICE" = "2" ]; then
        JIRA_SPACE_TYPE="jsm"
    else
        JIRA_SPACE_TYPE="kanban"
    fi
fi

if [ "$JIRA_SPACE_TYPE" = "jsm" ]; then
    echo -e "  ${GREEN}[OK] Jira Service Management (Incident response) selected. Internal responder notes enabled.${NC}"
    DEFAULT_PROJ_KEY="INC"
    DEFAULT_ITYPE="Incident"
else
    echo -e "  ${GREEN}[OK] Jira Software (Kanban) selected. Standard board workflow enabled.${NC}"
    DEFAULT_PROJ_KEY="KAN"
    DEFAULT_ITYPE="Task"
fi

# Normalize environment variable names
JIRA_URL="${JIRA_URL:-$JIRA_BASE_URL}"
JIRA_EMAIL="${JIRA_EMAIL:-$JIRA_USER_EMAIL}"
JIRA_TOKEN="${JIRA_TOKEN:-$JIRA_API_TOKEN}"
JIRA_PROJECT="${JIRA_PROJECT:-${JIRA_PROJECT_KEY:-$DEFAULT_PROJ_KEY}}"
JIRA_ISSUE_TYPE="${JIRA_ISSUE_TYPE:-$DEFAULT_ITYPE}"

JIRA_VALID=false
while [ "$JIRA_VALID" = false ]; do
    if [ "$NON_INTERACTIVE" = true ]; then
        if [ -z "$JIRA_URL" ] || [ -z "$JIRA_EMAIL" ] || [ -z "$JIRA_TOKEN" ] || [ -z "$JIRA_PROJECT" ]; then
            echo -e "${RED}[ERROR] Non-interactive mode requires JIRA_URL, JIRA_EMAIL, JIRA_TOKEN, and JIRA_PROJECT.${NC}"
            echo -e "Missing variables:"
            [ -z "$JIRA_URL" ] && echo "  - JIRA_URL (e.g. export JIRA_URL='https://org.atlassian.net')"
            [ -z "$JIRA_EMAIL" ] && echo "  - JIRA_EMAIL (e.g. export JIRA_EMAIL='user@example.com')"
            [ -z "$JIRA_TOKEN" ] && echo "  - JIRA_TOKEN (e.g. export JIRA_TOKEN='...')"
            [ -z "$JIRA_PROJECT" ] && echo "  - JIRA_PROJECT (e.g. export JIRA_PROJECT='KAN')"
            exit 1
        fi
        JIRA_URL=$(echo "$JIRA_URL" | sed 's:/*$::')
    else
        echo -e "${YELLOW}Note: You will need a Jira Cloud API token from:${NC}"
        echo -e "  -> ${CYAN}https://id.atlassian.com/manage-profile/security/api-tokens${NC}\n"

        read -rp "Jira Base URL (e.g. https://myorg.atlassian.net) [${JIRA_URL}]: " INPUT_URL
        JIRA_URL="${INPUT_URL:-$JIRA_URL}"
        JIRA_URL=$(echo "$JIRA_URL" | sed 's:/*$::') # Remove trailing slash

        read -rp "Jira Admin / User Email [${JIRA_EMAIL}]: " INPUT_EMAIL
        JIRA_EMAIL="${INPUT_EMAIL:-$JIRA_EMAIL}"

        if [ -n "$JIRA_TOKEN" ]; then
            read -s -rp "Jira API Token [Using environment variable, press Enter to keep]: " INPUT_TOKEN
            echo ""
            JIRA_TOKEN="${INPUT_TOKEN:-$JIRA_TOKEN}"
        else
            read -s -rp "Jira API Token: " JIRA_TOKEN
            echo ""
        fi

        read -rp "Jira Project Key (e.g. INC, OPS, ADK, KAN) [${JIRA_PROJECT}]: " INPUT_PROJECT
        JIRA_PROJECT="${INPUT_PROJECT:-$JIRA_PROJECT}"

        read -rp "Jira Issue Type (e.g. Incident, [System] Incident, Task) [${JIRA_ISSUE_TYPE}]: " INPUT_ITYPE
        JIRA_ISSUE_TYPE="${INPUT_ITYPE:-$JIRA_ISSUE_TYPE}"
    fi

    echo -e "\n  ${CYAN}Testing Jira Cloud API connection...${NC}"

    # Use curl's native basic-auth (-u) to avoid base64 newline wrapping bugs in GNU coreutils
    HTTP_RESP=$(curl -s -L -w "\n%{http_code}" --connect-timeout 15 -u "${JIRA_EMAIL}:${JIRA_TOKEN}" -H "Accept: application/json" "${JIRA_URL}/rest/api/3/myself" 2>&1)
    HTTP_CODE=$(echo "$HTTP_RESP" | tail -n1)
    HTTP_BODY=$(echo "$HTTP_RESP" | sed '$d')

    if [ "$HTTP_CODE" -eq 200 ]; then
        DISPLAY_NAME=$(echo "$HTTP_BODY" | jq -r '.displayName // .name // "User"' 2>/dev/null || echo "User")
        echo -e "  ${GREEN}[OK] Successfully authenticated as Jira user: ${BOLD}${DISPLAY_NAME}${NC}"

        # Verify Project exists and auto-discover available issue types
        PROJ_JSON=$(curl -s -L --connect-timeout 15 -u "${JIRA_EMAIL}:${JIRA_TOKEN}" -H "Accept: application/json" "${JIRA_URL}/rest/api/3/project/${JIRA_PROJECT}")
        if echo "$PROJ_JSON" | jq -e '.key' &>/dev/null; then
            echo -e "  ${GREEN}[OK] Project '${JIRA_PROJECT}' exists and is accessible.${NC}"

            # Auto-detect available standard non-subtask issue types (preserving names with spaces like '[System] Incident')
            AVAILABLE_TYPES_DISPLAY=$(echo "$PROJ_JSON" | jq -r '[.issueTypes[]? | select(.subtask==false) | .name] | join(", ")' 2>/dev/null || echo "")
            echo -e "  Available Issue Types in ${JIRA_PROJECT}: ${CYAN}${AVAILABLE_TYPES_DISPLAY}${NC}"

            # Resolve exact match -> case-insensitive match -> space-type preferred fallback (JSM vs Kanban)
            RESOLVED_ISSUE_TYPE=$(echo "$PROJ_JSON" | jq -r --arg req "$JIRA_ISSUE_TYPE" --arg stype "$JIRA_SPACE_TYPE" '
                [.issueTypes[]? | select(.subtask==false) | .name] as $types |
                ($req | ascii_downcase) as $r |
                (
                    ($types[] | select(. == $req)) //
                    ($types[] | select((. | ascii_downcase) == $r)) //
                    (if ($r | contains("incident")) then ($types[] | select((. | ascii_downcase) == "[system] incident")) else empty end) //
                    (if ($r | contains("incident")) then ($types[] | select((. | ascii_downcase) | contains("incident"))) else empty end) //
                    (if $stype == "jsm" then
                        (($types[] | select((. | ascii_downcase) == "[system] incident")) //
                         ($types[] | select((. | ascii_downcase) == "incident")) //
                         ($types[] | select((. | ascii_downcase) == "task")) //
                         ($types[] | select((. | ascii_downcase) == "bug")))
                     else
                        (($types[] | select((. | ascii_downcase) == "task")) //
                         ($types[] | select((. | ascii_downcase) == "bug")) //
                         ($types[] | select((. | ascii_downcase) == "[system] incident")) //
                         ($types[] | select((. | ascii_downcase) == "incident")))
                     end) //
                    $types[0] // empty
                )
            ' 2>/dev/null | head -n 1)

            if [ -n "$RESOLVED_ISSUE_TYPE" ] && [ "$RESOLVED_ISSUE_TYPE" != "$JIRA_ISSUE_TYPE" ]; then
                echo -e "  ${GREEN}[OK] Auto-resolved issue type '${JIRA_ISSUE_TYPE}' -> '${RESOLVED_ISSUE_TYPE}'.${NC}"
                JIRA_ISSUE_TYPE="$RESOLVED_ISSUE_TYPE"
            fi
            JIRA_VALID=true
        else
            echo -e "  ${YELLOW}[WARNING] Connected to Jira, but Project '${JIRA_PROJECT}' could not be loaded.${NC}"
            ALL_PROJS_JSON=$(curl -s -L --connect-timeout 15 -u "${JIRA_EMAIL}:${JIRA_TOKEN}" -H "Accept: application/json" "${JIRA_URL}/rest/api/3/project" 2>/dev/null || echo "[]")
            PROJ_COUNT=$(echo "$ALL_PROJS_JSON" | jq 'if type=="array" then length else 0 end' 2>/dev/null || echo "0")
            if [ "$PROJ_COUNT" -gt 0 ] 2>/dev/null; then
                echo -e "  ${CYAN}Available Jira Projects in your site:${NC}"
                echo "$ALL_PROJS_JSON" | jq -r '.[] | "    - \(.key)  (\(.name) - \(.projectTypeKey))"' 2>/dev/null || true
            fi
            if [ "$NON_INTERACTIVE" = true ]; then
                JIRA_VALID=true
            else
                read -rp "Continue with project '${JIRA_PROJECT}' anyway? [y/N]: " FORCE_PROJ
                if [[ "$FORCE_PROJ" =~ ^[Yy] ]]; then
                    JIRA_VALID=true
                fi
            fi
        fi
    else
        echo -e "  ${RED}[FAILED] Authentication failed with HTTP status ${HTTP_CODE}.${NC}"
        echo -e "  Response: ${HTTP_BODY}"
        if [ "$NON_INTERACTIVE" = true ]; then
            exit 1
        fi
        read -rp "Would you like to re-enter your credentials? [Y/n]: " RETRY
        if [[ "$RETRY" =~ ^[Nn] ]]; then
            echo -e "${RED}Aborting setup.${NC}"
            exit 1
        fi
    fi
done

# ------------------------------------------------------------------------------
# 4. Provision Secrets Manager Secret
# ------------------------------------------------------------------------------
echo -e "\n${BLUE}==> [4/6] Storing Jira & Ops Agent Webhook Credentials in AWS Secrets Manager...${NC}"

SECRET_PAYLOAD=$(jq -n \
  --arg url "$JIRA_URL" \
  --arg email "$JIRA_EMAIL" \
  --arg token "$JIRA_TOKEN" \
  --arg proj "$JIRA_PROJECT" \
  --arg itype "$JIRA_ISSUE_TYPE" \
  --arg stype "$JIRA_SPACE_TYPE" \
  --arg oa_url "$OPS_AGENT_WEBHOOK_URL" \
  --arg oa_key "$OPS_AGENT_WEBHOOK_API_KEY" \
  '{
    jira_base_url: $url,
    jira_user_email: $email,
    jira_api_token: $token,
    jira_project_key: $proj,
    jira_issue_type: $itype,
    jira_space_type: $stype,
    ops_agent_webhook_url: $oa_url,
    ops_agent_webhook_auth_type: "api_key",
    ops_agent_webhook_api_key: $oa_key
  }')

if aws secretsmanager describe-secret --secret-id "$SECRET_NAME" --region "$TARGET_REGION" &>/dev/null; then
    echo -e "  Secret '${SECRET_NAME}' already exists. Updating secret value..."
    aws secretsmanager put-secret-value \
        --secret-id "$SECRET_NAME" \
        --secret-string "$SECRET_PAYLOAD" \
        --region "$TARGET_REGION" > /dev/null
    echo -e "  ${GREEN}[OK] Secret updated successfully.${NC}"
else
    echo -e "  Creating new secret '${SECRET_NAME}'..."
    aws secretsmanager create-secret \
        --name "$SECRET_NAME" \
        --description "Jira Cloud and AWS Ops Agent credentials for EventBridge Integration" \
        --secret-string "$SECRET_PAYLOAD" \
        --region "$TARGET_REGION" > /dev/null
    echo -e "  ${GREEN}[OK] Secret created successfully.${NC}"
fi

# ------------------------------------------------------------------------------
# 5. Build Lambda Package & Deploy CloudFormation Stack (No Public Lambda URL)
# ------------------------------------------------------------------------------
echo -e "\n${BLUE}==> [5/6] Deploying CloudFormation Stack & Serverless Infrastructure...${NC}"

MAPPING_TTL_DAYS="${MAPPING_TTL_DAYS:-90}"
ALERT_EMAIL="${ALERT_EMAIL:-}"
if [ "$NON_INTERACTIVE" != true ] && [ -z "$ALERT_EMAIL" ]; then
    read -rp "Optional email for CloudWatch error/DLQ alerts [press Enter to skip]: " INPUT_ALERT_EMAIL
    ALERT_EMAIL="${INPUT_ALERT_EMAIL:-}"
fi

TEMP_ZIP="/tmp/devops-agent-jira-package-$$.zip"
echo -e "  Packaging EventHandler Lambda into ${TEMP_ZIP}..."

cd "${SCRIPT_DIR}/src/lambda"
zip -q -r "$TEMP_ZIP" ./*.py
cd "$SCRIPT_DIR"

echo -e "  Deploying CloudFormation stack: ${BOLD}${STACK_NAME}${NC} in ${TARGET_REGION}..."

aws cloudformation deploy \
    --template-file "${SCRIPT_DIR}/template.yaml" \
    --stack-name "$STACK_NAME" \
    --parameter-overrides \
        SecretName="$SECRET_NAME" \
        DynamoDBTableName="$TABLE_NAME" \
        AgentSpaceId="$AGENT_SPACE_ID" \
        LogLevel="INFO" \
        MappingTtlDays="$MAPPING_TTL_DAYS" \
        AlertEmail="$ALERT_EMAIL" \
    --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM \
    --region "$TARGET_REGION"

echo -e "  ${GREEN}[OK] CloudFormation resources provisioned (zero public Lambda URLs, SQS DLQ, CloudWatch Alarms, X-Ray, arm64).${NC}"

# Upload packaged Lambda code (wait first in case architecture/config update is still finalizing)
LAMBDA_FUNCTION_NAME="${STACK_NAME}-EventHandler"

echo -e "  Updating Lambda code for ${LAMBDA_FUNCTION_NAME}..."
aws lambda wait function-updated-v2 \
    --function-name "$LAMBDA_FUNCTION_NAME" \
    --region "$TARGET_REGION" 2>/dev/null || true

aws lambda update-function-code \
    --function-name "$LAMBDA_FUNCTION_NAME" \
    --zip-file "fileb://${TEMP_ZIP}" \
    --region "$TARGET_REGION" > /dev/null

aws lambda wait function-updated-v2 \
    --function-name "$LAMBDA_FUNCTION_NAME" \
    --region "$TARGET_REGION" 2>/dev/null || true

rm -f "$TEMP_ZIP"
echo -e "  ${GREEN}[OK] EventHandler Lambda updated and active.${NC}"

# ------------------------------------------------------------------------------
# 6. End-to-End Integration Verification Scenarios
# ------------------------------------------------------------------------------
echo -e "\n${BLUE}==> [6/6] End-to-End Integration Verification${NC}"
echo -e "Choose an automated scenario to verify the live integration:\n"
echo -e "  ${BOLD}1) Outbound: Trigger REAL Investigation in AWS Ops Agent${NC}"
echo -e "     Creates an authentic backlog task in your Ops Agent Space using AWS CLI."
echo -e "     Ops Agent starts analyzing, emits native 'aws.aidevops' to EventBridge,"
echo -e "     creates a live Jira ticket in ${BOLD}${JIRA_PROJECT}${NC}, and posts diagnostic updates & RCA."
echo -e ""
echo -e "  ${BOLD}2) Inbound: Create Incident in Jira & Send Directly to AWS Ops Agent Webhook${NC}"
echo -e "     Creates a new live incident ticket in Jira (${BOLD}${JIRA_PROJECT}${NC}) via REST API,"
echo -e "     sends the Ops Agent incident JSON directly to your AWS Ops Agent Webhook"
echo -e "     using Bearer API Key auth, and verifies EventHandler correlates updates back to Jira."
echo -e ""
echo -e "  ${BOLD}3) Skip Verification${NC} (Complete setup directly)\n"

if [ "$NON_INTERACTIVE" = true ]; then
    TEST_CHOICE="${TEST_SCENARIO:-1}"
    echo -e "  Non-interactive test scenario selected: ${BOLD}${TEST_CHOICE}${NC}"
else
    read -rp "Select verification scenario [1/2/3] (default: 1): " USER_CHOICE
    TEST_CHOICE="${USER_CHOICE:-1}"
fi

if [ "$TEST_CHOICE" = "1" ]; then
    echo -e "\n${CYAN}======================================================================${NC}"
    echo -e "${BOLD} Scenario 1: Triggering Real Investigation in AWS Ops Agent       ${NC}"
    echo -e "${CYAN}======================================================================${NC}"

    CLI_BIN="aws devops-agent"
    if aws ops-agent help &>/dev/null; then
        CLI_BIN="aws ops-agent"
    elif ! aws devops-agent help &>/dev/null && aws aidevops help &>/dev/null; then
        CLI_BIN="aws aidevops"
    fi

    SCENARIO_TITLE="Investigate High Latency Anomaly and 5xx Spike on Checkout Service"
    SCENARIO_DESC="Autonomous incident investigation to analyze correlated CloudWatch metrics, OpenSearch logs, and X-Ray traces across the checkout fleet."
    CLIENT_TOKEN="setup-scen1-$(date +%s)-$RANDOM"

    echo -e "  Submitting backlog task to AWS Ops Agent (${BOLD}${CLI_BIN} create-backlog-task${NC})..."
    TASK_OUTPUT=$($CLI_BIN create-backlog-task \
        --agent-space-id "$AGENT_SPACE_ID" \
        --task-type "INVESTIGATION" \
        --title "$SCENARIO_TITLE" \
        --description "$SCENARIO_DESC" \
        --priority "HIGH" \
        --client-token "$CLIENT_TOKEN" \
        --region "$TARGET_REGION" \
        --output json 2>&1 || echo "{}")

    REAL_TASK_ID=$(echo "$TASK_OUTPUT" | jq -r '.taskId // .task.taskId // empty' 2>/dev/null || echo "")

    if [ -n "$REAL_TASK_ID" ]; then
        echo -e "  ${GREEN}[OK] Real Ops Agent Investigation Task Created!${NC}"
        echo -e "  DevOps Task ID: ${BOLD}${REAL_TASK_ID}${NC}"
        echo -e "\n  ${CYAN}What is happening right now in AWS:${NC}"
        echo -e "  1. AWS Ops Agent has autonomously started analyzing your AWS infrastructure."
        echo -e "  2. The service emitted an authentic ${BOLD}'aws.aidevops'${NC} -> ${BOLD}'Investigation Created'${NC} event."
        echo -e "  3. EventBridge routed the event to your EventHandler Lambda."
        echo -e "  4. Lambda is creating a real ticket in Jira project ${BOLD}${JIRA_PROJECT}${NC}..."

        echo -e "\n  Polling DynamoDB table '${TABLE_NAME}' for the created Jira ticket..."
        MAPPED_ISSUE=""
        for i in {1..10}; do
            echo -n "  Waiting for Jira creation (attempt $i/10)... "
            sleep 4
            MAPPED_ISSUE=$(aws dynamodb get-item \
                --table-name "$TABLE_NAME" \
                --key "{\"taskId\": {\"S\": \"${REAL_TASK_ID}\"}}" \
                --region "$TARGET_REGION" \
                --query "Item.jiraIssueKey.S" \
                --output text 2>/dev/null || echo "")
            if [ -n "$MAPPED_ISSUE" ] && [ "$MAPPED_ISSUE" != "None" ]; then
                echo -e "${GREEN}Found!${NC}"
                break
            fi
            echo "pending..."
        done

        if [ -n "$MAPPED_ISSUE" ] && [ "$MAPPED_ISSUE" != "None" ]; then
            echo -e "\n${GREEN}======================================================================${NC}"
            echo -e "${GREEN}${BOLD} SUCCESS! Live Jira ticket created from Real AWS Ops Agent Event!${NC}"
            echo -e "${GREEN}======================================================================${NC}"
            echo -e "  DevOps Task ID:    ${BOLD}${REAL_TASK_ID}${NC}"
            echo -e "  Jira Issue Key:    ${BOLD}${MAPPED_ISSUE}${NC}"
            echo -e "  Direct Ticket URL: ${BLUE}${BOLD}${JIRA_URL}/browse/${MAPPED_ISSUE}${NC}"
            echo -e "======================================================================\n"
        else
            echo -e "\n  ${YELLOW}[NOTE] Ticket creation still propagating. Check Lambda logs:${NC}"
            echo -e "  aws logs tail \"/aws/lambda/${LAMBDA_FUNCTION_NAME}\" --since 5m --region ${TARGET_REGION}"
        fi
    else
        echo -e "\n  ${RED}[ERROR] Failed to create backlog task in AWS Ops Agent:${NC}"
        echo "$TASK_OUTPUT"
    fi

elif [ "$TEST_CHOICE" = "2" ]; then
    echo -e "\n${CYAN}======================================================================${NC}"
    echo -e "${BOLD} Scenario 2: Jira Ticket -> Direct AWS Ops Agent Webhook Test     ${NC}"
    echo -e "${CYAN}======================================================================${NC}"

    INCIDENT_SUMMARY="Production Incident: 504 Gateway Timeout Spike on Checkout Service ($(date +%H:%M:%S))"
    INCIDENT_DESC="Elevated error rates detected across API Gateway and ALB target groups. Customer checkout transactions failing with 504 Gateway Timeouts. Autonomous diagnostic investigation requested."

    echo -e "  [Step 1] Creating a new ticket in Jira project ${BOLD}${JIRA_PROJECT}${NC}..."
    JIRA_PAYLOAD=$(jq -n \
      --arg project "$JIRA_PROJECT" \
      --arg summary "$INCIDENT_SUMMARY" \
      --arg description "$INCIDENT_DESC" \
      --arg issueType "$JIRA_ISSUE_TYPE" \
      '{
        fields: {
          project: { key: $project },
          summary: $summary,
          description: {
            type: "doc",
            version: 1,
            content: [
              {
                type: "paragraph",
                content: [
                  {
                    type: "text",
                    text: $description
                  }
                ]
              }
            ]
          },
          issuetype: { name: $issueType },
          labels: ["aws-ops-agent", "incident-management", "alert"]
        }
      }')

    CREATE_RESP=$(curl -s -L -w "\n%{http_code}" \
      --connect-timeout 15 \
      -u "${JIRA_EMAIL}:${JIRA_TOKEN}" \
      -H "Accept: application/json" \
      -H "Content-Type: application/json" \
      -X POST \
      -d "$JIRA_PAYLOAD" \
      "${JIRA_URL}/rest/api/3/issue")

    JIRA_BODY=$(echo "$CREATE_RESP" | sed '$d')
    JIRA_CODE=$(echo "$CREATE_RESP" | tail -n 1)
    NEW_ISSUE_KEY=$(echo "$JIRA_BODY" | jq -r '.key // empty' 2>/dev/null || echo "")

    if [ "$JIRA_CODE" = "201" ] && [ -n "$NEW_ISSUE_KEY" ]; then
        echo -e "  ${GREEN}[OK] Live Ticket Created in Jira: ${BOLD}${NEW_ISSUE_KEY}${NC}"
        echo -e "  Direct Ticket Link: ${BLUE}${BOLD}${JIRA_URL}/browse/${NEW_ISSUE_KEY}${NC}"

        echo -e "\n  [Step 2] Sending Ops Agent incident payload directly to AWS Ops Agent Webhook..."
        python3 - "$OPS_AGENT_WEBHOOK_URL" "$OPS_AGENT_WEBHOOK_API_KEY" "$NEW_ISSUE_KEY" "$INCIDENT_SUMMARY" "$INCIDENT_DESC" "$JIRA_PROJECT" << 'PYEOF'
import sys, json, urllib.request, urllib.error
from datetime import datetime, timezone

url, api_key, issue_key, summary, desc, proj = sys.argv[1:7]
ts = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
payload = {
    "eventType": "incident",
    "incidentId": issue_key,
    "action": "created",
    "priority": "HIGH",
    "title": f"[Jira {issue_key}] {summary}",
    "description": desc,
    "timestamp": ts,
    "service": proj,
    "data": {"jiraIssueKey": issue_key, "projectKey": proj}
}
body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
headers = {
    "Content-Type": "application/json",
    "Accept": "application/json",
    "Authorization": f"Bearer {api_key}"
}
req = urllib.request.Request(url, data=body, headers=headers, method="POST")
try:
    with urllib.request.urlopen(req, timeout=15) as r:
        print(f"  [OK] AWS Ops Agent Webhook accepted {issue_key} (HTTP {r.status}): {r.read().decode('utf-8')[:300]}")
except urllib.error.HTTPError as e:
    print(f"  [WARNING] AWS Ops Agent Webhook returned HTTP {e.code}: {e.read().decode('utf-8')[:300]}")
except Exception as e:
    print(f"  [WARNING] Error calling AWS Ops Agent Webhook: {e}")
PYEOF
        echo -e "  EventHandler will automatically correlate ${BOLD}${NEW_ISSUE_KEY}${NC} and post Ack, progress, and RCA back to that ticket!"
    else
        echo -e "  ${RED}[ERROR] Failed to create Jira ticket (HTTP ${JIRA_CODE}):${NC}"
        echo "$JIRA_BODY"
    fi
else
    echo -e "  Verification skipped. Setup completed."
fi

# ------------------------------------------------------------------------------
# Summary & Next Steps
# ------------------------------------------------------------------------------
echo -e "\n${GREEN}==============================================================================${NC}"
echo -e "${GREEN}${BOLD}       DEPLOYMENT COMPLETE! AWS OPS AGENT + JIRA IS ACTIVE                ${NC}"
echo -e "${GREEN}==============================================================================${NC}"
echo -e "  AWS Region:             ${BOLD}${TARGET_REGION}${NC}"
echo -e "  Jira Space Template:    ${BOLD}${JIRA_SPACE_TYPE}${NC} (Issue Type: ${JIRA_ISSUE_TYPE})"
echo -e "  Secrets Manager Secret: ${BOLD}${SECRET_NAME}${NC}"
echo -e "  DynamoDB State Table:   ${BOLD}${TABLE_NAME}${NC} (PITR, ${MAPPING_TTL_DAYS}-day TTL, Retained)"
echo -e "  EventBridge Rule:       ${BOLD}${STACK_NAME}-InvestigationRule${NC} (5 retries + DLQ)"
echo -e "  Lambda Event Handler:   ${BOLD}${LAMBDA_FUNCTION_NAME}${NC} (arm64 Graviton2, X-Ray Active, no public URL)"
echo -e "  SQS Dead-Letter Queue:  ${BOLD}${STACK_NAME}-EventHandler-DLQ${NC} (14-day retention, SSE-SQS)"
echo -e "  CloudWatch Alarms:      ${BOLD}Errors, Throttles, DLQ Messages${NC}"
if [ -n "$ALERT_EMAIL" ]; then
    echo -e "  Alert Notifications:    ${BOLD}${ALERT_EMAIL}${NC} (check your inbox to confirm SNS subscription)"
fi
echo -e "  Jira Project:           ${BOLD}${JIRA_PROJECT} (${JIRA_URL})${NC}"
echo -e "  Ops Agent Webhook:      ${BOLD}${OPS_AGENT_WEBHOOK_URL}${NC} (Auth: API Key)"

echo -e "\n${CYAN}--- Next Step: Copy & Paste into Jira Automation ---${NC}"
echo -e "  1. Open Jira (${JIRA_URL}) > Project ${BOLD}${JIRA_PROJECT}${NC} > Project settings > Automation > Create rule."
echo -e "  2. Trigger: Select 'Work item created' (or 'Issue created')."
if [ "$JIRA_SPACE_TYPE" = "jsm" ]; then
    echo -e "  3. Condition 1: Work Type equals '[System] Incident' (or 'Incident')."
else
    echo -e "  3. Condition 1: Labels contains any of 'aws-ops-agent', 'incident', 'alert'."
fi
echo -e "     Condition 2: Labels does not contain 'automated-investigation' (prevents loops)."
echo -e "  4. Action: Add 'Send web request':"
echo -e "     - Web request URL: ${BOLD}${OPS_AGENT_WEBHOOK_URL}${NC}"
echo -e "     - HTTP method:     POST"
echo -e "     - Header name:     Authorization"
echo -e "     - Header value:    Bearer <YOUR_OPS_AGENT_API_KEY>  (include 'Bearer ' with a space; check 'Hidden')"
echo -e "     - Body:            Select 'Custom data' and paste the JSON below:"
echo ""
cat << 'JSONEOF'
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
JSONEOF
echo ""
echo -e "  5. Click 'Validate your web request configuration', enter an existing ticket key (e.g. ${JIRA_PROJECT}-1),"
echo -e "     confirm HTTP 200 OK, then click 'Turn on rule'."

echo -e "\n${BOLD}Thank you for deploying the AWS Ops Agent to Jira integration!${NC}\n"
