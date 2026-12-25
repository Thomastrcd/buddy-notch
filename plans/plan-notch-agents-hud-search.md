# Plan: multi-agent status, "done" light, clipboard search, volume/brightness HUD

## Scope

1. Follow several agents at once: Copilot CLI and Claude Code sessions.
2. Green "done" light when an agent finishes.
3. Search in the clipboard tab.
4. Volume and brightness shown in the notch.

Out of scope: Claude Code permissions from the notch (leftover hooks of a previously installed notch app in `~/.claude/settings.json` own `PermissionRequest`), hiding the system volume/brightness HUD (needs an event tap + Accessibility).

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Transport | New socket mode `status` with `agent` (claude/copilot) and `state` (working/attention/done); session id from `session_id`/`sessionId`, else the agent name | One daemon, one protocol |
| Claude Code hooks | Add to `~/.claude/settings.json` (backup first), next to the existing ones: `UserPromptSubmit`/`PreToolUse` → working, `Notification` (permission_prompt) → attention, `Stop` → done, `SessionEnd` → done | Read-only status, never blocks Claude (fire and forget, exit 0) |
| Copilot hooks | `userPromptSubmitted` → working, `postToolUse` → working (also releases a pending ask, as `close` did), `agentStop` → done, `notification` → attention (unchanged `show`) | Same states for both agents |
| Session lifetime | done → green for 6 s then removed; working without events for 15 min → removed | No ghost sessions |
| Compact island | Left: one dot per session (max 3): white pulse = working, orange pulse = needs you, green = done. Right: "attend" / "fini" / elapsed time of the running agent / music equalizer | Status at a glance |
| Home agent card | Up to 3 rows: dot, "Claude · project", state | Which agent, where |
| Search | Text field in the clipboard tab row; filters text, file names; case and accent insensitive; cleared on collapse | Panel becomes key only when the field is clicked (`becomesKeyOnlyIfNeeded`), gives focus back on collapse |
| Volume HUD | Poll default output device every 0.2 s (`VirtualMainVolume`, mute) | No reliable change notification for every device |
| Brightness HUD | Poll `DisplayServicesGetBrightness` (private framework, loaded with `dlopen`; feature off if missing) | No public API |
| HUD look | Island widens like the copy echo: icon on the left, level bar + % on the right, 1.5 s | Same language as the echo |
| Priority | permission > expanded > level > echo > compact > closed | Most urgent first |

## Flow

```mermaid
flowchart LR
    C[Claude Code hooks] -->|status claude ...| S[socket]
    P[Copilot hooks] -->|status copilot ... / ask / show| S
    S --> M[IslandModel.sessions]
    V[CoreAudio poll] --> L[level HUD]
    B[DisplayServices poll] --> L
    M --> I[Island]
    L --> I
```

## Implementation steps

1. `hook.sh` / `notch-send.py`: `status <agent> <state>` mode (fire and forget).
2. Daemon: `AgentSession` list + cleanup timer; `status` handler; Copilot `show` → attention session; drop `AgentStatus.attention` (keep approved/denied flash).
3. Compact and Home views for sessions; elapsed timer via `TimelineView`.
4. `SystemLevelService` (volume + brightness) → `model.showLevel`; `LevelView`.
5. Clipboard search field; `NotchPanel.canBecomeKey = true`; resign key on collapse; local Esc monitor.
6. Hooks config: update `~/.copilot/hooks/notch.json` and `src/notch-install.json`; add Claude Code hooks to `~/.claude/settings.json` (backup in the job tmp folder).

## Testing

- Build without warnings.
- Socket: `status claude working` → compact with a white dot; `status claude done` → green, gone after ~6 s; two sessions → two dots.
- Copilot ask still works; `status copilot working` releases a pending ask (empty answer).
- Change volume / brightness with the keys → HUD; mute → slashed speaker.
- Search: type in the clipboard tab, results filter; collapse → field cleared, typing goes back to the previous app.
- `settings.json` still valid JSON; this Claude Code session keeps working.

## Implementation notes (deviations)

- Copilot is tracked as one line (`session = "copilot"`): its `notification` hook payload carries no session id, so `show` and `status` could not be matched otherwise.
- Brightness HUD only reacts to jumps ≥ 1.5 % per 0.2 s poll, so auto-brightness drift does not pop it.
- Claude Code also reports `PostToolUse` → working (back from "attention" after a terminal approval).
- `installer-notch-copilot-v2.sh` still embeds the old Copilot hooks; not updated.
- Permission glow reworked: amber light follows the island outline (sharp 1.4 pt stroke + blurred 7 pt stroke) and spreads along the menu bar on both sides (blurred horizontal gradient, island width + 320 pt), pulsing; the orange drop shadow is gone.
- Panel is now full screen width; the permission light runs along the whole menu bar. Volume / brightness light the menu bar too (cool white / warm yellow, no pulse): the lit width follows the level, and the island outline glows in the same colour.
- Agent logos: Claude = `/Applications/Claude.app` icon read at runtime (not copied); Copilot = Primer Octicons `copilot-24.svg` (MIT, licence copied next to it) in `~/.copilot/notch/icons/` and `src/icons/`. State shown as a ring around the logo (white pulse / orange pulse / green + check). SF Symbol fallback if an icon is missing.
