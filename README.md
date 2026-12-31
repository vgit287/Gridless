# GHL Resilience Box

An offline knowledge and maps kit for when the internet is down. Download medical and emergency references first, followed by Wikipedia, Wikivoyage, OpenStreetMap maps and practical guides. Read and search the library locally, view a world map, and optionally ask questions through a local language model.

This repository contains only scripts and a download list. The content is downloaded separately from its original publishers. Both servers listen only on `127.0.0.1`.

## Content and priority order

Downloads run one at a time in the order listed in [`sources.tsv`](sources.tsv), which has 55 items. If space is limited, remove later items and keep the earlier ones.

| Priority | Content | Items | Approximate size |
| --- | --- | ---: | ---: |
| 1 | WikiMed, MDWiki, LibreTexts Medicine, first aid, Medical Sciences, pathology, and guides for disasters, water, food and knots | 10 | 6.4 GB |
| 1 | Kiwix tools and the MapLibre/PMTiles map viewer, downloaded immediately after WikiMed so the library can be used early | 5 | under 0.1 GB for Kiwix, plus viewer assets |
| 2 | English Wikipedia, all articles with images (maxi) | 1 | 130 GB |
| 3 | English Wikivoyage (maxi) | 1 | 1.1 GB |
| 4 | Geofabrik OpenStreetMap extract for Great Britain (`.osm.pbf`, for use with separate routing software) | 1 | 2.2 GB |
| 5 | Protomaps world basemap (`PMTiles`) | 1 | 141 GB |
| 6 | English Wiktionary, Wikibooks, Wikisource, Wikiversity and The World Factbook | 5 | 30.7 GB |
| 6 | Practical guides: iFixit, Appropedia, preparedness, outdoor skills, gardening, energy and repair | 9 | 7.3 GB |
| 6 | Other Stack Exchange sites: Unix, electronics, DIY, cooking, gardening, Ubuntu, Super User, outdoors, mechanics, sustainability, amateur radio and more | 22 | about 22 GB |

The recorded sizes in `sources.tsv` add up to about **320 GB**. The 22 Stack Exchange archives at the end are recorded as unknown (0) and add roughly 22 GB, bringing the complete collection closer to **340 GB**. Use a drive with at least **400 GB** free. The installer warns about insufficient space, and the downloader stops before starting if the free space is less than the remaining recorded sizes plus 10%.

