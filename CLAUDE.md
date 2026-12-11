# CLAUDE.md — Sepia Summit

Context for Claude Code working in this repo. Read this first.

## What this is

Sepia Summit is a Rainmeter-style desktop "rice" for KDE Plasma 6 on Linux, built for the
owner's (NexusKiwi) PC and shared with friends. It has these parts:

1. **Wallpaper** — a procedural sepia mountain range (`tools/make_wallpaper.py`), rendered
   for dual, ultrawide and single screens from one shared "world", so every size shows the
   same mountains. Each image also has a `_front.png` cut-out of the nearer ridges.
2. **Hardware panel** — a Plasma desktop widget (`plasma/hardware/com.nexuskiwi.sepiahardware`, replaced the old
   conky panel on 2026-12-10) at the top right of the rightmost monitor. Fast numbers come from ksystemstats through
   `org.kde.ksysguard.sensors` `Sensor { sensorId; updateRateLimit }` (CPU per thread, GPU, memory, disk rates,
   network); `contents/code/sepia-hardware.py` (stdlib) does `info` (runtime detection: CPU model/threads, kernel,
   network adapter, system disk, mounted drives, GPU name) and `live` (top processes from /proc deltas, drive usage,
   NVMe temps, weather straight from weather.json; no GPU fan since 2026-12-10: nvidia-smi cost ~50 ms CPU a second). Sensors
   every 500 ms, helper every 1 s. Bars have no Behavior (a 400 ms glide on 500 ms updates redrew the monitor nonstop). `plasma/apply-hardware.sh` installs/places it and retires conky (files to backups/conky-*).
3. **Live wallpaper** — a Plasma 6 wallpaper plugin (`plasma/wallpaper/com.nexuskiwi.sepiasummit`)
   that draws the wallpaper → full-width audio bars → the ridge cut-out, so the
   visualiser rises from the valley behind the mountains. A small local service
   (`plasma/sepia-cava-server.py`, run by `sepia-cava.service`) runs CAVA and serves
   its levels on `127.0.0.1:37421`. The QML polls it 10 times a second while sound plays (bars glide 100 ms, one
   poll interval, and blend with their neighbours, binomial 1 4 6 4 1 ×1.15). After silence it sends `?wait=25`: the
   server holds the request until a frame with sound arrives, so nothing polls while it's quiet. The glow layer only
   exists while sound plays.
