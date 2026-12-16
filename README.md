<p align="center"><img src="img/header.gif" alt="Platy's Long Range LUAs: telemetry screens for long range FPV. preflt, QFlght and recovr running side by side"></p>

> **Fork of [platy4/platys-long-range-luas](https://github.com/platy4/platys-long-range-luas).** All the original scripts, the ideas behind them and the rest of this README are **PlatyFPV**'s work. This fork only adds the RadioMaster TX15 / color EdgeTX widget versions in [`tx15/`](tx15/WIDGETS). Go star the original.

**Use one, or all three.** Each script works on its own, but they're made to run together, well within the radio's Lua CPU and memory limits.

**All you need:** an ExpressLRS (CRSF) link, telemetry on in Betaflight or INAV (it is by default), and an EdgeTX radio with a 128x64 screen ([compatibility](#compatibility)).

## RadioMaster TX15 (color EdgeTX radios)

Color EdgeTX radios don't run telemetry scripts (`/SCRIPTS/TELEMETRY`); they run **widgets**. The [`tx15/`](tx15/WIDGETS) folder holds all four screens as widgets, redrawn for the TX15's 480x320 screen. Telemetry, home, arming and SD-save logic are unchanged, and Recovr's QR encoder is a byte-for-byte copy.

| Preflt | QFlght |
|---|---|
| ![Preflt on the TX15](img/tx15_preflt.png) | ![QFlght on the TX15](img/tx15_qflght.png) |
| **WFlght** | **Recovr** |
| ![WFlght on the TX15](img/tx15_wflght.png) | ![Recovr on the TX15](img/tx15_recovr.png) |

**Install**

1. Copy the folders in `tx15/WIDGETS/` to `/WIDGETS/` on the SD card, so you end up with `/WIDGETS/PREFLT/main.lua`, `/WIDGETS/QFLGHT/main.lua`, `/WIDGETS/WFLGHT/main.lua` and `/WIDGETS/RECOVR/main.lua`.
2. Discover the sensors as described in [Install](#install) below.
3. In the screen setup, add a main view with the one-zone layout. To use the whole 480x320 screen, turn off Top bar, Sliders, Trims and Flight mode. With the top bar on you get a 480x275 zone, which also works. Then use Setup widgets to pick Preflt, QFlght, WFlght or Recovr. You can also put a widget in any zone and open it with the widget's Full screen option.
4. A widget placed on any of the model's main views keeps running in the background, so Recovr keeps the last fix even when another view is showing.

**Differences from the B&W scripts**

- Bigger fonts everywhere. The QR is drawn at 8 px per module (264 px square).
- The attitude is in color. `SKY` and `GND` at the top of QFlght and WFlght set the colors; black and white give the original look.
- The layout follows the zone: the full screen down to about 300x200, and a short text summary in smaller zones.
- Recovr saves to `/WIDGETS/RECOVR/recovr.dat`. The `OLED` setting is gone because the QR is always dark on light.
- Needs EdgeTX 2.11 or newer (the TX15 ships with 2.12+).

**Testing so far:** not yet run on a radio. The screenshots come from a desktop harness that runs the widgets against a mock of the EdgeTX 2.12 color LCD API, using EdgeTX's own fonts and its line and triangle fill algorithms. The harness covered 216 scenario and zone combinations, including no data, a 3 km flight, link loss, a reboot with a saved fix and worst-case value widths. Every QR it rendered decodes (checked with `zbarimg`).

## The idea

- **Only what matters.** Each screen shows what you need at that moment of the flight. No menus, no pages, no bloat.
- **Raw values, no verdicts.** Values are shown as the flight controller sends them. The scripts never guess a cell count or say "ready". You decide.
- **One flag, everywhere.** The top left corner tells you if telemetry is arriving: `LQ 96` in plain text means it is; `LOST 2m05s`, `NO DATA` or `SAVED 14:32` inverted means it isn't. The last packet always stays on screen.
- **Light enough to forget.** Measured and optimised to run in the background all the time, so recovr's QR code is there the day you need it, even after the radio was switched off. Lua runs below the mixer in EdgeTX, so the scripts can never delay your sticks.

## Preflt: before take-off

Before any long-range flight, check your radio link, batteries and GPS status on one screen.

![preflt](img/annot_preflt.png)

![preflt: no data, GPS locking, lost](img/preflt.gif)

## QFlght and WFlght: in the air

Mostly a rescue screen. If you lose video, you can still watch how RTH is doing, or fly home IFR from it.

![QFlght](img/annot_flight.png)

![QFlght: no data, turning home, lost](img/flight.gif)

**Quad or wing.** The two differ only in where the ground's edge sits: about 30° nose down for a quad's cruise (QFlght), level for a wing (WFlght). Two scripts rather than a setting keeps each as light as possible, and you pick per model.

![QFlght vs WFlght](img/horizon.png)

**How fast the horizon moves.** The screens read telemetry every 0.2 s, so 5 fps is the ceiling; the real limit is the ELRS telemetry ratio.
- On **Std**, a new attitude gets through only every 5 to 8 s.
- For a live horizon: 500 Hz at 1:8, 250 Hz at 1:4 or 150 Hz at 1:2 (4 to 5 fps). The cost is stick updates: at 1:4, one packet in four is telemetry.

![QFlght and WFlght refresh per ELRS packet rate and telemetry ratio](img/fps.png)

<sub>INAV sends baro altitude too (about 15 % slower); without GPS it's about 30 % faster.</sub>

## Recovr: when there's no hope left

Everything you need for the recovery hike: distance and direction from take-off, altitude relative to take-off, and a QR code of the last GPS fix that opens Google Maps.

![recovr](img/annot_recovr.png)

![recovr: no data, flying out, saved after a reboot](img/recovr.gif)

Built to work when everything else has failed:
- **Lives in the background.** Open it after the crash: it has been tracking all flight, as long as it's set as one of the model's telemetry screens.
- **Survives a reboot.** The last fix is saved to the SD card. After the radio is switched off and on, it shows `SAVED` with the time of the save, until the next quad links.
- **Scans in sunlight.** High error correction QR code, with the raw coordinates right beside it.

## Install

![Copy the scripts: plug the radio in by USB, pick USB Storage (SD), copy the .lua files to /SCRIPTS/TELEMETRY/](img/install_1.png)

![Discover the sensors: Model > Telemetry, aircraft powered and GPS locked, Discover new](img/install_2.png)

![Pick the script: Model > Display, set a screen to Script, pick the script; it runs in the background while the model is selected](img/install_3.png)

**Settings** are at the top of each script. The ones you may want to change, both in recovr:

| Setting | Default | What it does |
|---|---|---|
| `OLED` | `true` | `false` on radios with a classic LCD, so the QR's dark modules draw dark |
| `SAVE_FILE` | `/SCRIPTS/TELEMETRY/recovr.dat` | Where the last fix is saved. `nil` turns saving off |

## Compatibility

**ExpressLRS** (CRSF telemetry) with **Betaflight** or **INAV**. **EdgeTX** 2.9 to 2.11 tested (Lua 5.2 and 5.3); 2.12 should behave like 2.11, the 3.0 release candidate is untested. A missing sensor leaves its field blank; the rest of the screen keeps working.

Every EdgeTX radio with the 128x64 screen layout should show the scripts pixel for pixel, OLED or LCD (set `OLED = false` in recovr on an LCD).

| Brand | Confirmed working (same chip as the T20 V2) | Should work, untested (older chip, EdgeTX 2.11 max) |
|---|---|---|
| Jumper | T20, T20 V2, T-Pro V2, T-Pro S, T14, T12 MAX, Bumblebee | T12, T-Lite, T-Pro (first version) |
| RadioMaster | Boxer, Zorro, Pocket, TX12 MKII, GX12, MT12 | TX12 (first version), T8 |
| FrSky | QX7 Access (X7 Access) | QX7, X9 Lite, X9 Lite S, X-Lite, X-Lite S |
| iFlight | Commando 8 | |
| HelloRadioSky | V14, V14 LCD | |
| BETAFPV | NexRadio 14 (EdgeTX 3.0, untested) | LiteRadio 3 Pro |

**Not supported:** TBS Tango 2 and Mambo (no EdgeTX build); FrSky X9D, X9D Plus and X9E (212x64 screen).

## Inspirations and optimisations

The scripts grew out of [INAV LuaTelemetry](https://github.com/iNavFlight/LuaTelemetry) (QFlght) and [alufers' EdgeTX GPS QR code](https://github.com/alufers/edgetx-gps-qrcode) (recovr). Both inspired the idea and the code; credit goes to their authors.

Both scripts of each pair ran the same 15-minute flight under real Lua 5.2. CPU is Lua instructions per 50 ms cycle, memory the peak Lua heap; bars to scale.

### QFlght vs INAV LuaTelemetry 1.7.5, Pilot (glass cockpit) view

![QFlght vs INAV Pilot](img/flight_vs_inav.png)

Not a fair fight: the glass cockpit is a small part of INAV LuaTelemetry, which has several views, a menu, settings, alerts, voice callouts and support for many radios. It still shows how much lighter the bare minimum I use in the air can be.

### recovr vs GPS QR 1.0.0

![recovr vs GPS QR](img/recovr_vs_gpsqr.png)
