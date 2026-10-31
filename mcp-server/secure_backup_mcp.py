#!/usr/bin/env python3
"""
Secure Google Drive Backup — Model Context Protocol (MCP) Server
================================================================
Zero-dependency stdio MCP server allowing AI coding agents (Antigravity,
Claude Code, Cursor, Cline, Codex) to manage encrypted rclone backups,
check mount status, upload specific files/folders to their exact remote path,
list encrypted cloud directories, and restore files safely — WITHOUT ever
exposing rclone.conf secrets, OAuth tokens, or encryption passwords.
"""

import json
import os
import subprocess
import sys
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
BACKUP_SCRIPT = REPO_DIR / "backup-complete-pc.sh"
MOUNT_SCRIPT = Path.home() / ".local" / "bin" / "secure-backup-mount"
UNMOUNT_SCRIPT = Path.home() / ".local" / "bin" / "secure-backup-unmount"
REMOTE = os.environ.get("SECURE_BACKUP_REMOTE", "securebackup:")
GDRIVE_REMOTE = os.environ.get("SECURE_BACKUP_GDRIVE_REMOTE", "gdrive:")


def run_cmd(cmd: list[str], timeout: int = 120) -> dict:
    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return {
            "exit_code": proc.returncode,
            "stdout": proc.stdout.strip(),
            "stderr": proc.stderr.strip(),
        }
    except subprocess.TimeoutExpired:
        return {"exit_code": 124, "stdout": "", "stderr": f"Command timed out after {timeout}s"}
    except Exception as exc:
        return {"exit_code": 1, "stdout": "", "stderr": str(exc)}


TOOLS = [
    {
        "name": "backup_status",
        "description": (
            "Check the current status of the Secure Google Drive Backup system, "
            "including whether ~/SecureBackup is mounted (Read/Write auto-upload), "
            "active rclone processes, Google Drive storage quota, and top-level encrypted directories."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {},
            "required": [],
        },
    },
    {
        "name": "backup_upload_path",
        "description": (
            "Encrypt and upload one or more local files or directories into their EXACT "
            "matching remote folder on the encrypted Google Drive remote (securebackup:)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "paths": {
                    "type": "array",
                    "items": {"type": "string"},
                    "description": "List of local file or directory paths to encrypt and upload.",
                },
                "dry_run": {
                    "type": "boolean",
                    "description": "If true, preview the upload without transferring data.",
                    "default": False,
                },
            },
            "required": ["paths"],
        },
    },
    {
        "name": "backup_mount_control",
        "description": (
            "Mount or unmount ~/SecureBackup with Read/Write auto-upload (via systemd user service / FUSE3)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "action": {
                    "type": "string",
                    "enum": ["mount", "unmount", "status"],
                    "description": "Action to perform on ~/SecureBackup.",
                }
            },
            "required": ["action"],
        },
    },
    {
        "name": "backup_list_remote",
        "description": (
            "List decrypted directory or file names inside a path on the encrypted remote (securebackup:)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "remote_subpath": {
                    "type": "string",
                    "description": "Relative path inside securebackup: (e.g. '', 'Ubuntu/Documents', 'Windows-D/STUDY').",
                    "default": "",
                },
                "dirs_only": {
                    "type": "boolean",
                    "description": "If true, list only directories (rclone lsd). Otherwise list files/dirs (rclone lsf).",
                    "default": False,
                },
            },
            "required": [],
        },
    },
    {
        "name": "backup_restore_path",
        "description": (
            "Restore and decrypt a file or folder from securebackup:<remote_subpath> to a local destination path."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "remote_subpath": {
                    "type": "string",
                    "description": "Path inside securebackup: to restore (e.g. 'Ubuntu/Documents/report.pdf').",
                },
                "local_destination": {
                    "type": "string",
                    "description": "Local destination path where the decrypted data should be written.",
                },
            },
            "required": ["remote_subpath", "local_destination"],
        },
    },
]


def handle_tool_call(name: str, arguments: dict) -> str:
    if name == "backup_status":
        res = run_cmd([str(BACKUP_SCRIPT), "--status"], timeout=60)
        return json.dumps(res, indent=2)

    if name == "backup_upload_path":
        paths = arguments.get("paths", [])
        dry_run = bool(arguments.get("dry_run", False))
        if not paths:
            return json.dumps({"error": "No paths provided."})
        cmd = [str(BACKUP_SCRIPT)]
        if dry_run:
            cmd.append("--dry-run")
        cmd.extend(paths)
        res = run_cmd(cmd, timeout=600)
        return json.dumps(res, indent=2)

    if name == "backup_mount_control":
        action = arguments.get("action", "status")
        if action == "mount":
            res = run_cmd([str(MOUNT_SCRIPT)], timeout=30)
        elif action == "unmount":
            res = run_cmd([str(UNMOUNT_SCRIPT)], timeout=30)
        else:
            res = run_cmd(["mountpoint", str(Path.home() / "SecureBackup")], timeout=10)
        return json.dumps(res, indent=2)

    if name == "backup_list_remote":
        sub = arguments.get("remote_subpath", "").lstrip("/")
        dirs_only = bool(arguments.get("dirs_only", False))
        subcmd = "lsd" if dirs_only else "lsf"
        res = run_cmd(["rclone", subcmd, f"{REMOTE}{sub}"], timeout=60)
        return json.dumps(res, indent=2)

    if name == "backup_restore_path":
        sub = arguments.get("remote_subpath", "").lstrip("/")
        dest = arguments.get("local_destination", "")
        if not sub or not dest:
            return json.dumps({"error": "Both remote_subpath and local_destination are required."})
        res = run_cmd(
            ["rclone", "copy", f"{REMOTE}{sub}", dest, "--drive-chunk-size", "64M", "--retries", "5"],
            timeout=600,
        )
        return json.dumps(res, indent=2)

    raise ValueError(f"Unknown tool: {name}")


def main() -> None:
    for raw_line in sys.stdin:
        line = raw_line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            continue

        msg_id = msg.get("id")
        method = msg.get("method", "")
        params = msg.get("params") or {}

        if method == "initialize":
            resp = {
                "jsonrpc": "2.0",
                "id": msg_id,
                "result": {
                    "protocolVersion": "2024-11-05",
                    "capabilities": {"tools": {}},
                    "serverInfo": {
                        "name": "secure-gdrive-backup-mcp",
                        "version": "1.0.0",
                    },
                },
            }
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()
        elif method == "tools/list":
            resp = {
                "jsonrpc": "2.0",
                "id": msg_id,
                "result": {"tools": TOOLS},
            }
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()
        elif method == "tools/call":
            tool_name = params.get("name", "")
            tool_args = params.get("arguments") or {}
            try:
                output_text = handle_tool_call(tool_name, tool_args)
                result = {"content": [{"type": "text", "text": output_text}], "isError": False}
            except Exception as exc:
                result = {"content": [{"type": "text", "text": str(exc)}], "isError": True}
            resp = {"jsonrpc": "2.0", "id": msg_id, "result": result}
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()
        elif msg_id is not None:
            resp = {"jsonrpc": "2.0", "id": msg_id, "result": {}}
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
