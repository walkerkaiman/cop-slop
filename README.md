# Cop Slop

A 30A arcade chase. Survive, collect Brews and land tricks to build a bail fund.
Spend it on four tiers each of Engine, Handling, Armor and Getaway. Cash and
perks last through retries until the game returns to the title or idle demo.

## Build from source

Everything the game loads is in the repo (models, textures, audio, intro
clips, commentary). Only the engine and the exports are not. No Blender,
Python, FFmpeg or TTS is needed to run or export; those only regenerate art or
Host audio (`art/`, `bake/`) and the results are committed.

**Windows**

1. Install Git, then `git clone https://github.com/walkerkaiman/cop-slop.git` (or use the SSH URL if you have access) and `cd cop-slop`.
2. Download Godot 4.7.2 stable (standard build, not .NET) from godotengine.org.
   Create a `tools` folder in the repo and put the exe there as
   `tools\Godot_v4.7.2-stable_win64.exe`.
3. First run only: `tools\Godot_v4.7.2-stable_win64.exe --headless --path . --import`
   (a few minutes while it imports ~1000 files).
4. Play with `launch.bat`, or open the folder in the Godot editor and press F5.
5. To export a build: in the editor, Editor > Manage Export Templates >
   Download, then Project > Export > "Cop Slop Windows". Or from a terminal:
   `tools\Godot_v4.7.2-stable_win64.exe --headless --path . --export-release "Cop Slop Windows"`
   writes `build/windows/CopSlop.exe`.

**Linux**

```bash
mkdir tools   # put Godot_v4.7.2-stable_linux.x86_64 in it
tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . --import
./launch.sh
```

Known harmless import noise: the 40 legacy `assets/models/city_kit/*.glb`
reference a `Textures/colormap.png` that is not in the repo.

## Cabinet controls

Use a USB gamepad-style stick (left X/Y or D-pad). The south face button
(default index 0, override with `COPSLOP_BUTTON`) starts, confirms, skips the
bonus video and opens pause during play. No pointer needed. Press up for gas,
down for brake and left/right to steer. In pause, move vertically to Master,
then horizontally to set volume. The shop wraps above the first and below the
last row to GO RACING. Unattended menus return to the title after the idle
timeout (`COPSLOP_ATTRACT_S`, default 60 seconds).

Keyboard encoder: arrows or WASD + Enter. Space is handbrake during driving,
P/Esc pauses, R reseats (−4 condition) or retries from a result card.

## Balance and audio

The current run’s drunk-vision intensity drives the engine: up to +35% top
speed and +55% pull at 30 Brews, independent of purchased upgrades. No Brews
carry across runs. Each forward ramp entry gives a launch impulse (+11 m/s).
See `scripts/tuning.gd`. `user://meta_save.json` stores purchases and records,
not intoxication.

### Flight @ 88

Buy the Engine branch through Flight. Hold gas down a straight and the car
rotates at 88 mph. The wings deploy automatically. Steer left/right to bank,
up to climb, down to dive, and center to cruise. Hold down toward clear
pavement for a flared landing. Space cuts flight on a keyboard. The camera
follows pitch but keeps the horizon level. Rebuild the wing kit with
`bash art/blender/run.sh flight_kit.py`.

### Host performance

Host jokes are pre-rendered, audio only; dispatch retains its text. The two
city catalogs share takes. Direct each line separately using an expressive
instruction-following TTS voice: American male live motorsports play-by-play,
raspy baritone. Build anticipation fast, let the voice break upward into a
cheer on the action, then drop into an amused aside. Mic only. Vary the
emphasis to fit each call. Do not use plain Edge narration.

For a new recording pass, keep the two host pools in `data/commentary/*.json`
in sync. Save directed mono 24 kHz recordings as `<event>.<index>.mp3` (index
starts at zero) outside the Godot project. Run `uv run bake/render_host.py
<recordings-folder>` with a libvorbis-enabled FFmpeg on PATH. This masters
and checks the complete set before replacing the numbered in-game clips.
Reimport with Godot. The shipped Ogg files require no network or TTS service.

## Cabinet verification

- `art/probes/regress_idle.gd`: an abandoned run or shop (no stick or button
  for `COPSLOP_ATTRACT_S`, default 60 s) wipes the session and returns to the
  title; a held throttle or stick does not count as idle.

- `art/probes/regress_egg.gd`: buys the ultimates, reloads like GO RACING, and
  checks the unlock clip plays, does not repeat in the same session, and plays
  again after a title reset.
- `art/probes/regress_side.gd`: rolls a monster truck onto its side and roof
  and checks the car rights itself with no input (the cabinet has no R key).

`art/probes/flight_stick.gd` buys all four Engine upgrades, drives the synth
motorway from rest using joystick events, and checks launch, wing deployment,
bank, tracking, level flight, climb, dive and recovery. Run in a disposable
`XDG_DATA_HOME` (overwrites game progress), with `COPSLOP_FLIGHT_PROBE=1`,
`COPSLOP_NO_POLICE=1`, `COPSLOP_QUIET=1` and `--fixed-fps 60`. Add
`FLIGHT_LAND=1` for the sustained cruise, touchdown and relaunch path.

Use an isolated `XDG_DATA_HOME`: the probes start real new sessions. First run
`tools/Godot* --headless --path . --import`, then `tools/Godot* --headless
--path . -s res://art/probes/cabinet_loop.gd` to drive the complete controller
flow. Run `cabinet_voice.gd` without `COPSLOP_QUIET`, and `cabinet_speed.gd`
and `cabinet_ramps.gd` with `COPSLOP_QUIET=1`. For rendered loop screenshots
set `CAB_SHOTS` to an existing directory, omit `--headless` and pass
`--audio-driver Dummy`.

## Tests / probes (headless)

```bash
# contract tests
COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
  --script res://tests/rogue_save_test.gd        # rogue_save_test PASS
# ...same for rogue_perk_test, rogue_wreck_test, rogue_escalation_test

# whole-loop probe: bust -> shop -> buy -> measurably faster reload,
# HUD wallet chip, R-gating through the wreck death-slide
COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
  --script res://tests/rogue_loop_probe.gd       # ROGUE_LOOP_PROBE PASS

# autopilot regression drive (bar: zero SCRIPT ERROR lines)
COPSLOP_AUTO=1 COPSLOP_QUIET=1 tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path .
```

Locked perk ids (test contract): `v8_swap, nitro_injection,
forged_internals, sport_tires, race_suspension, all_wheel_drive,
reinforced_bumper, roll_cage, run_flats, loud_pipes, grease, ghost_run`
(ghost_run is special-cased in main.gd — one free box-in escape).
