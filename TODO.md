# Issue log

## Resolved

- **output not showing** — the widget bound `displayText` on the bar root
  through `injectPanel()`, so the button showed a copy that never updated.
  Fixed by keeping state in `Panel.qml` and deriving the bar text from it.
- **stale forecast** — the first slot of the day was shown all day. Fixed by
  picking the slot nearest `now` in `Model.pickSlot()`.
- **humidity always `--`** — BMKG leaves `humidity` null and carries the value
  in `hu`. Fixed in `Model.humidityOf()`.
- **popup never appeared** — `Panel.qml` extended `qs.Ui.Panel` but never
  instantiated `KeyboardPanel`. Fixed by adding the panel container.
- **panel text invisible / unlabeled** — the list drew only values, with the
  default black text on a dark popup. Fixed by labeled rows and theme colors.

## Open

- None.
