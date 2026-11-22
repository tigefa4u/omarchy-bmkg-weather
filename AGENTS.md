# Repository Guidelines

## Project Overview

`bmkg.weather` is a third-party bar-widget plugin for the [Omarchy](https://omarchy.org) desktop shell. It shows the current BMKG (Indonesian meteorological agency) forecast for one ADM4 region code in the bar. Two QML files: `BarWidget.qml` (bar slot, mounted by the shell) and `Panel.qml` (popup + all state). MIT, single author.

Bar output looks like `24°C Hujan Ringan`; tooltip shows the resolved location.

## Architecture & Data Flow

```mermaid
flowchart LR
  A["shell.json bar layout<br/>{\"id\": \"bmkg.weather\"}"] --> B["qs shell Bar<br/>registryLoader"]
  B --> C["BarWidget.qml<br/>extends qs.Ui.BarWidget"]
  C -->|"panelLoader<br/>Loader{source: Panel.qml}"| D["Panel.qml<br/>extends qs.Ui.Panel"]
  D -->|"Process curl<br/>?adm4=code"| E["api.bmkg.go.id"]
  E -->|"StdioCollector<br/>onStreamFinished"| F["parseWeather()"]
  F --> G["displayText, location"]
  G -->|"readonly computed"| H["WidgetButton.text<br/>tooltipText"]
  C -.->|"injectPanel()"| B
```

Key rules, all learned the hard way — these are architectural, not incidental:

- **The Panel owns state; the BarWidget derives it.** `BarWidget.readonly property string displayText: panelLoader.item ? panelLoader.item.displayText : "--°C"`. Never set `displayText` on the widget root via `injectPanel()` — the button would bind to a copy that never updates and show the placeholder forever. First-party `omarchy.weather` follows the same shape.
- **Never redeclare a base-class property.** `qs.Ui.Panel` defines `readonly property bool opened: panelController.open`. A local `readonly property bool opened: true` shadows it silently — no error, no log — and left-click then only ever closes the panel. Same trap: `controller`, `barForeground`, and the base `setting()` helper (use it, don't redefine it).
- **`ListElement` properties are constants.** A `model: ListModel { ListElement { text: root.displayText } }` logs `cannot use script for property value` and stays empty. Use a bound array of plain JS objects (`model: [{name:"Suhu", text: root.displayText}, ...]`) and guard the delegate: `text: model.text ? model.text : ""`.
- **`visible: false` on a BarWidget root collapses it.** `Bar.qml` computes `widgetWidth: activeItem && activeItem.visible ? implicitWidth : 0`. The `Loader` holding `Panel.qml` stays `visible: false`; the mounted item is the widget root, which must be visible and declare `implicitWidth/Height` off its button.
- **`omarchy plugin list` "enabled" means registered, not shown.** Placement in `shell.json` is a separate step (`omarchy bar put`).

## Key Directories

This repo has no subdirectories. Relevant external paths:

| Path | Purpose |
|---|---|
| `/usr/share/omarchy/shell/Ui/` | Base types: `BarWidget.qml`, `Panel.qml`, `PanelController.qml`, `WidgetButton.qml` (`qs.Ui`) |
| `/usr/share/omarchy/shell/Commons/` | `Style.qml`, `Color.qml`, `I18n.qml`, `Util.qml` (`qs.Commons`) |
| `/usr/share/omarchy/shell/plugins/panels/weather/` | First-party reference implementation (`omarchy.weather`) |
| `/usr/share/omarchy/shell/plugins/bar/Bar.qml` | Widget host: `registryLoader`, `injectProps`, sizing |
| `~/.config/omarchy/plugins/bmkg.weather` | **Symlink to this repo** — edit the repo, the installed plugin changes |
| `~/.config/omarchy/shell.json` | Bar layout; `bar.layout.<section>` entries place widgets |
| `/run/user/1000/quickshell/by-id/<id>/log.log` | Per-instance log — the only real error signal |

## Development Commands

```bash
omarchy plugin validate .        # strict manifest check; exit 0 = good
omarchy restart shell            # reload after every edit
quickshell list --all            # instance id + config path
grep -in bmkg /run/user/1000/quickshell/by-id/<id>/log.log   # your widget's warnings
grim -g "870,8 900x24" shot.png # screenshot the widget region
```

There is no build step, no package manager, and no bundler. `manifest.json` is consumed directly by Quickshell. Deployment is the symlink above, already in place.

**Do not** diagnose by launching the file alone: `quickshell --path Panel.qml` always fails with `module "qs.Ui" is not installed` and tells you nothing about the real bug.

`qmllint` and `qmlscene` are not installed — the shell log is the only lint available.

## Code Conventions & Common Patterns

- **QML indentation: 4 spaces.** No tabs.
- **Property naming: camelCase**, functions camelCase, ids lowerCamel. Types are PascalCase.
- **Comments explain WHY, not WHAT**, and are used sparingly — see the notes on `opened` shadowing and the bound-array model. Dense operator-style declarations (`property string x: ""`) match the first-party style.
- **Settings:** read via the inherited helper `setting("adm4", "<default>")`. It merges `manifest.json` `barWidget.defaults` with the per-widget entry in `shell.json`, so both sources work. Build the URL in a `readonly property string url:` so `Process.command` stays stable.
- **Network I/O:** `Process` + `StdioCollector { waitForEnd: true; onStreamFinished: { ... } }`. `curl -fsS` exits non-zero on HTTP 4xx/5xx, leaving `stdout` empty and skipping the parse — verify the endpoint's required params before blaming QML. BMKG returns **HTTP 400 without `adm4`**.
- **Async lifecycle:** `Component.onCompleted: refresh()`, a periodic refresh timer, and a bounded retry timer (`if (retryCount >= 3) return; retryCount++; retryTimer.start()`).
- **Injection contract:** `injectPanel()` assigns `bar`, `settings`, `anchorItem`, `hostWidget` to the loaded panel, re-run from `onBarChanged`, `onSettingsChanged`, `onLoaded`, and `Qt.callLater(injectPanel)`.

## Important Files

| File | Role |
|---|---|
| `BarWidget.qml` | Bar slot. Extends `qs.Ui.BarWidget`; mounts `Panel.qml` via `Loader`; owns `injectPanel`, `open/close/toggle`, and the derived `displayText`/`tooltipText` |
| `Panel.qml` | Extends `qs.Ui.Panel`; owns `adm4`/`url`, the fetch `Process`, retry/refresh timers, `parseWeather()`, `displayText`, `location`, and the popup rows |
| `manifest.json` | Plugin manifest. `id: "bmkg.weather"`, `kinds: ["bar-widget"]`, `entryPoints.barWidget: "BarWidget.qml"`, `barWidget.defaults.adm4: "33.07.04.2006"`, `defaultSection: "center"`. **Strict JSON — `//` comments break it** |
| `README.md` | Short (Indonesian). Names the API endpoint template; documents little else |
| `TODO.md` | Issue log. Currently one resolved item: `output not showing` |

The ADM4 default `33.07.04.2006` is Ngasinan, Kaliwiro, Wonosobo (Jawa Tengah).

## Runtime/Tooling Preferences

- Quickshell **0.3.2.r7.g2b4501a-1**, installed via pacman (not from source). Hyprland/Wayland session.
- Node available (v26) but unused — no JS in this repo.
- Python available but unused.
- Required CLI surface: `omarchy`, `quickshell`, `grim`, `jq`, `curl`, `pacman`, `hyprctl`.

## Testing & QA

**No test runner exists in this repo** — no `package.json`, no `tests/`, no CI, no lockfile. This is an absence, not a gap to fill: first-party Omarchy QML ships no tests either, and no sibling plugin has a `package.json`.

Instead, QA is the edit → validate → restart → screenshot loop:

1. `omarchy plugin validate .` (exit 0).
2. Edit, then `omarchy restart shell`.
3. `grep -in bmkg /run/user/1000/quickshell/by-id/<id>/log.log` — a *silent* log is not sufficient; the three original defects in this widget were all silent (shadowed property, unbound copy, missing API param).
4. `grim -g <geometry>` the widget region and look at it. A clean log with a blank bar still means broken.

If you ever add tests, the established neighbor convention is a dependency-free `Model.js` (pure parsing, no Quickshell) plus `tests/model.test.js` run by plain Node with `require("node:assert/strict")` — see `local.warp`. Extracting `parseWeather()` logic into such a module is the only testable seam here; QML wiring is not unit-testable.
