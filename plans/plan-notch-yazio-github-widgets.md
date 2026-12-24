# Plan: YAZIO and GitHub widgets

## Decisions

| Topic | Decision |
|---|---|
| YAZIO access | Unofficial app API (`https://yzapi.yazio.com/v15`), same OAuth as the `yazio` npm package used by `~/Delivery/yazio-mcp-remote`: password grant once, then refresh token in the Keychain (`local.copilot-notch` / `yazio.refresh`). Password never stored |
| YAZIO data | `GET /user/widgets/daily-summary?date=…`: kcal eaten (sum of meals) vs goal, protein / carb / fat vs goals, water, steps, activity kcal, meals, weight (current, start). Refresh every 10 min and when the island opens (≥ 60 s apart) |
| YAZIO looks | Standard (ring + macros), Mini (ring with kcal left), Large (ring + macros with grams + water / steps / activity). Page: big ring, macros, meals, water / steps / activity / weight, refresh, logout. Login form on the page and in Settings |
| GitHub access | `gh api graphql` (user's existing `gh` login): review requests count, own open PRs count, and per pinned repo stars, open PRs, open issues, default-branch CI rollup, last commit, last push. Pin list from `gh api user/repos?sort=pushed` + free "owner/repo" field. Refresh every 5 min and on open (≥ 30 s apart) |
| GitHub looks | Standard (3 repos: CI dot, PRs), Mini (PRs to review, or own PRs), Large (with issues and stars). Page: counters (open github.com/pulls), repo rows (open repo, unpin), pin manager with filter |

## Testing

- Build clean; daemon running.
- GitHub query checked with `gh` (regscan: CI SUCCESS; 4 own PRs; 0 reviews).
- YAZIO: not tested (needs the user's login).

## Implementation notes

- Manual login failed (HTTP 400, empty body = wrong credentials): the MCP's password is a different, generated one stored in Claude Desktop's config (`mcpServers.yazio-local.env`). Added "Utiliser les identifiants de Claude Desktop": the daemon reads them and logs in, the password is never shown or stored; only the refresh token goes to the Keychain. Confirmed working by the user.
- Token errors are logged with HTTP code and YAZIO's message, never credentials.
