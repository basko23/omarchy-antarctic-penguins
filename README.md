# Penguin Tracker

A penguin tracker for the [Omarchy](https://omarchy.org) bar: it counts penguin observations in Antarctica from [iNaturalist](https://www.inaturalist.org) and shows the latest penguin news.

![Penguin Tracker preview](preview.png)

The bar widget shows a penguin icon and the current observation count (for example `🐧 8798`). Click it to open a themed card with the count, a short fact, a refresh button, and the latest penguin headlines; the penguin in the card does a little waddle-and-hop when the card opens. The screenshot shows the English interface — Russian is included too, and both follow Omarchy's display language.

The news feed is fetched and parsed by a small, dependency-free Rust helper (`helper/`, shipped as `bin/antarctic-penguins-helper`) that turns the RSS feed into sanitized JSON for the QML widget.

## Features

- **Live penguin count** from the public iNaturalist API: research-grade penguin (Sphenisciformes) observations south of 60° S.
- **World penguin news** from Google News RSS, with sports-team results filtered out. The feed follows the Omarchy display language: Russian for `ru`, the global English edition otherwise. A **Rust helper** (std-only, no crates) fetches and parses the feed into bounded, sanitized JSON, so headlines are always rendered as plain text.
- **Click to refresh**: opening the widget refreshes both the count and the news; the card also has a **Refresh now** button.
- **English and Russian** interface via Omarchy's `Commons.Translations` catalogs (`i18n/en.json`, `i18n/ru.json`). Missing languages fall back to English.
- **Omarchy theme support**: colors, fonts, spacing, popup, button, and borders come from `Commons.Color`, `Style`, `PopupCard`, and `Button`, so every light, dark, and transparent theme works.
- **Respects reduced motion**: the penguin animation is driven by `Style.duration(...)` and is skipped when animations are turned off in Omarchy.
- **Careful with resources**: no timers or background polling; the two `curl` requests run once at startup and when you click. Responses are size-limited and validated, and the RSS parser only reads the first three items.

## Requirements

- Omarchy 4.5 / 4.6 or newer (Quickshell-based Omarchy shell with plugin support).
- `curl` available on `PATH` (included in a standard Omarchy install).
- A prebuilt Linux x86_64 helper binary is included at `bin/antarctic-penguins-helper`. Rebuilding it from `helper/` needs Rust/Cargo, but it is not required at runtime.
- Internet access for the two fixed HTTPS sources below. Everything else runs locally.

## Installation

### With the Omarchy CLI

```bash
omarchy plugin add https://github.com/basko23/omarchy-antarctic-penguins --enable
```

When run interactively, Omarchy asks where to place the widget on the bar: `left`, `centerBegin`, `center`, `centerEnd`, `tray`, or `right`. **`right` is preselected by default** (the manifest sets `"defaultSection": "right"`); press Enter to accept it or pick another position. If the widget was added without a prompt, place it manually:

```bash
omarchy bar put io.github.basko23.antarctic-penguins --section right
```

### Manual installation

```bash
git clone https://github.com/basko23/omarchy-antarctic-penguins \
  ~/.config/omarchy/plugins/io.github.basko23.antarctic-penguins
omarchy plugin validate ~/.config/omarchy/plugins/io.github.basko23.antarctic-penguins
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

The plugin makes only these outbound requests, both fixed HTTPS URLs:

- **iNaturalist API** — counts research-grade penguin observations south of 60° S, fetched directly by QML with `curl -fs --compressed --max-time 12 --max-filesize 65536`:
  `https://api.inaturalist.org/v1/observations?taxon_id=67564&swlat=-90&swlng=-180&nelat=-60&nelng=180&per_page=0&quality_grade=research` (64 KB response cap).
- **Google News RSS** — latest penguin headlines, Russian edition for `ru`, world English edition otherwise. The Rust helper accepts only URLs starting with `https://news.google.com/rss/search?`, calls `curl -fs --compressed --max-time 12 --max-filesize 300000`, caps the response at 300 KB, and returns only the first three sanitized `{ title, source }` entries as JSON.

Requests run once when the shell loads the plugin and when you click the widget or the refresh button. There are no background timers, no analytics, no accounts, and no user data is sent. Headlines are treated as untrusted text, decoded safely, length-capped, and rendered as plain text.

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
# Rust helper: unit tests, then rebuild the bundled binary
cargo test --manifest-path helper/Cargo.toml
cargo build --release --manifest-path helper/Cargo.toml
cp helper/target/release/antarctic-penguins-helper bin/antarctic-penguins-helper

# Plugin checks
omarchy plugin validate .
/usr/lib/qt6/bin/qmllint -I "$OMARCHY_PATH/shell" *.qml
omarchy agent look plugin . --set liveCount=8798 --set checkStatus=ok --set newsStatus=ok

# Try the helper against the live feeds
./bin/antarctic-penguins-helper 'https://news.google.com/rss/search?q=penguins+animal+-hockey+-NHL+-Pittsburgh+-football+-basketball&hl=en-US&gl=US&ceid=US:en' | jq .
```

The helper source lives in `helper/src/main.rs`; its unit tests cover XML entities, CDATA, markup-shaped titles, JSON escaping, malformed/oversized input, and UTF-8 length caps.

## Data sources

Observation data comes from [iNaturalist](https://www.inaturalist.org); headlines come from Google News RSS. This plugin is not affiliated with iNaturalist, Google News, or any news publisher.

## License

MIT — see [LICENSE](LICENSE).
