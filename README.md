# Cop Slop

A 30A arcade chase. Survive, collect Brews and land tricks to build a bail fund.
Spend it on four tiers each of Engine, Handling, Armor and Getaway. Cash and
perks last through retries until the game returns to the title or idle demo.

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

Host jokes are pre-rendered, audio only; dispatch retains its text. To change
lines, edit the matching host pools in both `data/commentary/*.json` catalogs
and run `python3 bake/render_host.py` with edge-tts and a libvorbis-enabled
ffmpeg on PATH. Only the bake needs network access. Reimport with Godot after
baking. The shared numbered Ogg clips and their `.import` files ship with the
game.

## Cabinet verification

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
