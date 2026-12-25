<p align="center"><img src="docs/icon.png" width="128" alt="SpeedX icon"></p>

# SpeedX

A free, open-source internet speed meter for macOS. A small Liquid Glass meter sits in a corner of your screen and shows, live:

- **↓ Download** speed
- **↑ Upload** speed
- **Latency** (ping), colored green / yellow / red
- A one-minute graph (in the Full and Tile styles)

Pick the look you like:

| Compact (default) | Tile | Dial |
|---|---|---|
| <img src="docs/style-compact.png" width="260" alt="Compact meter"> | <img src="docs/style-tile.png" width="260" alt="Tile meter"> | <img src="docs/style-dial.png" width="260" alt="Dial meter"> |

There's also **Full**: the glass card with labels, big numbers and the graph.

It's native Swift/SwiftUI, has no dependencies and collects no data.

## Download

Get the `.dmg` or `.zip` from the [latest release](https://github.com/Xivam007/speedx/releases/latest) and drag **SpeedX.app** to Applications.

The app isn't notarized, so the first time you open it macOS will block it. Go to **System Settings → Privacy & Security** and click **Open Anyway**.

Requires macOS 14 or later (Apple Silicon or Intel).

## Using it

Open SpeedX like any app (Applications, Launchpad, Spotlight or the Dock). Its window has everything:

<p align="center"><img src="docs/window.png" width="460" alt="The SpeedX window"></p>

- **Meter on/off** switch, with a live preview of the meter
- **Style**:
  - **Compact** (default): one slim glass line, `↓ 4.1 KB/s  ↑ 33.8 KB/s  · 17 ms`, that stays out of the way
  - **Full**: glass card with labels, big numbers and the one-minute graph
  - **Tile**: glass square with a huge download number, a 12-bar level meter, the graph, and upload and latency underneath
  - **Dial**: round glass gauge; lime ticks fill up the left for download, purple ticks fill the right for upload (log scale, 1 KB/s to 1 Gbps)
- **Position**: click a corner of the little screen
- **Size**: S, M, L, XL
- **Units**: Mbps or MB/s
- **Opacity**: 30% to 100%
- **Launch at login** and **Hide from Dock** (menu-bar only)

Closing the window keeps the meter running; click SpeedX again (Dock, Launchpad, Finder) to bring the window back. The speedometer icon in the menu bar has the same settings plus **Open SpeedX…**.

On macOS 26 and later the meter uses Liquid Glass; on macOS 14–15 it uses a frosted blur. The overlay is click-through: it never blocks what's under it, and it stays visible on every desktop and over full-screen apps.

## How it measures

- **Download / upload** is the Mac's real network traffic right now, read once a second from the kernel's interface counters (Wi-Fi, Ethernet, USB/Thunderbolt adapters). It generates no traffic of its own, so it shows what you're actually using, not your connection's maximum.
- **Latency** is one ping to `1.1.1.1` every 3 seconds.

## Build from source

```sh
./build-app.sh            # builds build/SpeedX.app (universal)
./build-app.sh --install  # also copies it to ~/Applications
./build-app.sh --release  # also makes .zip and .dmg for a release
build/SpeedX.app/Contents/MacOS/SpeedX --selftest
```

Needs Xcode or the Command Line Tools (Swift 5.10+). `scripts/make-icns.sh` redraws the app icon from code. `SpeedX --demo` plays made-up traffic, for screenshots; `SpeedX --hidden` starts with only the meter.

## License

MIT. See [LICENSE](LICENSE).