Sizes and snapshots are from December 2026. Publishers eventually remove older snapshots; if a download is unavailable, update its URL and filename from [download.kiwix.org](https://download.kiwix.org/) or the relevant map publisher.

To download a smaller collection, edit `$OFFLINE_BASE/tools/sources.tsv` after installing. Keep its tab-separated columns and comment out or delete rows you do not need. Reorder rows to change priority.

## Requirements

- macOS on Apple silicon (arm64): tested with kiwix-tools 4.0.0. The scripts support the macOS built-in Bash 3.2.
- Bash, Python 3.6 or later (standard library only), curl, tar, unzip and awk. On macOS, Python 3 is provided by the Xcode Command Line Tools (`xcode-select --install`) or Homebrew.
- Enough disk space for the selected content. Use a filesystem that supports files larger than 4 GB, such as APFS, exFAT or ext4.
- Optional but recommended: [aria2](https://aria2.github.io/) for faster downloads. Install it with `brew install aria2` on macOS or `sudo apt install aria2` on Debian/Ubuntu.
- An internet connection for the initial download. After that, the library and maps work offline.
- Optional: a local OpenAI-compatible LLM server for question answering.

### Linux

`install.sh` automatically selects the Kiwix 4.0.0 build for Linux x86_64 or arm64, and for other detected supported platforms. If you configure the installation manually, replace `kiwix-tools_macos-arm64-` in both the filename and URL columns of `$OFFLINE_BASE/tools/sources.tsv` with the appropriate build, for example `kiwix-tools_linux-x86_64-` or `kiwix-tools_linux-aarch64-`. Install dependencies with your package manager, for example on Debian or Ubuntu:

```bash
sudo apt install bash python3 curl tar unzip
```

On Linux, mount your external drive before pointing `OFFLINE_BASE` at it. macOS uses `caffeinate` to prevent sleep during downloads; on Linux the downloader runs without it. To prevent suspension on Linux, you can run the download yourself with `systemd-inhibit bash "$OFFLINE_BASE/tools/download.sh"`.

Windows is not supported; use Linux under WSL.

## Quick start

```bash
git clone https://github.com/vgit287/GHL-Resilience-Box.git
cd GHL-Resilience-Box

export OFFLINE_BASE="/Volumes/MyDrive/Offline"   # optional; default is ~/Offline
./install.sh

bash "$OFFLINE_BASE/tools/start-download.sh"
```

If you use the default location, set `export OFFLINE_BASE="$HOME/Offline"` or use the installed scripts directly. You can also pass the directory as an argument: `./install.sh /path/to/library`.

### Choosing the storage location

All scripts use one directory, set by **`OFFLINE_BASE`**. The default is **`~/Offline`**. `install.sh` creates the directories, copies the scripts into them, checks the required commands, reports disk space, and saves the chosen location in `~/.config/ghl-resilience-box/location`. It does not start downloading.

The location is resolved in this order:

1. The `OFFLINE_BASE` environment variable, if set.
2. The library containing the script, when you run an installed script from its `tools/` directory.
3. The location saved by `install.sh`.
4. `~/Offline`.

For an external drive, connect it before installing. The scripts refuse to create a library on an unmounted macOS volume under `/Volumes`. Rerunning `install.sh` updates the scripts but preserves an existing installed `sources.tsv`, map viewer page and downloaded content.

```text
$OFFLINE_BASE/
  zim/             Kiwix archives
  maps/            PMTiles, OSM extract and the offline map viewer
  tools/           Installed scripts, sources.tsv, Kiwix and library.xml
  logs/            Download status, logs and server process files
  manifest.json    Inventory written when the downloader finishes
  MANIFEST.md      Readable inventory
```

## Checking progress

```bash
bash "$OFFLINE_BASE/tools/progress.sh"
tail -f "$OFFLINE_BASE/logs/download.log"
```

`logs/status.tsv` records each file's state, size, checksum result and notes. To write an inventory before all downloads finish:

```bash
python3 "$OFFLINE_BASE/tools/write_manifest.py" "$OFFLINE_BASE"
```

## Serving and searching

Once WikiMed, Kiwix and the viewer downloads have finished, you can set up and use the library while the remaining downloads continue:

```bash
bash "$OFFLINE_BASE/tools/setup-tools.sh"
bash "$OFFLINE_BASE/tools/start-offline-library.sh"
```

Open <http://127.0.0.1:8088/> in a browser. If that port is busy, the script chooses the next free port and prints the address. Set `KIWIX_PORT` to change the starting port.

Search from the command line:

```bash
python3 "$OFFLINE_BASE/tools/offline-search.py" books
python3 "$OFFLINE_BASE/tools/offline-search.py" search "treat a burn"
python3 "$OFFLINE_BASE/tools/offline-search.py" search "insulin" --book wikipedia_en_medicine_maxi_2026-10
python3 "$OFFLINE_BASE/tools/offline-search.py" article wikipedia_en_medicine_maxi_2026-10 "Burn"
```

After more ZIM files finish downloading, stop and restart the library server to include them.

When the world map has downloaded, run `setup-tools.sh` again to point the viewer at the map, then start the map viewer:

```bash
bash "$OFFLINE_BASE/tools/setup-tools.sh"
bash "$OFFLINE_BASE/tools/start-map-viewer.sh"
```

Open <http://127.0.0.1:8090/viewer/>. Set `MAP_PORT` to change the starting port. The initial map view is Great Britain; pan and zoom to see the rest of the world.

Stop both servers:

```bash
bash "$OFFLINE_BASE/tools/stop-offline-library.sh"
```

The servers are started on demand and are not installed as background services.

## Using a local LLM

With the library running, `ask` retrieves relevant articles and sends extracts to a local OpenAI-compatible chat completions API. Answers cite numbered sources, and the command prints those sources.

```bash
python3 "$OFFLINE_BASE/tools/offline-search.py" ask "How do I treat a minor burn?" \
  --book wikipedia_en_medicine_maxi_2026-10
```

| Setting | Default | Meaning |
| --- | --- | --- |
| `MAGNITUDE_URL` | `http://127.0.0.1:10100/inference/v1` | Base URL of the LLM API, as used by Magnitude |
| `MAGNITUDE_MODEL` | `mistral` | Model name; `--model` overrides it. If the server rejects the model, the tool tries the first model listed by the server. |
| `MAGNITUDE_MAX_TOKENS` | `2048` | Token budget per request; `--max-tokens` overrides it |
| `MAGNITUDE_REASONING_EFFORT` | unset | Optional `reasoning_effort` value, such as `low`, for models that support it |

For example, with Ollama:

```bash
MAGNITUDE_URL=http://127.0.0.1:11434/v1 MAGNITUDE_MODEL=mistral \
  python3 "$OFFLINE_BASE/tools/offline-search.py" ask "How do I purify water?"
```

Use `--limit` and `--chars` to change how many articles and how much text are supplied (defaults: 4 articles, 3,500 characters each). Add `--sources-only` to print the retrieved extracts without calling a model. Keep `MAGNITUDE_URL` pointed at a local server to stay fully offline.

Offline medical content and generated answers can be out of date or incorrect. Check important information against the original article and seek professional help when available.

## Resume and checksums

If `aria2c` is installed, the downloader reads Kiwix's `.meta4` mirror list and uses up to eight connections across those mirrors (or the original URL if no mirror list is available). If aria2 fails or is not installed, it uses curl. Files whose size is unknown are restarted from the beginning, while partial files that already match the expected size go straight to verification.

Downloads are detached with `nohup` and continue after you close the terminal. A lock prevents two downloaders from running against the same library.

Each file is written to a `.part` file. If a download is interrupted, run `start-download.sh` again: it resumes the partial file using HTTP range requests, retries transient failures, and skips files already recorded as complete. If the server's size is unknown or it does not support resuming, that file starts again from the beginning.

Before moving a completed file to its final name, the downloader checks:

- **SHA-256** for Kiwix ZIM archives, using the publisher's `.sha256` file.
- **MD5** for Kiwix tools and the Geofabrik extract, and for Protomaps using its build metadata.

The map viewer packages are only checked for size and recorded as `not-checked`. If a publisher's checksum cannot be retrieved, the file is recorded as `no-checksum-published`; check the status file to review these. On a checksum mismatch, the downloader deletes the partial file and tries once more from scratch. A second mismatch leaves a `.bad` file and records `checksum-failed`.

If a listed fallback is available and the primary URL is not, the downloader uses the fallback. It writes `manifest.json` and `MANIFEST.md` at the end of each run.

## Licences and attribution

The scripts in this repository are released under the [MIT License](LICENSE). Downloaded content and third-party software remain under their own licences. Keep attribution when redistributing them.

- **Kiwix and Wikimedia:** [Kiwix](https://www.kiwix.org/) packages and distributes the ZIM archives. Kiwix tools are GPL-licensed software. Text from [Wikipedia](https://en.wikipedia.org/wiki/Wikipedia:Copyrights), WikiMed, Wikivoyage, Wiktionary, Wikibooks and other Wikimedia projects is generally available under [Creative Commons Attribution-ShareAlike](https://creativecommons.org/licenses/by-sa/4.0/) (CC BY-SA 4.0, with some content under CC BY-SA 3.0 or GFDL). Credit the relevant project and its contributors. Images and some other material may have different licences.
- **OpenStreetMap:** map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), available under the [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/). The regional extract is provided by [Geofabrik](https://download.geofabrik.de/).
- **Protomaps:** the world basemap is produced by [Protomaps](https://protomaps.com/) from OpenStreetMap and other sources. See [Protomaps data licences and attribution](https://github.com/protomaps/basemaps/blob/master/LICENSE_DATA.md), including OSM-derived coastlines and public-domain Natural Earth data. Retain the attribution "Protomaps © OpenStreetMap". The [Protomaps basemaps code](https://github.com/protomaps/basemaps) and [PMTiles](https://github.com/protomaps/PMTiles) licences apply to the corresponding software; fonts and sprites have their own terms.
- **MapLibre GL JS:** [BSD 3-Clause](https://github.com/maplibre/maplibre-gl-js/blob/main/LICENSE.txt).
- **Other collections:** Stack Exchange content is generally CC BY-SA. [iFixit](https://www.ifixit.com/Info/Licensing) content is generally CC BY-NC-SA 3.0, which restricts commercial use. Check the original source for the licence of each collection before redistributing it.
