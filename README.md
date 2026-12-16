# Penguin Tracker

A penguin tracker for the [Omarchy](https://omarchy.org) bar: it counts penguin observations in Antarctica from [iNaturalist](https://www.inaturalist.org) and shows the latest penguin news.

![Penguin Tracker preview](preview.png)

The bar widget shows a penguin icon and the current observation count (for example `🐧 8798`). Click it to open a themed card with the count, a short fact, a refresh button, and the latest penguin headlines; the penguin in the card does a little waddle-and-hop when the card opens. The screenshot shows the English interface — Russian is included too, and both follow Omarchy's display language.

## Features

- **Live penguin count** from the public iNaturalist API: research-grade penguin (Sphenisciformes) observations south of 60° S.
- **World penguin news** from Google News RSS with sports-team results filtered out. The feed follows the Omarchy display language: Russian for `ru`, the global English edition otherwise.
- **Click to refresh**: opening the widget refreshes both the count and the news; the card also has a **Refresh now** button.
- **English and Russian** interface via Omarchy's `Commons.Translations` catalogs (`i18n/en.json`, `i18n/ru.json`). Missing languages fall back to English.
- **Omarchy theme support**: colors, fonts, spacing, popup, button, and borders come from `Commons.Color`, `Style`, `PopupCard`, and `Button`, so every light, dark, and transparent theme works.
- **Respects reduced motion**: the penguin animation is driven by `Style.duration(...)` and is skipped when animations are turned off in Omarchy.
- **Careful with resources**: no timers, background polling, helper binaries, or extra processes beyond two `curl` requests. Responses are size-limited and validated, headlines are sanitized and length-capped, and only the first three items are parsed.

## Requirements

- Omarchy 4.5 / 4.6 or newer (Quickshell-based Omarchy shell with plugin support).
- `curl` available on `PATH` (included in a standard Omarchy install).
- Internet access for the two fixed HTTPS sources below. Everything else runs locally.

## Installation

```bash
omarchy plugin add https://github.com/basko23/omarchy-antarctic-penguins --enable
```

When run interactively, Omarchy asks where to place the widget on the bar: `left`, `centerBegin`, `center`, `centerEnd`, `tray`, or `right`. **`right` is preselected by default** (the manifest sets `"defaultSection": "right"`); press Enter to accept it or pick another position. If the widget was added without a prompt, place it manually:

```bash
omarchy bar put io.github.basko23.antarctic-penguins --section right
```

If the bar does not show the widget right away, run `omarchy restart shell`.

## Usage

- **Left click** the bar widget to open or close the popup and refresh the count and news.
- The popup shows the current count, a fact about penguins, the **Refresh now** button, and the latest three headlines with their sources.
- Move or remove the widget with the standard bar commands:

```bash
omarchy bar move io.github.basko23.antarctic-penguins --section left
```

## Configuration

The plugin has no user settings. It follows the Omarchy theme and display language automatically (Setup → Region → Language). Add another `i18n/<code>.json` catalog next to the existing ones to translate the interface; the news feed switches to Russian for `ru` and uses the world English edition for all other languages.

## Network access and privacy

The plugin makes only these outbound requests, both fixed HTTPS URLs started by QML with `curl -fs --max-time 12 --max-filesize <cap> -H "Accept-Encoding: identity"`:

- **iNaturalist API** — counts research-grade penguin observations south of 60° S:
  `https://api.inaturalist.org/v1/observations?taxon_id=67564&swlat=-90&swlng=-180&nelat=-60&nelng=180&per_page=0&quality_grade=research` (64 KB response cap).
- **Google News RSS** — latest penguin headlines, Russian edition for `ru`, world English edition otherwise (300 KB response cap, query excludes sports teams named "Penguins").

Transfers intentionally omit `--compressed` and request `Accept-Encoding: identity`, so the body is identity-encoded and `--max-filesize` bounds the exact bytes received on every curl version (older curl releases applied that limit only to compressed bytes). A response is published only after curl exits successfully and its output stream is complete; a failed, truncated, oversized, or malformed transfer is shown as an error and never as data.

Requests run once when the shell loads the plugin and when you click the widget or the refresh button. There are no background timers, no analytics, no accounts, and no user data is sent. Headlines are treated as untrusted text: XML entities and CDATA are decoded, control characters stripped, text length-capped, and everything is rendered with `Text.PlainText`.

## Translations

- `i18n/en.json` — English
- `i18n/ru.json` — Russian

## Removal

```bash
omarchy plugin remove io.github.basko23.antarctic-penguins
```

This removes the plugin from the bar layout and deletes its folder from `~/.config/omarchy/plugins/`.

## Development and validation

```bash
omarchy plugin validate .
/usr/lib/qt6/bin/qmllint -I "$OMARCHY_PATH/shell" *.qml
omarchy agent look plugin . --set liveCount=8798 --set checkStatus=ok --set newsStatus=ok
```

## Data sources

Observation data comes from [iNaturalist](https://www.inaturalist.org); headlines come from Google News RSS. This plugin is not affiliated with iNaturalist, Google News, or any news publisher.

## License

MIT — see [LICENSE](LICENSE).
