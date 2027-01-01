# Repository Guidelines

## Project Overview

`bmkg.weather` is a third-party bar-widget plugin for the [Omarchy](https://omarchy.org) desktop shell. It shows the current BMKG (Indonesian meteorological agency) forecast for one ADM4 region code in the bar, with a detail popup for the next three days. `BarWidget.qml` is the bar slot, `Panel.qml` owns the popup and all state, and `Model.js` is the dependency-free parser shared with the Node tests. MIT, single author.

Bar output looks like `24°C Hujan Ringan`; tooltip shows the resolved location and when the data was last refreshed.

## Architecture & Data Flow

```mermaid
flowchart LR
  A["shell.json bar layout<br/>{\"id\": \"bmkg.weather\"}"] --> B["qs shell Bar<br/>registryLoader"]
  B --> C["BarWidget.qml<br/>extends qs.Ui.BarWidget"]
  C -->|"panelLoader<br/>Loader{source: Panel.qml}"| D["Panel.qml<br/>extends qs.Ui.Panel"]
  D -->|"Process curl<br/>/publik/cuaca/adm4"| E["www.bmkg.go.id"]
  E -->|"StdioCollector<br/>onStreamFinished"| F["Model.parseForecast()"]
  F --> G["current, days, location"]
  G -->|"readonly computed"| H["WidgetButton.text<br/>tooltipText"]
  C -.->|"injectPanel()"| B
```

Key rules, all learned the hard way — these are architectural, not incidental:

- **The Panel owns state; the BarWidget derives it.** `BarWidget.readonly property string displayText: panelLoader.item ? panelLoader.item.displayText : "--°C"`. Never set `displayText` on the widget root via `injectPanel()` — the button would bind to a copy that never updates and show the placeholder forever. First-party `omarchy.weather` follows the same shape.
- **Never redeclare a base-class property.** `qs.Ui.Panel` defines `readonly property bool opened: panelController.open`. A local `readonly property bool opened: true` shadows it silently — no error, no log — and left-click then only ever closes the panel. Same trap: `controller`, `barForeground`, and the base `setting()` helper (use it, don't redefine it).
- **`ListElement` properties are constants.** A `model: ListModel { ListElement { text: root.displayText } }` logs `cannot use script for property value` and stays empty. Use a bound array of plain JS objects or a `Repeater` over a computed array, and guard the delegate.
- **The popup needs its container.** Extending `qs.Ui.Panel` only gives the IPC/open lifecycle; without a `KeyboardPanel` (or `PopupCard`) child the panel never maps, so clicking the widget appears to do nothing.
- **Network strings are untrusted.** Every `Text` that shows API data sets `textFormat: Text.PlainText`; `Model.js` trims, strips control characters and caps strings before they reach QML.
- **Theme the text.** `Text` defaults to black; on the popup's dark background that means invisible. Bind `color: Commons.Color.popups.text` (or `.muted`) and `font.family: Style.font.family`.
- **`visible: false` on a BarWidget root collapses it.** `Bar.qml` computes `widgetWidth: activeItem && activeItem.visible ? implicitWidth : 0`. The `Loader` holding `Panel.qml` stays `visible: false`; the mounted item is the widget root, which must be visible and declare `implicitWidth/Height` off its button.
- **`omarchy plugin list` "enabled" means registered, not shown.** Placement in `shell.json` is a separate step (`omarchy bar put`).

## Key Directories

Repo paths:

| Path | Purpose |
|---|---|
| `Model.js` | Dependency-free parsing/validation, also exported for Node |
| `tests/model.test.js` | Parser unit tests, run with plain Node |
| `i18n/` | `en.json` and `id.json` catalogs for panel strings |

Relevant external paths:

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
node tests/model.test.js         # parser unit tests
omarchy restart shell            # reload after every edit
quickshell list --all            # instance id + config path
grep -in bmkg /run/user/1000/quickshell/by-id/<id>/log.log   # your widget's warnings
omarchy agent look plugin . --out shot.png   # render the bar widget off-screen
quickshell ipc call bmkg.weather open        # open the panel for a screenshot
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
| `Panel.qml` | Extends `qs.Ui.Panel`; owns `adm4`/`url`, the fetch `Process`, retry/refresh timers, `parseWeather()`, the `KeyboardPanel`, and every row of the popup |
| `manifest.json` | Plugin manifest. `id: "bmkg.weather"`, `kinds: ["bar-widget"]`, `entryPoints.barWidget: "BarWidget.qml"`, `barWidget.defaults.adm4: "33.07.04.2006"`, `defaultSection: "centerEnd"`. **Strict JSON — `//` comments break it** |
| `Model.js` | Flattens `cuaca` buckets, picks the slot nearest now, builds the 3-day summary, maps descriptions to icons and caps network strings |
| `i18n/` | Panel strings, read through `Commons.Translations` |
| `README.md` | Install, ADM4 configuration, controls, API and development notes (Indonesian) |
| `TODO.md` | Issue log; currently all resolved |

The ADM4 default `33.07.04.2006` is Ngasinan, Kaliwiro, Wonosobo (Jawa Tengah).

## Runtime/Tooling Preferences

- Quickshell **0.3.2.r7.g2b4501a-1**, installed via pacman (not from source). Hyprland/Wayland session.
- Node available (v26) but unused — no JS in this repo.
- Python available but unused.
- Required CLI surface: `omarchy`, `quickshell`, `grim`, `jq`, `curl`, `pacman`, `hyprctl`.

## Testing & QA

There is still no `package.json`, CI or lockfile; the only test runner is plain Node:

```bash
node tests/model.test.js
```

QA is the edit → validate → restart → screenshot loop:

1. `omarchy plugin validate .` (exit 0) and `node tests/model.test.js`.
2. Edit, then `omarchy restart shell` or let the plugin hot-reload. A *newly cloned* plugin directory is not mounted by hot-reload even though the watcher logs `Local plugin changed` (and `omarchy plugin list` already shows it): it needs a full shell restart before its IPC target exists.
3. `grep -in bmkg /run/user/1000/quickshell/by-id/<id>/log.log` — a *silent* log is not sufficient; several defects in this widget were silent (shadowed property, unbound copy, missing popup container).
4. `omarchy agent look plugin . --out shot.png` renders the bar widget without touching the running bar, and reports QML errors.
5. For the panel, open it through IPC and screenshot: `quickshell ipc call bmkg.weather open`.

QML wiring is not unit-testable; keep parsing rules in `Model.js` so they stay covered by `tests/model.test.js`.
