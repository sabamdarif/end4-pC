#!/usr/bin/env python3
"""Clean-room helper for polling and managing GitHub unread notifications."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request


DEFAULT_API_BASE = "https://api.github.com"
API_VERSION = "2022-11-28"
USER_AGENT = "end4-pC-shell"
AVATAR_TTL_SECONDS = 86400
MAX_AVATAR_BYTES = 2 * 1024 * 1024
THREAD_ID_RE = re.compile(r"^[A-Za-z0-9_-]+$")
REPO_FULL_NAME_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
SUBJECT_PATH_RE = re.compile(
    r"^/repos/([^/]+)/([^/]+)/(pulls|issues|commits|discussions|releases)/([^/?#]+)$"
)
CHECK_SUITE_PATH_RE = re.compile(r"^/repos/([^/]+)/([^/]+)/check-suites/(\d+)$")
WORKFLOW_RUN_PATH_RE = re.compile(r"^/repos/([^/]+)/([^/]+)/actions/runs/(\d+)$")


def read_stdin_payload() -> dict:
    raw = sys.stdin.read().strip()
    if not raw:
        return {}
    data = json.loads(raw)
    if not isinstance(data, dict):
        raise ValueError("Input payload must be a JSON object")
    return data


def read_gh_cli_token() -> str:
    try:
        proc = subprocess.run(
            ["gh", "auth", "token"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    if proc.returncode != 0:
        return ""
    return proc.stdout.strip()


def resolve_token(payload: dict) -> tuple[str, str]:
    auth_source = str(payload.get("authSource") or "auto").strip().lower()
    keyring_token = str(payload.get("token") or "").strip()

    if auth_source == "keyring":
        return (keyring_token, "keyring" if keyring_token else "")
    if auth_source == "gh":
        gh_token = read_gh_cli_token()
        return (gh_token, "gh" if gh_token else "")

    if keyring_token:
        return (keyring_token, "keyring")
    gh_token = read_gh_cli_token()
    return (gh_token, "gh" if gh_token else "")


def validate_api_base(api_base: str) -> str:
    base = (api_base or DEFAULT_API_BASE).strip().rstrip("/")
    parsed = urllib.parse.urlparse(base)
    if parsed.scheme == "https" and parsed.netloc:
        return base
    if parsed.scheme == "http" and parsed.hostname in ("127.0.0.1", "localhost", "::1"):
        return base
    raise ValueError("Unsupported GitHub API base URL")


def parse_int_header(headers, name: str) -> int | None:
    value = headers.get(name)
    if value is None:
        return None
    try:
        return int(str(value).strip())
    except ValueError:
        return None


def compute_retry_after(headers) -> int:
    retry_after = parse_int_header(headers, "Retry-After")
    if retry_after is not None and retry_after > 0:
        return retry_after
    reset_ts = parse_int_header(headers, "X-RateLimit-Reset")
    if reset_ts is not None:
        return max(60, reset_ts - int(time.time()))
    return 120


def api_request(
    url: str,
    token: str,
    method: str = "GET",
    extra_headers: dict | None = None,
    timeout: int = 15,
) -> tuple[int, dict, bytes]:
    headers = {
        "Accept": "application/vnd.github+json",
        "Authorization": f"Bearer {token}",
        "X-GitHub-Api-Version": API_VERSION,
        "User-Agent": USER_AGENT,
    }
    if extra_headers:
        headers.update(extra_headers)
    req = urllib.request.Request(url, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, dict(resp.headers.items()), resp.read()
    except urllib.error.HTTPError as exc:
        body = b""
        try:
            body = exc.read()
        except OSError:
            pass
        return exc.code, dict(exc.headers.items()) if exc.headers else {}, body


def headers_ci(headers: dict) -> dict:
    return {str(k).lower(): str(v) for k, v in headers.items()}


def error_response(
    status: int,
    headers: dict,
    body: bytes,
    resolved_source: str,
) -> dict:
    h = headers_ci(headers)
    api_msg = ""
    if body:
        try:
            parsed = json.loads(body.decode("utf-8", errors="replace"))
            if isinstance(parsed, dict):
                api_msg = str(parsed.get("message") or "")
        except json.JSONDecodeError:
            pass

    if status == 401:
        return {
            "ok": False,
            "errorCode": "unauthorized",
            "status": status,
            "resolvedAuthSource": resolved_source,
            "error": api_msg or "GitHub token is invalid or expired.",
        }

    remaining = h.get("x-ratelimit-remaining")
    if status == 429 or (status == 403 and (remaining == "0" or "retry-after" in h)):
        return {
            "ok": False,
            "errorCode": "rate_limited",
            "status": status,
            "resolvedAuthSource": resolved_source,
            "retryAfterSec": compute_retry_after(headers),
            "error": api_msg or "GitHub API rate limit reached.",
        }

    if status == 403:
        return {
            "ok": False,
            "errorCode": "forbidden",
            "status": status,
            "resolvedAuthSource": resolved_source,
            "error": api_msg or "Token lacks the 'notifications' scope.",
        }

    return {
        "ok": False,
        "errorCode": "http_error",
        "status": status,
        "resolvedAuthSource": resolved_source,
        "error": api_msg or f"GitHub API returned HTTP {status}.",
    }


def map_subject_to_html_url(
    subject_url: str,
    subject_type: str,
    repo_html_url: str,
) -> str:
    if subject_url:
        parsed = urllib.parse.urlparse(subject_url)
        match = SUBJECT_PATH_RE.match(parsed.path)
        if match:
            owner, repo, kind, ident = match.groups()
            web_base = f"https://github.com/{owner}/{repo}"
            if kind == "pulls":
                return f"{web_base}/pull/{ident}"
            if kind == "issues":
                return f"{web_base}/issues/{ident}"
            if kind == "commits":
                return f"{web_base}/commit/{ident}"
            if kind == "discussions":
                return f"{web_base}/discussions/{ident}"
            if kind == "releases":
                return f"{web_base}/releases"
        run_match = WORKFLOW_RUN_PATH_RE.match(parsed.path)
        if run_match:
            owner, repo, run_id = run_match.groups()
            return f"https://github.com/{owner}/{repo}/actions/runs/{run_id}"

    base = (repo_html_url or "").rstrip("/")
    if base:
        if subject_type == "CheckSuite":
            return f"{base}/actions"
        if subject_type == "RepositoryVulnerabilityAlert":
            return f"{base}/security/dependabot"
        if subject_type == "RepositoryInvitation":
            return f"{base}/invitations"
        if subject_type == "Release":
            return f"{base}/releases"
        return base

    return "https://github.com/notifications"


def cache_avatar(cache_dir: str, owner_login: str, avatar_url: str, api_base: str) -> str:
    if not cache_dir or not avatar_url:
        return ""
    parsed = urllib.parse.urlparse(avatar_url)
    api_host = urllib.parse.urlparse(api_base).hostname
    allowed_hosts = {"avatars.githubusercontent.com", "github.com"}
    if api_host in ("127.0.0.1", "localhost", "::1") and parsed.hostname == api_host:
        allowed_hosts.add(api_host)
    if parsed.scheme not in ("https", "http") or parsed.hostname not in allowed_hosts:
        return ""
    if parsed.scheme == "http" and parsed.hostname not in ("127.0.0.1", "localhost", "::1"):
        return ""

    avatars_dir = Path(cache_dir) / "avatars"
    try:
        avatars_dir.mkdir(parents=True, exist_ok=True)
    except OSError:
        return ""

    safe_owner = re.sub(r"[^A-Za-z0-9_.-]", "_", owner_login or "")
    if not safe_owner:
        safe_owner = hashlib.sha256(avatar_url.encode("utf-8")).hexdigest()[:16]
    target = avatars_dir / f"{safe_owner}.png"

    try:
        if target.exists() and (time.time() - target.stat().st_mtime) < AVATAR_TTL_SECONDS:
            return target.as_uri()
    except OSError:
        pass

    try:
        req = urllib.request.Request(avatar_url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=8) as resp:
            if resp.status != 200:
                return target.as_uri() if target.exists() else ""
            data = resp.read(MAX_AVATAR_BYTES + 1)
            if not data or len(data) > MAX_AVATAR_BYTES:
                return target.as_uri() if target.exists() else ""
        fd, tmp_path = tempfile.mkstemp(prefix=".avatar-", dir=str(avatars_dir))
        try:
            with os.fdopen(fd, "wb") as handle:
                handle.write(data)
            os.replace(tmp_path, target)
        finally:
            if os.path.exists(tmp_path):
                os.unlink(tmp_path)
        return target.as_uri()
    except (OSError, urllib.error.URLError):
        return target.as_uri() if target.exists() else ""


def action_poll(api_base: str, payload: dict) -> dict:
    token, source = resolve_token(payload)
    if not token:
        return {
            "ok": False,
            "errorCode": "no_token",
            "resolvedAuthSource": "",
            "error": "No GitHub token configured.",
        }

    params = {"all": "false", "per_page": "50"}
    if payload.get("participating"):
        params["participating"] = "true"
    url = f"{api_base}/notifications?{urllib.parse.urlencode(params)}"

    extra = {}
    if_modified = str(payload.get("ifModifiedSince") or "").strip()
    if if_modified:
        extra["If-Modified-Since"] = if_modified

    try:
        status, headers, body = api_request(url, token, method="GET", extra_headers=extra)
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        return {
            "ok": False,
            "errorCode": "network",
            "resolvedAuthSource": source,
            "error": f"Network error: {exc}",
        }

    h = headers_ci(headers)
    poll_interval = max(60, parse_int_header(headers, "X-Poll-Interval") or 60)
    rate_remaining = parse_int_header(headers, "X-RateLimit-Remaining")

    if status == 304:
        return {
            "ok": True,
            "notModified": True,
            "resolvedAuthSource": source,
            "pollInterval": poll_interval,
            "lastModified": if_modified,
            "rateLimitRemaining": rate_remaining,
        }

    if status != 200:
        return error_response(status, headers, body, source)

    try:
        items = json.loads(body.decode("utf-8"))
        if not isinstance(items, list):
            raise ValueError("Expected list response")
    except (UnicodeDecodeError, json.JSONDecodeError, ValueError) as exc:
        return {
            "ok": False,
            "errorCode": "parse_error",
            "resolvedAuthSource": source,
            "error": f"Invalid GitHub response: {exc}",
        }

    cache_dir = str(payload.get("cacheDir") or "").strip()
    avatar_cache: dict[str, str] = {}
    threads = []

    for item in items:
        if not isinstance(item, dict):
            continue
        thread_id = str(item.get("id") or "")
        if not thread_id:
            continue
        subject = item.get("subject") if isinstance(item.get("subject"), dict) else {}
        repo = item.get("repository") if isinstance(item.get("repository"), dict) else {}
        owner = repo.get("owner") if isinstance(repo.get("owner"), dict) else {}

        subject_url = str(subject.get("url") or "")
        latest_comment_url = str(subject.get("latest_comment_url") or "")
        subject_type = str(subject.get("type") or "")
        repo_html_url = str(repo.get("html_url") or "")
        owner_login = str(owner.get("login") or "")
        avatar_url = str(owner.get("avatar_url") or "")

        avatar_path = ""
        if cache_dir and avatar_url:
            cache_key = owner_login or avatar_url
            if cache_key not in avatar_cache:
                avatar_cache[cache_key] = cache_avatar(cache_dir, owner_login, avatar_url, api_base)
            avatar_path = avatar_cache[cache_key]

        threads.append({
            "id": thread_id,
            "unread": bool(item.get("unread", True)),
            "reason": str(item.get("reason") or "subscribed"),
            "updatedAt": str(item.get("updated_at") or ""),
            "subjectTitle": str(subject.get("title") or "GitHub notification"),
            "subjectType": subject_type,
            "subjectUrl": subject_url,
            "latestCommentUrl": latest_comment_url,
            "repoFullName": str(repo.get("full_name") or ""),
            "repoHtmlUrl": repo_html_url,
            "repoPrivate": bool(repo.get("private", False)),
            "htmlUrl": map_subject_to_html_url(subject_url, subject_type, repo_html_url),
            "avatarPath": avatar_path,
        })

    return {
        "ok": True,
        "notModified": False,
        "resolvedAuthSource": source,
        "pollInterval": poll_interval,
        "lastModified": h.get("last-modified", ""),
        "rateLimitRemaining": rate_remaining,
        "threads": threads,
    }


def validate_thread_id(thread_id: str) -> str:
    tid = (thread_id or "").strip()
    if not THREAD_ID_RE.match(tid):
        raise ValueError("Invalid thread ID")
    return tid


def action_thread_mutation(api_base: str, payload: dict, method: str) -> dict:
    token, source = resolve_token(payload)
    if not token:
        return {
            "ok": False,
            "errorCode": "no_token",
            "resolvedAuthSource": "",
            "error": "No GitHub token configured.",
        }
    try:
        thread_id = validate_thread_id(str(payload.get("threadId") or ""))
    except ValueError as exc:
        return {"ok": False, "errorCode": "invalid_input", "error": str(exc)}

    url = f"{api_base}/notifications/threads/{thread_id}"
    try:
        status, headers, body = api_request(url, token, method=method)
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        return {
            "ok": False,
            "errorCode": "network",
            "resolvedAuthSource": source,
            "error": f"Network error: {exc}",
        }

    if status in (200, 204, 205):
        return {"ok": True, "threadId": thread_id, "status": status}
    return error_response(status, headers, body, source)


def is_allowed_api_url(url: str, api_base: str) -> bool:
    if not url:
        return False
    parsed = urllib.parse.urlparse(url)
    base_parsed = urllib.parse.urlparse(api_base)
    return parsed.scheme == base_parsed.scheme and parsed.netloc == base_parsed.netloc


def is_valid_http_url(url: str) -> bool:
    parsed = urllib.parse.urlparse((url or "").strip())
    return parsed.scheme in ("https", "http") and bool(parsed.netloc)


def parse_iso_ts(value: str) -> float | None:
    text = (value or "").strip()
    if not text:
        return None
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(text)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.timestamp()


def pick_best_workflow_run_url(
    runs: list,
    subject_title: str,
    updated_at: str,
    require_match: bool = True,
) -> str:
    if not isinstance(runs, list) or not runs:
        return ""

    title_lower = (subject_title or "").strip().lower()
    notif_ts = parse_iso_ts(updated_at)
    best_url = ""
    best_key = None

    for run in runs:
        if not isinstance(run, dict):
            continue
        html_url = str(run.get("html_url") or "").strip()
        if not is_valid_http_url(html_url):
            continue

        name = str(run.get("name") or "").strip().lower()
        branch = str(run.get("head_branch") or "").strip().lower()
        conclusion = str(run.get("conclusion") or "").strip().lower()
        run_ts = parse_iso_ts(str(run.get("updated_at") or run.get("created_at") or ""))

        score = 0
        if name and (title_lower.startswith(name) or name in title_lower):
            score += 100
        if branch and branch in title_lower:
            score += 30
        if (
            ("failed" in title_lower and conclusion == "failure")
            or (("cancelled" in title_lower or "canceled" in title_lower) and conclusion == "cancelled")
            or (("succeeded" in title_lower or "passed" in title_lower) and conclusion == "success")
        ):
            score += 20

        time_diff = abs(run_ts - notif_ts) if (run_ts is not None and notif_ts is not None) else 1e9
        if time_diff <= 15:
            score += 50
        elif time_diff <= 60:
            score += 35
        elif time_diff <= 300:
            score += 15

        if require_match and score == 0:
            continue

        rank = (score, -time_diff)
        if best_key is None or rank > best_key:
            best_key = rank
            best_url = html_url

    return best_url


def resolve_check_suite_url(
    api_base: str,
    token: str,
    subject_url: str,
    repo_full_name: str,
    subject_title: str,
    updated_at: str,
) -> str:
    if subject_url:
        suite_match = CHECK_SUITE_PATH_RE.match(urllib.parse.urlparse(subject_url).path)
        if suite_match:
            owner, repo, suite_id = suite_match.groups()
            runs_url = f"{api_base}/repos/{owner}/{repo}/actions/runs?check_suite_id={suite_id}"
            try:
                status, _headers, body = api_request(runs_url, token, method="GET", timeout=8)
                if status == 200 and body:
                    data = json.loads(body.decode("utf-8"))
                    runs = data.get("workflow_runs") if isinstance(data, dict) else []
                    matched = pick_best_workflow_run_url(runs, subject_title, updated_at, require_match=False)
                    if matched:
                        return matched
            except (urllib.error.URLError, TimeoutError, OSError, UnicodeDecodeError, json.JSONDecodeError):
                pass

            checks_url = f"{api_base}/repos/{owner}/{repo}/check-suites/{suite_id}/check-runs"
            try:
                status, _headers, body = api_request(checks_url, token, method="GET", timeout=8)
                if status == 200 and body:
                    data = json.loads(body.decode("utf-8"))
                    checks = data.get("check_runs") if isinstance(data, dict) else []
                    for check in checks or []:
                        if isinstance(check, dict):
                            html_url = str(check.get("html_url") or "").strip()
                            if is_valid_http_url(html_url):
                                return html_url
            except (urllib.error.URLError, TimeoutError, OSError, UnicodeDecodeError, json.JSONDecodeError):
                pass

    if REPO_FULL_NAME_RE.match(repo_full_name or ""):
        runs_url = f"{api_base}/repos/{repo_full_name}/actions/runs?per_page=30"
        try:
            status, _headers, body = api_request(runs_url, token, method="GET", timeout=8)
            if status == 200 and body:
                data = json.loads(body.decode("utf-8"))
                runs = data.get("workflow_runs") if isinstance(data, dict) else []
                matched = pick_best_workflow_run_url(runs, subject_title, updated_at, require_match=True)
                if matched:
                    return matched
        except (urllib.error.URLError, TimeoutError, OSError, UnicodeDecodeError, json.JSONDecodeError):
            pass

    return ""


def action_resolve_url(api_base: str, payload: dict) -> dict:
    fallback = str(payload.get("fallbackUrl") or "https://github.com/notifications").strip()
    token, source = resolve_token(payload)
    subject_url = str(payload.get("subjectUrl") or "").strip()
    latest_comment_url = str(payload.get("latestCommentUrl") or "").strip()
    subject_type = str(payload.get("subjectType") or "").strip()
    repo_full_name = str(payload.get("repoFullName") or "").strip()
    subject_title = str(payload.get("subjectTitle") or "").strip()
    updated_at = str(payload.get("updatedAt") or "").strip()

    if not token:
        return {"ok": True, "url": fallback, "resolvedAuthSource": source}

    if subject_type in ("CheckSuite", "WorkflowRun"):
        suite_url = resolve_check_suite_url(
            api_base, token, subject_url, repo_full_name, subject_title, updated_at
        )
        if suite_url:
            return {"ok": True, "url": suite_url, "resolvedAuthSource": source}

    for candidate in (latest_comment_url, subject_url):
        if not is_allowed_api_url(candidate, api_base):
            continue
        try:
            status, _headers, body = api_request(candidate, token, method="GET", timeout=8)
        except (urllib.error.URLError, TimeoutError, OSError):
            continue
        if status == 200 and body:
            try:
                data = json.loads(body.decode("utf-8"))
                html_url = str(data.get("html_url") or "").strip() if isinstance(data, dict) else ""
                if is_valid_http_url(html_url):
                    return {"ok": True, "url": html_url, "resolvedAuthSource": source}
            except (UnicodeDecodeError, json.JSONDecodeError):
                pass

    return {"ok": True, "url": fallback, "resolvedAuthSource": source}


def action_verify(api_base: str, payload: dict) -> dict:
    token, source = resolve_token(payload)
    if not token:
        return {
            "ok": False,
            "errorCode": "no_token",
            "resolvedAuthSource": "",
            "error": "No GitHub token configured.",
        }

    try:
        user_status, user_headers, user_body = api_request(f"{api_base}/user", token, method="GET")
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        return {
            "ok": False,
            "errorCode": "network",
            "resolvedAuthSource": source,
            "error": f"Network error: {exc}",
        }

    if user_status != 200:
        return error_response(user_status, user_headers, user_body, source)

    username = ""
    try:
        user_data = json.loads(user_body.decode("utf-8"))
        if isinstance(user_data, dict):
            username = str(user_data.get("login") or "")
    except (UnicodeDecodeError, json.JSONDecodeError):
        pass

    try:
        notif_status, notif_headers, notif_body = api_request(
            f"{api_base}/notifications?all=false&per_page=1",
            token,
            method="GET",
        )
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        return {
            "ok": False,
            "errorCode": "network",
            "resolvedAuthSource": source,
            "username": username,
            "error": f"Network error: {exc}",
        }

    if notif_status not in (200, 304):
        res = error_response(notif_status, notif_headers, notif_body, source)
        res["username"] = username
        return res

    scopes_raw = headers_ci(notif_headers).get("x-oauth-scopes", "")
    scopes = [s.strip() for s in scopes_raw.split(",") if s.strip()]
    return {
        "ok": True,
        "resolvedAuthSource": source,
        "username": username,
        "scopes": scopes,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="GitHub notifications helper")
    parser.add_argument(
        "--action",
        required=True,
        choices=["poll", "mark-read", "mark-done", "resolve-url", "verify"],
    )
    parser.add_argument("--api-base", default=DEFAULT_API_BASE)
    args = parser.parse_args()

    try:
        api_base = validate_api_base(args.api_base)
        payload = read_stdin_payload()
    except (ValueError, json.JSONDecodeError) as exc:
        print(json.dumps({"ok": False, "errorCode": "invalid_input", "error": str(exc)}))
        return 0

    if args.action == "poll":
        result = action_poll(api_base, payload)
    elif args.action == "mark-read":
        result = action_thread_mutation(api_base, payload, "PATCH")
    elif args.action == "mark-done":
        result = action_thread_mutation(api_base, payload, "DELETE")
    elif args.action == "resolve-url":
        result = action_resolve_url(api_base, payload)
    else:
        result = action_verify(api_base, payload)

    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