4. **Weather + day/night** — `plasma/sepia-weather.py` (stdlib, Open-Meteo, run every 10 min by
   `sepia-weather.timer`) writes `~/.cache/sepia-summit/weather.json`. The hardware panel shows it under
   the date. It also writes `weather.qml` (a QtObject holding the same JSON) that the wallpaper
   loads with a Loader: the lock screen blocks **all** network access, even 127.0.0.1 (so the audio
   bars never move there), and XHR can't read files, but loading local QML works. The QML computes the sun's elevation itself from the cached
   lat/lon (so DST/seasons need nothing), draws cloud banks/overcast inside the `_sky.png` mask (exact,
   from the generator; loaded at half resolution), plus low banks in front of the far peaks (unmasked, under the
   front cut-out), and light/stars/fog/rain/snow above the ridges. Banks (`bank1..6.png`, 4 shapes, flat-shaded)
   fade in at golden-ratio-spread cover thresholds. Nothing moves on a timer: clouds, mist and trees are still (the
   old `drift` timer is gone). The location lives only in
   `~/.config/sepia-summit/weather.json`, never in the repo (it's public).
5. **Seasons** — season from the date and hemisphere (`yearPhase` 0 = midsummer, mid-Jan south /
   mid-Jul north). Snow = the wallpaper brightened through `_snow.png` (alpha = how early a spot gets
   snow) with `maskThresholdMin = 1 - snowShown`; the snow mask and its layer are only loaded while snow shows. Trees (`contents/code/scene.js`, generated in world
   units by make_wallpaper.py from the same ridge lines) are drawn from the `trees.png` sprite sheet,
   cross-fading season columns, leaning with the wind (no sway). Fireflies/leaves/spindrift are a
   second ParticleSystem; the moon is computed (low precision) and drawn on a Canvas.
6. **Sun, eclipses, meteors** — the images have no sun (`make_wallpaper.py --painted-sun` restores the
   old one); the QML places `sun.png`/`sunglow.png` and the moon by azimuth/altitude (`skyX`/`skyY`:
   facing the equator, ±90° = ±1.6 world units). `sepia-weather` embeds a Meeus-based sun/moon model
   (checked against the 2024-04-08 and 2025-03-14 eclipses) and caches `eclipses` (per-minute samples
   of the moon's offset from the sun in sun radii, or the shadow's offset from the moon in moon radii)
   and `meteors` (current shower: rate seen from here, radiant alt/az). The QML interpolates samples.
7. **Glass** — the dock and popups are frosted by KWin (the style's `translucent/` SVGs from
   `tools/make_plasma_style.py`: panel 0.42, dialogs 0.41 to match the desktop cards' 105/255, 1.5 px cream
   edge, KWin blur strength 11, noise 3). Desktop cards (the hardware panel) get live glass from the wallpaper: it
   exposes `sepiaGlass`, one MultiEffect blur (blurMax 10, brightness 0.05) of a quarter-resolution
   ShaderEffectSource of `scene`, and `sepiaGlassScale` (0.25). Both are `visible: false`, so they cost nothing
   until a card's ShaderEffectSource samples them; each card copies its `sourceRect` (scaled by 0.25), upscales
   it and masks the rounded corners (mask-only MultiEffect). One small blur per screen instead of a full-size
   blur per card: live every frame and cheaper than the old per-card blur at 10 fps (whole plasmashell
   ~41% of a core vs ~45%). On any other wallpaper the cards fall back to blurring
   `Plasmoid.containment.wallpaperGraphicsObject` themselves (blurMax 40) at 10 fps via `scheduleUpdate()`.
   The wallpaper's old glass-behind-conky layer and its `Glass` setting were removed with conky.
8. **Dock + icons** — vertical floating dock on the left edge (apply-dock.js, `@LAUNCHERS@` from
   install.sh: default browser, Dolphin, Konsole, Steam, Discord, Claude), then the tray (arrow only,
   `scaleIconsToFit=false` so it stays small), the volume and network applets, and one
   `com.nexuskiwi.sepiatrayitem` per running tray app in `@TRAY_BUTTONS@` (OpenRGB): it finds the SNI
   item by Id over D-Bus. Clicks go through the dock's own systemtray applet (found in
   `Plasmoid.containment.applets`; its `activate`/`openContextMenu(source, pos, item)` pass a Wayland
   activation token and draw the app's dbusmenu — a bare ContextMenu call does nothing for Qt apps).
   Left click first picks the `leftClick` menu entry by label (default "Show/Hide": OpenRGB ignores
   Activate), falling back to a plain tray click. `plasma/icons/sepia-summit` is an icon theme
   with only those apps, the drawer's `sepia-app-grid`, and audio/network status icons (plain and
   `-symbolic`, from make_plasma_style.py; the style's `icons/*.svg` hold the same drawings), inheriting
   the previous theme. Dock layout version lives in `~/.local/share/sepia-summit/dock-version` (3).

`install.sh` sets up everything and is safe to re-run. `README.md` is the user-facing doc.

## Owner's machine (primary target)

- **OS**: Bazzite (Fedora Atomic, immutable). KDE Plasma 6 on Wayland. Packages are added
  with `rpm-ostree install …` and need a reboot. Don't suggest `dnf install` on the host.
- **Hardware**: Ryzen 7 5800X (16 threads, `k10temp` sensor), RTX 3070 (nvidia-smi on the
  bazzite-nvidia image), 32 GB RAM, B550M board, NVMe storage, **two monitors**.
- The user's home data lives in `/var/home`, so the panel's storage section uses that path.

## Status

Installed and working on the owner's machine (Plasma 6.8, Wayland, `plasmalogin`). A fresh install
from a clean clone was tested on 2026-11-24, starting from the original desktop.

- Not tested: other hardware, single or ultrawide monitors, or the Sleep button.
- **Known issue:** light rays occasionally fan out from a monitor's top-left corner, sometimes blue
  or green. Bars shorter than their width are now hidden as a possible fix, but the cause is
  unconfirmed because stress tests never reproduced it. If it returns, replace the bars with one shader.

### Things that bite on real Plasma
- `systemctl --user restart plasma-plasmashell` kills anything in the shell's cgroup, so the drawer
  launches apps in their own scope. It also has a limit of 3 starts a minute: run `reset-failed` first.
- On a new dock, Plasma overwrites `AppletOrder` while adding widgets, so apply-dock.js runs twice.
- Set the accent **before** `plasma-apply-colorscheme`, which bakes the current accent into the scheme.
- The tray arrow is the `arrow-up-symbolic` icon, so editing the Plasma style's arrows does nothing.
- Qt ImageParticle draws every particle as a square of `size`, so sprites must be square (a tall rain
  streak image became bright blobs). Weather effects must stay faint: the owner found bright,
  dense particles painful. Use `sepia-weather preview …` and screenshot, and keep previews short.
- In Span mode (lock screen) each monitor's wallpaper instance draws only its slice of a shared
  desktop. Anything spread across the sky (clouds, stars) must be laid out over `sliceX/sliceW`,
  not `width`, or each monitor shows a copy of the same sky.
- MultiEffect's mask spread is centred on the threshold: threshold 0 with spread 0.3 lets ~50% of
  the masked-out area through (clouds showed over the peaks). Use threshold 0.5 for binary masks.
  Brightness alone is fine on a masked MultiEffect; contrast/saturation left dark smudges.
- A Loader reloading a new URL that resolves Ready again doesn't emit statusChanged: use `onLoaded`.
- Weather/season effects are tuned to be faint (see above). Spindrift and fireflies use big,
  very low-alpha particles; small bright dots read as sparkles.
- There is no `qml` runner on the host; test QML by installing and restarting plasmashell.
- `console.log` from the wallpaper doesn't reach the journal; `console.warn` does.
- Desktop widget positions: Plasma ignores the scripting geometry setter and writeConfig until it restarts,
  sometimes ignores `addWidget(x, y, …)` too, and moves a widget that would overlap another. Place by adding it,
  then writing `ItemGeometries-WxH`/`ItemGeometriesHorizontal` in `[Containments][N]` with plasmashell stopped
  (apply-hardware.sh asks for a short height: Plasma grows it to the card's minimum height, never shrinks it).
  Positions snap to 16 px, so cards sit 4 px inside their applet to be 36 px from the screen edges.
- Monitors powered off at night (DP = hotplug) can shove desktop cards: 2026-12-12 the right monitor woke 2.7 s
  before the left, and Plasma moved the hardware card to 1312,32 and the media card to 2080,1008 (home: 2112,32 /
  2112,1008). Not reproducible with `kscreen-doctor output.DP-n.disable/enable` (either monitor alone); Plasma
  refuses to disable both. Fix positions with plasmashell stopped (see above).
- In widget QML: Item has FINAL `left`/`right` properties (don't name aliases that); grouped access through an
  alias to an inline-component type fails; a centred Text wider than its ColumnLayout widens the whole column
  (fillWidth + elide); a trailing `Item { Layout.fillHeight: true }` still adds one `spacing`.
- Qt's 7.3 pt matched conky's 8 pt small print.
- The weather timer runs `sepia-weather refresh`, which leaves a preview alone for 15 minutes (a
  plain `fetch` replaced previews mid-eclipse).
- `pkill -f` with a pattern that also appears in your own shell command kills that shell (exit 144).
- Never pause a ParticleSystem the moment its effect ends: `running: false` freezes particles in flight
  (rain hung in the air after a shower). Disable the emitters, keep running for the longest lifeSpan, then pause.
- **Idle cost:** any running animation, at any rate, keeps the GPU out of its idle clock (2026-12-10: 45 W vs 27 W
  idle). A 15 fps drift timer cost as much as 144 fps. Things that kept it busy: the drift timer; a Behavior whose
  target crept every minute (yearPhase from the minute → the 30 s snowline fade restarted each minute; now whole
  days); a glide as long as the update interval (hardware bars); an infinite pulse (the owner's personal backfill card dot,
  now a 1 s Timer blink). Find the culprit with `QSG_RENDER_TIMING=1` (`systemctl --user set-environment`, restart plasmashell,
  count `window 0x…` lines per window) and a 2 s plasmashell CPU time series (periodic bursts = a restarted fade).
- Spring pollen was removed 2026-12-12: an all-day particle system kept the GPU off its idle clock
  (49 W vs 27 W, plasmashell ~37% of a core) for barely visible specks. Any always-on daytime effect costs the same.
- `contents/ui/CoverWatch.qml` (loaded by a Loader, so the lock screen just lacks it) uses TaskManager to report a
  fullscreen or ≥85 % window on this monitor; `screenCovered` pauses particles (`paused`, not `running: false`),
  twinkle, meteors, lightning and the visualiser poll. Day/night (once a minute) and eclipses keep going.
- Plasma style frames: lay the 9 pieces out edge to edge (Breeze-style, corners R, edges 32 long), use
  `hint-stretch-borders`, and draw the edge line as a *filled* band, not a stroke. Gaps between pieces,
  tiled translucent edges, or a stroke's half-width overhang all showed up as light seams in the dock.
- `Plasmoid.activated` fires twice per shortcut press (the drawer debounces it). To open the drawer for a
  screenshot, give it a temporary global shortcut, then `invokeShortcut "activate widget <id>"` on
  `/component/plasmashell` (kglobalaccel only knows widgets that have a shortcut).

## Repo layout

```
install.sh                    installer (bash, set -euo pipefail; env overrides PANEL LIVE DOCK THEME LOCK PLACE)
plasma/hardware/…/            hardware panel widget (contents/ui/main.qml, contents/code/sepia-hardware.py)
plasma/apply-hardware.sh      installs + places the panel, retires conky from older installs
cava/config                   sepia colours for terminal cava
plasma/wallpaper/…/           Plasma 6 wallpaper package (metadata.json, contents/ui/main.qml,
                              contents/ui/config.qml, contents/config/main.xml)
plasma/sepia-cava-server.py   CAVA → localhost HTTP (stdlib only, 127.0.0.1 only)
plasma/sepia-cava.service     systemd --user unit (ExecStart=%h/.local/bin/sepia-cava-server)
plasma/set-wallpaper.js       plasmashell evaluateScript: picks images per screen (@WPDIR@ @LIVE@)
plasma/apply-dock.js          plasmashell evaluateScript: vertical glass dock on the left monitor, hides desktop icons
plasma/icons/sepia-summit/    icon theme (index.theme Inherits=@INHERITS@ filled by install.sh)
plasma/drawer/…/              app drawer plasmoid (contents/code/sepia-drawer.py lists and launches apps)
plasma/theme/sepia-summit/    Plasma style (generated SVGs; don't hand-edit, rerun make_plasma_style.py)
plasma/colors/                app colour scheme
konsole/                      Konsole profile and colour scheme
plasma/sepia-weather.py       weather fetcher + `preview` (installed as ~/.local/bin/sepia-weather)
plasma/sepia-weather.{service,timer}  10-minute refresh
tools/make_wallpaper.py       generator (numpy + Pillow). --seed, --split, --only, --masks-only (_sky/_snow
                              masks + scene.js; the images themselves stay bit-identical)
tools/make_weather_assets.py  cloud bank/stratus/rain/snow/sun/sunglow/tree/leaf sprites → plasma/wallpaper/…/contents/images
tools/make_icons.py           cream line app icons → plasma/icons/sepia-summit (stdlib)
tools/make_plasma_style.py    glass frames, tasks highlights, audio/network icons → plasma/theme/sepia-summit
                              and plasma/icons/sepia-summit/scalable/status (stdlib)
plasma/trayitem/…/            dock button for a StatusNotifierItem tray app (code/sepia-trayitem.py via gdbus)
wallpapers/                   generated PNGs (+ _LEFT/_RIGHT halves for dual, + _front cut-outs,
                              + _sky masks: white with alpha = open sky, because MultiEffect masks by alpha,
                              + _snow masks: alpha = snow level)
docs/screenshots/             real README captures (hero, panel, gallery); LAN IP blurred, no personal widgets
```

## Design language (keep consistent)

| role | hex |
|---|---|
| darkest / panel background | `#1c120c` (cards at alpha 105/255 over glass) |
| dark base | `#4a3221` |
| dim labels | `#b89b7c` |
| tan accent / headings | `#c4a074` |
| values | `#e4cca2` |
| cream text / bars | `#f5e8ca` (bars `#f5e6c8`) |
| warning | `#d9822b` |

- Fonts: Noto Serif for the clock and date (light / italic), Noto Sans Mono for stats, Noto Sans
  bold with letter spacing for section headings.
- Layout: apps and the dock on the **left** (left monitor), widgets on the **right** (right monitor).
- Wallpaper: tallest peak on the left, calmer sky on the right for the widgets. The sun is live.
  Valley line for the default `--split 3` is about 0.79 of the height, so the plugin baseline defaults to 80%.

## Roadmap (agreed with the owner, not built yet)

1. **Visualiser placement** — dual screens already use the right monitor only (per-screen
   `Visualiser` setting). Still to add: a choice of which monitor.
2. ~~**Lock screen**~~ — done. The greeter gives every monitor the same wallpaper config, so with two
   monitors and LIVE=1 it uses the plugin's `Span` mode (dual image, each monitor shows its slice from
   `Screen.virtualX`, bars on the rightmost only). Otherwise the single-screen image. Preview without
   locking: `/usr/libexec/kscreenlocker_greet --testing` (kill it afterwards).
3. **Login screen** — the owner's machine uses **Plasma Login Manager**: Breeze only, but set its
   wallpaper (maybe even the live plugin). If **SDDM**: a full custom `sepia-summit` SDDM theme.
   Bazzite is immutable, so themes go in a writable location; check the Bazzite docs.
4. ~~**Moving sun**~~ — done (with eclipses and meteor showers).
5. **Splash screen** — custom Plasma splash (the peak fading in on the sepia sky).
6. The friend's machine may have different hardware. The hardware panel now detects thread count, GPU
   (ksystemstats covers NVIDIA and AMD), drives and network at runtime; untested on non-NVIDIA hardware.

## Conventions

- Keep install.sh idempotent and non-destructive. Back up user configs before overwriting
  (as done for cava). Never delete user files.
- Don't add heavy dependencies. Python stdlib only for anything installed on the host;
  numpy/Pillow are fine for the generator, which can run in a distrobox.
- Regenerating wallpapers changes about 90 MB of PNGs. Only commit them when the art actually changes.
- README images are real captures only (no mock-ups left). If a mock-up is ever needed, label it as one.
- README screenshots are real captures in `docs/screenshots/` (full native resolution, JPG q88). Shoot them with `sepia-weather preview …` and KWin Show Desktop (`qdbus-qt6 org.kde.KWin /KWin org.kde.KWin.showDesktop true`), blur the panel's LAN IP, never show the location (the panel's sunrise/sunset and high/low reveal it: a preview only neutralises sunrise/sunset and adds "(preview)" to the label, so also overwrite label/temp/feels/max/min/rain_chance/wind in the cached weather.json; the panel re-reads it every second). Show Desktop didn't hide Konsole: minimise windows with a KWin script instead, keep the owner's personal desktop widgets (Hue light, etc.) out of shots: they aren't part of the kit. Back up the appletsrc, remove them by script, shoot, then restore the file with plasmashell stopped, then `sepia-weather fetch`.
  Real screenshots from the owner's desktop are welcome.
- Remote: `github.com/NexusKiwi/Sepia-Summit` (branch `main`). The repo is public, so commit as
  `NexusKiwi <NexusKiwi@users.noreply.github.com>`.
