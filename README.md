<p align="center"><img src="docs/icon.png" width="128" alt="SpeedX icon"></p>

# SpeedX

A free, open-source internet speed meter for macOS. A small Liquid Glass meter sits in a corner of your screen and shows, live:

- **↓ Download** speed
- **↑ Upload** speed
- **Latency** (ping), colored green / yellow / red
- A one-minute graph (in the Full and Tile styles)

And when you want to know what your connection can really do, one click runs a **full speed test** (Apple's or M-Lab's).

Pick the look you like:

| Compact (default) | Tile | Dial |
|---|---|---|
| <img src="docs/style-compact.png" width="260" alt="Compact meter"> | <img src="docs/style-tile.png" width="260" alt="Tile meter"> | <img src="docs/style-dial.png" width="260" alt="Dial meter"> |

There's also **Full**: the glass card with labels, big numbers and the graph.

Or pick the **Notch** style: on a MacBook with a notch, SpeedX can sit around it like a Dynamic Island, download on the left, upload and latency on the right. Hover it to open a small panel with the graph and a **Test** button. A running speed test shows its progress there, and the result slides out when it's done.

<p align="center"><img src="docs/notch.png" width="760" alt="SpeedX in the notch: the round dial on hover, and the dial with a finished speed test"></p>

It's native Swift/SwiftUI, has no dependencies and collects no data. (A speed test you start talks to the server you pick; see below.)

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
  - **Notch**: around the MacBook's notch, like a Dynamic Island (see below)
- **Position**: click a corner of the little screen (locked while the style is Notch)
- **Size**: S, M, L, XL
- **Units**: Mbps or MB/s
- **Opacity**: 30% to 100%
- **Launch at login** and **Hide from Dock** (menu-bar only)

## Speed test

The **Speed Test** tab (or **Test Internet Speed** in the menu bar) measures your connection on demand:

<p align="center"><img src="docs/speed-test.png" width="460" alt="A finished speed test"></p>

Pick an engine under **Test with**, then click **Start Test**:

- **Apple** runs `networkQuality`, the tool built into macOS, against Apple's servers. It uses several connections at once, so it shows the most your line can carry. About 35 seconds.
- **M-Lab** runs [NDT7](https://www.measurementlab.net/tests/ndt/ndt7/) against the nearest Measurement Lab server. It uses a single connection, like one download or one video call, so its numbers often come out lower than Apple's. About 25 seconds. **M-Lab publishes every test, including your IP address, as open data** ([their privacy policy](https://www.measurementlab.net/privacy/)).

You get:

| Field | What it means |
|---|---|
| **Connection** | Wi-Fi, Ethernet, cellular, and the interface (`en0`…) |
| **Download / Upload** | The speed the test reached, with the other unit underneath |
| **Latency** | Response time when the line is quiet |
| **Under load** | Response time while downloading (↓) and uploading (↑): how video calls and games feel when someone's busy. Good ≤ 100 ms, Fair ≤ 300 ms, Poor above |
| **Jitter & loss** | From 20 pings to `1.1.1.1`. Good under 10 ms and no loss, Fair under 30 ms and under 2% loss |
| **Wi-Fi link** | Signal (dBm, Strong ≥ −60, Fair ≥ −70, Weak below), band, channel, link rate, Wi-Fi standard and noise. On Ethernet: the link speed |

While a test runs the corner meter's latency reads **test**, and the menu-bar icon turns into a bolt. If you switch away, you get a notification with the result when it's done. The last 10 results are kept, and the window shows how the latest compares with the one before. On a metered network (a phone hotspot) SpeedX asks first, because a test can use a few hundred megabytes.

## In the notch

Choose **Notch** under Style (in the window, or **Style** in the menu-bar menu). Position is locked while it's on, because the notch is its own place; pick another style to move the meter to a corner again.

- **At rest**, black "ears" either side of the notch: ↓ download on the left, ↑ upload and a latency dot (green / yellow / red) on the right. It's solid black so it blends with the notch; Opacity doesn't apply there, and Size only nudges the text.
- **Hover** it and a round dial drops out of the notch (150 pt across): its ring fills with download up the left and upload down the right, with the latency on top, both speeds either side and a **Test** button in the middle. The small **Apple ⇆ / M-Lab ⇆** label under it switches the test engine; right-click the dial to open SpeedX. Move away and it closes. It never takes focus from the app you're using, and clicks go through it when it's closed.
- **During a speed test** the ring becomes a progress ring around the live speed and the phase, with **Cancel** below; the left ear shows a small progress ring and percentage, the right ear the live speed.
- **When a test finishes**, the dial drops out with the result (download, upload, latency and how it held up under load) for a few seconds, instead of a notification.
- **No notch?** On other Macs and external displays it becomes a small black pill at the top centre of the screen.

macOS has no Dynamic Island API, so this is a borderless window drawn over the notch. It may cover a menu-bar icon or two right next to the notch.

Closing the window keeps the meter running; click SpeedX again (Dock, Launchpad, Finder) to bring the window back. The speedometer icon in the menu bar has the same settings plus **Open SpeedX…**.

On macOS 26 and later the meter uses Liquid Glass; on macOS 14–15 it uses a frosted blur. The overlay is click-through: it never blocks what's under it, and it stays visible on every desktop and over full-screen apps.

## How it measures

- **Download / upload** is the Mac's real network traffic right now, read once a second from the kernel's interface counters (Wi-Fi, Ethernet, USB/Thunderbolt adapters). The meter generates no traffic of its own, so it shows what you're actually using, not your connection's maximum. Only a speed test you start sends test traffic.
- **Latency** is one ping to `1.1.1.1` every 3 seconds.

## Build from source

```sh
./build-app.sh            # builds build/SpeedX.app (universal)
./build-app.sh --install  # also copies it to ~/Applications
./build-app.sh --release  # also makes .zip and .dmg for a release
build/SpeedX.app/Contents/MacOS/SpeedX --selftest
```

Needs Xcode or the Command Line Tools (Swift 5.10+). `scripts/make-icns.sh` redraws the app icon from code. `SpeedX --demo` plays made-up traffic, for screenshots; `SpeedX --hidden` starts with only the meter.

Speed test from the terminal: `SpeedX --speedtest apple` (or `mlab`) runs one test and prints the results. `--speed-tab` opens the window on the Speed Test tab, and `--start-test apple|mlab` opens it and starts a test right away (without the metered-network question, since you asked for it).

For screenshots: `SPEEDX_ISLAND=open` holds the notch island open, `SPEEDX_ISLAND=result` shows the last test in it, `SPEEDX_NO_NOTCH=1` shows the pill that Macs without a notch get, `SPEEDX_OPEN_MENU=1` opens the menu-bar menu, and `SPEEDX_PRINT_MENU=1` prints it (with ticks and greyed-out items) and quits.

## License

MIT. See [LICENSE](LICENSE).
