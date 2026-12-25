# Plan: answer Claude Code permission requests from the notch

## Scope

Claude Code (CLI, IDE, and the Code tab of the Claude desktop app: all read `~/.claude/settings.json`) asks for a permission → the island shows it with Autoriser / Refuser / Répondre dans le terminal, like Copilot.
Not possible: tool approvals in a plain Claude chat (claude.ai / desktop chat): no hook API.

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Hook | `PermissionRequest` (matcher `*`) → `hook.sh ask claude`, timeout 120 s | Blocking hook that can decide |
| Protocol | Same socket `ask` mode, new field `agent: "claude"`; the daemon answers `{"behavior": …}`; `notch-send.py` wraps it into Claude's `hookSpecificOutput` | Daemon stays agent-agnostic |
| What is shown | Bash: the command. Other tools: tool name + main argument (`file_path`, `url`, `pattern`, …) | Readable request |
| Safety | Same risky filter on the command / argument, sandbox-bypass flag (`dangerouslyDisableSandbox`) → no button, back to the terminal (empty answer) | Never one-click a dangerous command |
| Fallback | Empty answer (Terminal link, Esc, 90 s, new request, session `done`) → Claude shows its normal dialog | Never blocks Claude |
| Title | "Claude veut lancer une commande" / "Claude veut modifier un fichier" / "Claude veut utiliser <outil>" | Says who and what |

## Implementation steps

1. `hook.sh`: pass all args in `ask` mode; `notch-send.py`: `ask <agent>`, wrap the answer for Claude.
2. Daemon `ask`: read `agent`; Claude branch builds the label from `tool_name` / `tool_input`; risk checks; `PermissionRequest` gets `agent`, `title`, `session`.
3. `PermissionView`: title from the request.
4. `onStatus`: a `done` for the request's session releases it.
5. `~/.claude/settings.json`: add the `PermissionRequest` hook (backup first).

## Testing

- Fake Claude payloads over the socket: Bash `echo hi` → shown; answer Allow → wrapped JSON on stdout; `sudo …` → immediate empty answer; `status claude done` for the same session → released.
- Real: in a new Claude Code session, a command needing approval appears in the notch; Autoriser runs it; Terminal shows Claude's dialog.

## Implementation notes

- `AskUserQuestion`, `ExitPlanMode`, `EnterPlanMode` are never shown: an allow without `updatedInput` is ignored by Claude Code for interactive tools.
- Tested over the socket: risky Bash → empty answer; interactive tool → empty; benign request pending, released by `status claude done` for its session; output wrapper checked against a fake socket (`hookSpecificOutput.decision`).
- A leftover `PermissionRequest` hook from a previously installed notch app (its app is gone) stays and exits without output.
