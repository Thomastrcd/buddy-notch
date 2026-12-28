# Widgets

Every widget has several looks (sizes) and a detail page: click a card to open it. Long-press any card to enter edit mode, then **+** to add a widget or choose its look. Screenshots use fictional demo data.

| Widget | Looks | Data source |
|---|---|---|
| [Agents](#agents) | standard · count · wide | Agent hooks (Claude Code, Codex, Cursor, Copilot CLI, Antigravity) |
| [Music](#music) | standard · small · art | Music or Spotify (Automation) |
| [Weather](#weather) | standard · small · wide | wttr.in, city setting or Location Services |
| [Agenda](#agenda) | standard · small · wide | Calendar |
| [Reminders](#reminders) | standard · count | Reminders |
| Note | standard · post-it | Local text |
| [Pomodoro](#pomodoro) | standard · ring | Local timer |
| [Clock](#clock) | standard · analog · world | System clock |
| [Batteries](#batteries) | standard · small · wide | Mac, Bluetooth devices, iPhone (Shortcut) |
| [Countdown](#countdown) | standard · small · wide | Local dates |
| [Stocks](#stocks) | standard · small · wide | Yahoo Finance quotes |
| [System](#system) | standard · small · wide | CPU, memory, network, temperatures, fans |
| [GitHub](#github) | standard · small · wide | `gh` CLI (your account) |
| [YAZIO](#yazio) | standard · small · wide | YAZIO account (token only) |
| [Hevy](#hevy) | standard · small · wide | Hevy API key |
| Mirror | standard · small · wide | Front camera, only while on |

## Agents
One row per running session: the agent, its project and what it does. The count look shows the little buddies. Permission prompts and questions open in the notch itself.

![Agents widget](../images/widget-agents.png)

![Permission prompt](../images/state-permission.png)

When a new session starts, its buddy hops out of a portal in the agent's colour, looks around and leaps up into the notch (Settings → Agents to turn it off).

![Agent launch](../images/state-arrival.png)

## Music
Now playing in Music or Spotify, with artwork and controls. The detail page adds the timeline, volume and album.

![Music widget](../images/widget-music.png)

![Music detail](../images/detail-music.png)

## Weather
Animated sky for the current conditions (sun, clouds, rain, snow, storm, fog, night). The detail page shows the next hours and days.

![Weather widget](../images/widget-weather.png)

![Weather detail](../images/detail-weather.png)

## Agenda
Today's events; the small look shows the next one. The detail page lists the next three days.

![Agenda widget](../images/widget-agenda.png)

![Agenda detail](../images/detail-agenda.png)

## Reminders
Open reminders, tick them from the card or add new ones in the detail page.

![Reminders widget](../images/widget-reminders.png)

## Pomodoro
Focus and break timer with three presets.

![Pomodoro widget](../images/widget-pomodoro.png)

## Clock
Big time with seconds, an analog face, or two world clocks.

![Clock widget](../images/widget-clock.png)

## Batteries
Mac, AirPods (each bud and case), mouse, keyboard and trackpad. The iPhone level comes from an iOS Shortcut that writes it to iCloud Drive.

![Batteries widget](../images/widget-devices.png)

## Countdown
Days left to the dates you add (holidays, a deadline, an exam).

![Countdown widget](../images/widget-countdown.png)

## Stocks
Tracked symbols (stocks or crypto) with the day's curve and change.

![Stocks widget](../images/widget-stocks.png)

## System
CPU, memory, network and temperature with small graphs. The detail page lists the apps using the most CPU or memory and can drive the fans (optional admin helper).

![System widget](../images/widget-system.png)

![System detail](../images/detail-system.png)

## GitHub
Pinned repositories with their CI status and open pull requests, plus reviews waiting for you.

![GitHub widget](../images/widget-github.png)

## YAZIO
Calories left, macros, water, steps and activity of the day.

![YAZIO widget](../images/widget-yazio.png)

## Hevy
Last workout, this week's sessions and the next routine.

![Hevy widget](../images/widget-hevy.png)

## Regenerating the screenshots

`./scripts/docshots.sh` asks the running app to render every shot from demo data (`Debug/DocShots.swift`) and copies them here.
