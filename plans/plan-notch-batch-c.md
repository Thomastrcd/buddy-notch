# Plan: batch C — auto-approve, questions from the notch, meeting mode

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Auto-approve | "Toujours" button on a permission: allow + trust the session id. Next requests of that session are allowed at once (short green echo with the command). Risky commands never reach the notch, so they still ask in the agent. Trust ends with the session (`SessionEnd` → `status claude end`) or a click on the green shield in the Agents card; memory only | Notch-app "trust a chat once", but never for sensitive commands |
| Questions | Claude Code `PreToolUse` hook, matcher `AskUserQuestion` → `hook.sh ask claude-question`. The notch shows each question with option pills (radio or checkboxes); "Envoyer" returns `permissionDecision: allow` + `updatedInput = tool_input + answers{question text: label(s) joined ", "}`. "Répondre dans Claude", Esc, 90 s, session end → no output, Claude asks itself | Shape confirmed by the docs (updatedInput replaces the input; answers keyed by question text) |
| Questions and trust | Auto-approve never answers questions | A question needs a human |
| Meeting mode | Mic (default input `DeviceIsRunningSomewhere`) or any camera (CoreMediaIO) in use → quiet: no compact island, echoes, recap, level HUD, lights or sounds; permissions and questions still shown; toggle in the right-click menu (default on) | No screen-sharing API; camera/mic covers calls |
| Panel | Height 460 so 4 questions fit | |

## Testing

- Build clean; wrapper output checked against a fake socket; real daemon: question pending, released by `status claude end`.
- Manual: "Toujours" then a second command passes alone; a question answered from the notch reaches Claude; join a call → island quiet.
