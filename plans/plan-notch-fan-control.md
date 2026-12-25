# Plan — Fan speeds, temperatures and fan control

## Goal

Show fan speeds and real CPU / GPU temperatures in the System widget, and let the user force the fans (Auto / Moyen / Fort / Max). Reading the SMC works as the user. Writing needs root, so a small root helper does only that.

```mermaid
sequenceDiagram
    participant App as Buddy Notch (user)
    participant H as app.buddynotch.fanhelper (root)
    participant SMC
    App->>SMC: read FNum, F*Ac/Mn/Mx, Tp*/Tg* (every sample)
    App->>H: "set 0.75" every 20 s (keep-alive) / "auto"
    H->>SMC: F*Md = 1, F*Tg = min + (max-min)·level (re-applied every 5 s)
    Note over H: no message for 45 s, SIGTERM or "auto" → original F*Md restored
```

## Decisions

| Topic | Decision |
|-------|----------|
| SMC client | `src/Shared/SMC.swift`, compiled into the app and the helper. It reads and writes `flt ` (Apple silicon), `ui8`, `ui16`, `fpe2`, `sp78` |
| Temperatures | Average of the CPU (`Tp0*`, `Te0*`, Intel `TC0*`) and GPU (`Tg0*`) sensors present on this Mac, found once |
| Helper | `src/FanHelper/main.swift`, run by the LaunchDaemon `app.buddynotch.fanhelper` (KeepAlive). Its socket `/var/run/buddy-notch-fan.sock` is owned by the installing user, mode 600 |
| Safety | The original `F*Md` is read at start and restored on "auto", on signals, and after 45 s without the app. On firmware that needs it, `Ftst` is unlocked and then reset |
| Install | Button in the System detail page → macOS admin password dialog (`osascript … with administrator privileges`). The install / uninstall scripts are embedded in the app binary, not in a user-writable file. There is also a "Retirer l'assistant" option |
| Modes | Auto (macOS), Moyen 45 %, Fort 75 %, Max 100 % of each fan's min→max range. The mode is persisted and re-sent at app start |

## Results

- MacBookPro18,1 (M1 Pro): 2 fans (min 1,499 rpm, max 4,296 / 4,744 rpm), stopped at idle. CPU at about 54–65 °C, GPU at about 52 °C. The automatic mode value on this firmware is 3 (not 0), so the helper restores it as read.
- The app shows the temperature in the System widget and the fan rpm in the wide look. The detail page has the fan panel.
- The helper refuses to run without root. The installation itself needs the user's admin password and is not yet tested on this Mac.
- Idle CPU is 1.7 % (SMC read every 16 s when closed, every 2 s when open).

## Top apps (click on Processeur / Mémoire)

- `ProcessSampler` (`Widgets/SystemProcesses.swift`): `proc_listallpids` + `proc_pid_rusage(RUSAGE_INFO_V4)`, CPU from user + system time deltas (mach timebase → ns), memory from `ri_phys_footprint` (Activity Monitor's "Memory"). Processes are grouped by their outermost `.app` bundle, so Chrome or Dia helpers count as one app. Only this user's processes are visible (others need root).
- The sampler runs only while the list is shown (detail page open, every 2 s). The list shows the top 12 apps with icon, bar and value, a Processeur / Mémoire switch, and a quit button for regular apps (never Buddy Notch).
- Checked on a real Mac: a browser with 43 helper processes is grouped into one row, with its CPU and memory summed.
