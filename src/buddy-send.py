#!/usr/bin/env python3
"""IPC helper: inject 'mode' into payload and talk to Buddy Notch socket."""
import json, os, socket, sys

SOCK = os.environ.get("BUDDY_SOCK", os.path.join(os.path.dirname(os.path.abspath(__file__)), "run", "buddy-notch.sock"))
mode = sys.argv[1] if len(sys.argv) > 1 else "show"

try:
    raw = sys.stdin.buffer.read()
    try:
        payload = json.loads(raw)
    except Exception:
        payload = {}
    payload["mode"] = mode
    # Cursor hooks: conversation_id / workspace_roots instead of session_id / cwd.
    if "session_id" not in payload and payload.get("conversation_id"):
        payload["session_id"] = payload["conversation_id"]
    if not payload.get("cwd") and payload.get("workspace_roots"):
        payload["cwd"] = payload["workspace_roots"][0]
    # Antigravity hooks: conversationId / workspacePaths.
    if "session_id" not in payload and payload.get("conversationId"):
        payload["session_id"] = payload["conversationId"]
    if not payload.get("cwd") and payload.get("workspacePaths"):
        payload["cwd"] = payload["workspacePaths"][0]
    if mode == "ask" and len(sys.argv) > 2:
        payload["agent"] = sys.argv[2]          # ask claude
    if mode == "status":
        # status <agent> <state>   e.g. status claude working
        payload["agent"] = sys.argv[2] if len(sys.argv) > 2 else "agent"
        payload["state"] = sys.argv[3] if len(sys.argv) > 3 else "working"
        if len(sys.argv) > 4:
            payload["event"] = sys.argv[4]      # e.g. "tool" (counts tool calls)
    data = json.dumps(payload).encode()

    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(SOCK)
    s.sendall(data)

    if mode == "ask":
        s.shutdown(socket.SHUT_WR)
        response = b""
        while True:
            chunk = s.recv(4096)
            if not chunk:
                break
            response += chunk
        if response and payload.get("agent") == "claude-question":
            # Claude Code PreToolUse hook output for AskUserQuestion: allow + answers.
            answers = json.loads(response).get("answers", {})
            tool_input = dict(payload.get("tool_input") or {})
            tool_input["answers"] = answers
            response = json.dumps({"hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "allow",
                "permissionDecisionReason": "Répondu depuis l'encoche",
                "updatedInput": tool_input}}, ensure_ascii=False).encode()
        elif response and payload.get("agent") == "claude":
            # Claude Code PermissionRequest hook output.
            decision = json.loads(response)
            response = json.dumps({"hookSpecificOutput": {
                "hookEventName": "PermissionRequest", "decision": decision}}).encode()
        sys.stdout.buffer.write(response)

    s.close()
except Exception:
    pass
