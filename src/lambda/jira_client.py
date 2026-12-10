"""
Jira Cloud REST API v3 Client
Zero-dependency client using Python standard library (urllib.request)
Designed for AWS Lambda runtime without external pip packaging requirements.
"""

import os
import json
import time
import random
import base64
import logging
import urllib.request
import urllib.error
from typing import Dict, Any, Optional, List

logger = logging.getLogger()
logger.setLevel(os.environ.get("LOG_LEVEL", "INFO").upper())

RETRYABLE_HTTP_STATUS_CODES = {429, 502, 503, 504}
MAX_RETRY_AFTER_SECONDS = 15.0


class JiraClientError(Exception):
    """Custom exception for Jira API client errors."""
    def __init__(self, message: str, status_code: Optional[int] = None, response_body: Optional[str] = None):
        super().__init__(message)
        self.status_code = status_code
        self.response_body = response_body


class JiraClient:
    """Client for interacting with Atlassian Jira Cloud REST API v3."""

    def __init__(
        self,
        base_url: str,
        user_email: str,
        api_token: str,
        default_project_key: str = "KAN",
        default_issue_type: str = "Task",
        space_type: str = "kanban",
        max_retries: int = 3,
        base_backoff_seconds: float = 0.5,
        max_backoff_seconds: float = 8.0
    ):
        self.base_url = base_url.rstrip("/")
        self.user_email = user_email.strip()
        self.api_token = api_token.strip()
        self.default_project_key = default_project_key
        self.default_issue_type = default_issue_type
        self.space_type = (space_type or "kanban").strip().lower()
        self.is_jsm = self.space_type in ("jsm", "incident", "incident-management", "incident-response")
        self.max_retries = max(0, int(max_retries))
        self.base_backoff_seconds = max(0.1, float(base_backoff_seconds))
        self.max_backoff_seconds = max(self.base_backoff_seconds, float(max_backoff_seconds))

        # Base64 encode basic authentication
        credentials = f"{self.user_email}:{self.api_token}"
        self.auth_header = f"Basic {base64.b64encode(credentials.encode('utf-8')).decode('utf-8')}"

    def _compute_retry_delay(self, attempt: int, retry_after_header: Optional[str] = None) -> float:
        """Compute bounded exponential backoff with full jitter, honoring Retry-After when present."""
        if retry_after_header:
            try:
                parsed = float(str(retry_after_header).strip())
                if parsed > 0:
                    return min(parsed, MAX_RETRY_AFTER_SECONDS)
            except (ValueError, TypeError):
                pass
        ceiling = min(self.max_backoff_seconds, self.base_backoff_seconds * (2 ** attempt))
        return random.uniform(0.1, ceiling)

    def _request(self, method: str, endpoint: str, payload: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
        """Execute an HTTP request against the Jira REST API with exponential backoff on transient errors."""
        url = f"{self.base_url}{endpoint}"
        headers = {
            "Authorization": self.auth_header,
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": "AWS-Ops-Agent-Integration/1.0"
        }

        data_bytes = None
        if payload is not None:
            data_bytes = json.dumps(payload).encode("utf-8")

        for attempt in range(self.max_retries + 1):
            req = urllib.request.Request(url, data=data_bytes, headers=headers, method=method)
            try:
                with urllib.request.urlopen(req, timeout=15) as resp:
                    body = resp.read().decode("utf-8")
                    if not body:
                        return {}
                    return json.loads(body)
            except urllib.error.HTTPError as e:
                err_body = e.read().decode("utf-8") if e.fp else ""
                if e.code in RETRYABLE_HTTP_STATUS_CODES and attempt < self.max_retries:
                    retry_after = e.headers.get("Retry-After") if e.headers else None
                    delay = self._compute_retry_delay(attempt, retry_after)
                    logger.warning(
                        f"Transient Jira API HTTP {e.code} on {method} {endpoint}; retrying in {delay:.2f}s "
                        f"(attempt {attempt + 1}/{self.max_retries}).",
                        extra={"fields": {"httpMethod": method, "endpoint": endpoint, "statusCode": e.code, "attempt": attempt + 1}}
                    )
                    time.sleep(delay)
                    continue
                logger.error(
                    f"Jira API HTTPError {e.code} on {method} {url}: {err_body}",
                    extra={"fields": {"httpMethod": method, "endpoint": endpoint, "statusCode": e.code}}
                )
                raise JiraClientError(f"Jira API Error [{e.code}]: {err_body}", status_code=e.code, response_body=err_body)
            except (urllib.error.URLError, TimeoutError) as e:
                reason = getattr(e, "reason", str(e))
                if attempt < self.max_retries:
                    delay = self._compute_retry_delay(attempt)
                    logger.warning(
                        f"Transient Jira API network error on {method} {endpoint}: {reason}; retrying in {delay:.2f}s "
                        f"(attempt {attempt + 1}/{self.max_retries}).",
                        extra={"fields": {"httpMethod": method, "endpoint": endpoint, "attempt": attempt + 1}}
                    )
                    time.sleep(delay)
                    continue
                logger.error(
                    f"Jira API URLError on {method} {url}: {reason}",
                    extra={"fields": {"httpMethod": method, "endpoint": endpoint}}
                )
                raise JiraClientError(f"Jira Network Error: {reason}")
            except Exception as e:
                logger.error(
                    f"Unexpected error calling Jira API {url}: {str(e)}",
                    extra={"fields": {"httpMethod": method, "endpoint": endpoint}}
                )
                raise JiraClientError(f"Unexpected Error: {str(e)}")

        raise JiraClientError(f"Jira API retries exhausted for {method} {endpoint}")

    def test_connection(self) -> Dict[str, Any]:
        """Test authentication and connectivity against Jira Cloud."""
        return self._request("GET", "/rest/api/3/myself")

    def get_project(self, project_key: Optional[str] = None) -> Dict[str, Any]:
        """Verify project existence and fetch project metadata."""
        key = project_key or self.default_project_key
        return self._request("GET", f"/rest/api/3/project/{key}")

    def get_issue(self, issue_key: str) -> Optional[Dict[str, Any]]:
        """Fetch an existing Jira issue by key to verify it exists. Returns None if not found."""
        try:
            return self._request("GET", f"/rest/api/3/issue/{issue_key}?fields=summary,status,labels")
        except JiraClientError as e:
            if e.status_code == 404:
                return None
            logger.warning(f"Could not fetch Jira issue '{issue_key}': {e}")
            return None
        except Exception as e:
            logger.warning(f"Unexpected error fetching Jira issue '{issue_key}': {e}")
            return None

    def get_valid_issue_types(self, project_key: str) -> List[str]:
        """Fetch list of valid standard (non-subtask) issue types for a project."""
        try:
            proj = self.get_project(project_key)
            issue_types = proj.get("issueTypes", [])
            valid = [it.get("name") for it in issue_types if not it.get("subtask", False)]
            return [v for v in valid if v] or ["Task"]
        except Exception as e:
            logger.warning(f"Could not fetch issue types for project {project_key}: {e}")
            return ["Task", "Bug"]

    def resolve_issue_type(self, project_key: str, requested_type: str) -> str:
        """
        Resolve the requested issue type against the project's active types.
        Supports Jira Service Management (JSM) Incident response names such as
        '[System] Incident' as well as standard 'Incident', 'Task', and 'Bug'.
        """
        valid_types = self.get_valid_issue_types(project_key)
        if not valid_types:
            return requested_type

        # 1. Exact match
        if requested_type in valid_types:
            return requested_type

        req_lower = requested_type.strip().lower()

        # 2. Case-insensitive exact match
        for vt in valid_types:
            if vt.lower() == req_lower:
                return vt

        # 3. JSM '[System] Incident' / Incident-family match (e.g. 'Incident' -> '[System] Incident')
        if "incident" in req_lower:
            for vt in valid_types:
                if vt.lower() == "[system] incident":
                    logger.info(f"Resolved JSM issue type '{requested_type}' -> '{vt}' in project '{project_key}'.")
                    return vt
            for vt in valid_types:
                if "incident" in vt.lower():
                    logger.info(f"Resolved JSM issue type '{requested_type}' -> '{vt}' in project '{project_key}'.")
                    return vt

        # 4. Partial match for any other '[System] ...' JSM type
        for vt in valid_types:
            if req_lower in vt.lower():
                logger.info(f"Resolved issue type '{requested_type}' -> '{vt}' in project '{project_key}'.")
                return vt

        # 5. Fallback priority based on configured space type (JSM vs Kanban)
        fallback_order = (
            ("[System] Incident", "Incident", "Task", "Bug")
            if self.is_jsm
            else ("Task", "Bug", "[System] Incident", "Incident")
        )
        for fallback_name in fallback_order:
            for vt in valid_types:
                if vt.lower() == fallback_name.lower():
                    logger.warning(
                        f"Issue type '{requested_type}' not found in project '{project_key}' (available: {valid_types}). "
                        f"Auto-selected '{vt}'."
                    )
                    return vt

        logger.warning(
            f"Issue type '{requested_type}' not found in project '{project_key}' (available: {valid_types}). "
            f"Auto-selected '{valid_types[0]}'."
        )
        return valid_types[0]

    def create_issue(
        self,
        summary: str,
        description_adf: Dict[str, Any],
        project_key: Optional[str] = None,
        issue_type: Optional[str] = None,
        labels: Optional[List[str]] = None,
        priority: Optional[str] = None,
        extra_fields: Optional[Dict[str, Any]] = None
    ) -> Dict[str, Any]:
        """
        Create a new Jira issue using REST API v3 and Atlassian Document Format (ADF).
        Tailored for Jira Service Management (JSM) Incident response ('[System] Incident' / 'Incident')
        with graceful fallback for project screen fields.
        """
        project = project_key or self.default_project_key
        requested_type = issue_type or self.default_issue_type
        itype = self.resolve_issue_type(project, requested_type)

        issue_labels = labels or ["aws-ops-agent", "automated-investigation"]

        fields: Dict[str, Any] = {
            "project": {"key": project},
            "summary": summary[:255],  # Jira max summary length
            "description": description_adf,
            "issuetype": {"name": itype},
            "labels": issue_labels
        }

        if priority:
            fields["priority"] = {"name": priority}

        if extra_fields:
            fields.update(extra_fields)

        payload = {"fields": fields}
        logger.info(f"Creating Jira issue in project {project} with type {itype}...")
        try:
            resp = self._request("POST", "/rest/api/3/issue", payload)
            logger.info(f"Created Jira issue: {resp.get('key')} (id: {resp.get('id')})")
            return resp
        except JiraClientError as e:
            # If priority field is not on the creation screen (common in team-managed projects), retry without it
            if priority and "priority" in (e.response_body or "").lower():
                logger.warning(f"Priority field '{priority}' rejected by Jira. Retrying issue creation without priority...")
                fields.pop("priority", None)
                payload = {"fields": fields}
                return self._request("POST", "/rest/api/3/issue", payload)
            raise

    def add_comment(self, issue_key: str, comment_adf: Dict[str, Any], internal: Optional[bool] = None) -> Dict[str, Any]:
        """
        Add a comment with Atlassian Document Format (ADF) to an existing Jira issue.
        When internal is None, defaults to True for Jira Service Management (JSM) spaces
        (attaching 'sd.public.comment' so AWS details stay internal to responders) and
        False for standard Jira Software Kanban spaces.
        """
        use_internal = self.is_jsm if internal is None else internal
        payload: Dict[str, Any] = {"body": comment_adf}
        if use_internal:
            payload["properties"] = [
                {
                    "key": "sd.public.comment",
                    "value": {"internal": True}
                }
            ]
        logger.info(f"Adding {'internal ' if use_internal else ''}comment to Jira issue {issue_key}...")
        try:
            return self._request("POST", f"/rest/api/3/issue/{issue_key}/comment", payload)
        except JiraClientError as e:
            # Fallback cleanly if a non-JSM project rejects the sd.public.comment property
            if use_internal and e.status_code == 400 and "properties" in (e.response_body or "").lower():
                logger.warning(f"Retrying comment on {issue_key} without JSM internal property...")
                return self._request("POST", f"/rest/api/3/issue/{issue_key}/comment", {"body": comment_adf})
            raise

    def update_issue_labels(self, issue_key: str, add_labels: List[str]) -> Dict[str, Any]:
        """Add labels to an existing Jira issue."""
        payload = {
            "update": {
                "labels": [{"add": label} for label in add_labels]
            }
        }
        return self._request("PUT", f"/rest/api/3/issue/{issue_key}", payload)

    def transition_issue(self, issue_key: str, transition_name: str) -> bool:
        """Find and execute a workflow transition by name (e.g., 'Investigating', 'Work in progress', 'In Progress')."""
        return self.transition_issue_any(issue_key, [transition_name])

    def transition_issue_any(self, issue_key: str, transition_names: List[str]) -> bool:
        """
        Execute the first matching workflow transition from an ordered list of preferred names.
        Supports Jira Service Management Incident response transitions ('Investigating',
        'Work in progress', 'Under Review') as well as standard Jira transitions ('In Progress').
        """
        try:
            transitions_data = self._request("GET", f"/rest/api/3/issue/{issue_key}/transitions")
            transitions = transitions_data.get("transitions", [])
            by_lower = {t.get("name", "").lower(): t for t in transitions if t.get("name")}
            by_target_status = {
                (t.get("to") or {}).get("name", "").lower(): t
                for t in transitions
                if (t.get("to") or {}).get("name")
            }

            for desired in transition_names:
                key = desired.lower()
                match = by_lower.get(key) or by_target_status.get(key)
                if match:
                    tid = match.get("id")
                    tname = match.get("name")
                    self._request("POST", f"/rest/api/3/issue/{issue_key}/transitions", {"transition": {"id": tid}})
                    logger.info(f"Transitioned issue {issue_key} via '{tname}' (id: {tid})")
                    return True

            logger.info(f"No matching transition from {transition_names} available for issue {issue_key}")
            return False
        except Exception as e:
            logger.warning(f"Failed to transition issue {issue_key}: {str(e)}")
            return False


class ADFBuilder:
    """Helper to generate Jira Cloud REST API v3 Atlassian Document Format (ADF) structures."""

    @staticmethod
    def create_doc() -> Dict[str, Any]:
        return {
            "version": 1,
            "type": "doc",
            "content": []
        }

    @staticmethod
    def paragraph(text: str, bold: bool = False, italic: bool = False) -> Dict[str, Any]:
        marks = []
        if bold:
            marks.append({"type": "strong"})
        if italic:
            marks.append({"type": "em"})

        node = {
            "type": "paragraph",
            "content": [
                {
                    "type": "text",
                    "text": text,
                    "marks": marks
                }
            ]
        }
        if not marks:
            node["content"][0].pop("marks", None)
        return node

    @staticmethod
    def heading(text: str, level: int = 2) -> Dict[str, Any]:
        return {
            "type": "heading",
            "attrs": {"level": max(1, min(level, 6))},
            "content": [{"type": "text", "text": text}]
        }

    @staticmethod
    def panel(text: str, panel_type: str = "info") -> Dict[str, Any]:
        """panel_type can be: info, note, success, warning, error"""
        return {
            "type": "panel",
            "attrs": {"panelType": panel_type},
            "content": [
                {
                    "type": "paragraph",
                    "content": [{"type": "text", "text": text}]
                }
            ]
        }

    @staticmethod
    def code_block(code: str, language: str = "json") -> Dict[str, Any]:
        return {
            "type": "codeBlock",
            "attrs": {"language": language},
            "content": [{"type": "text", "text": code}]
        }

    @staticmethod
    def bullet_list(items: List[str]) -> Dict[str, Any]:
        list_items = []
        for item in items:
            list_items.append({
                "type": "listItem",
                "content": [
                    {
                        "type": "paragraph",
                        "content": [{"type": "text", "text": item}]
                    }
                ]
            })
        return {
            "type": "bulletList",
            "content": list_items
        }

    @staticmethod
    def link_paragraph(prefix_text: str, link_text: str, href: str) -> Dict[str, Any]:
        return {
            "type": "paragraph",
            "content": [
                {"type": "text", "text": prefix_text + " "},
                {
                    "type": "text",
                    "text": link_text,
                    "marks": [
                        {
                            "type": "link",
                            "attrs": {"href": href}
                        }
                    ]
                }
            ]
        }
