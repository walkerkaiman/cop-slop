# Cop Slop — Locked Design (grill output, 2026-11-26)

> **SUPERSEDED 2026-11-27:** single-session chase replaced by the roguelike
> loop — see `.hermes/plans/roguelike/` (gates 1-4 approved). Mode B
> (THE INTERVIEW) and the original cop-slop repo were deleted by owner
> order, no archive. Kept as history of the chase design + locked decisions.

Personal-project GTA-style chase game. Score = seconds survived before police catch you.
Tone = chase-watch YouTube culture (PayMoneyWubby watches, Midwest Safety dispatch,
Florida/Michigan chase pipeline). Not for release — licensing is non-binding, comedy is core.

## Locked decisions

1. **Perspective:** Third-person 3D, behind-the-car chase cam.
2. **Map source:** OpenStreetMap via Overpass API, downloaded once at build time,
   baked into static city data. Not Google/Mapbox (license-hostile; irrelevant anyway
   since personal, but OSM is the only free source with roads AND building footprints).
3. **City v1: Tampa**, play zone = ~6x10 km baked rectangle: downtown Tampa + Ybor +
   Westshore + I-4 corridor east toward the Airport. Single scene, NO streaming/tiles.
   I-4 is the speed playground; its geometry is a content asset (genre in-joke).
   Exact bbox chosen at bake time. Verify OSM coverage counts when bake runs.
4. **Bridges elevated:** bake honors `bridge=yes` / `layer` / `tunnel` tags. Overpass,
   ramps, and I-4 elevated sections come out multi-level. Flattening = murder. Spiciest
   part of the bake pipeline; handle first.
5. **Driving model:** Godot `VehicleBody3D` raycast vehicle, tuned ARCADE (fat grip,
   snappy steering, top speed clamped ~160–180 mph). Inputs: throttle, brake/reverse,
   steer, handbrake. No gears, no clutch, no tuning menu. Handbrake = chaos button
   (spin-outs, PIT moments, emergent comedy).
6. **Police AI:** A* over the OSM road graph. Bake emits `road_graph.json`
   (junction nodes + edges + speed limits) alongside road meshes. No NavigationServer
   navmesh. Two roles:
   - **Pursuers:** A* toward player's PREDICTED position (pos + vel * ~1.5s). Never
     disengage.
   - **Cutters:** A* to a point ahead on player's likely path (exits/intersections),
     park across it. PIT setup / highway shut-down drama.
   - **Spike strips + ramp crawl:** scripted phase events, not AI. Spikes = big
     `condition` hit (blowout), fires commentary.
   - Cops stay ON roads (road-locked). Player jaywalking (parks, lots, medians) is the
     fun asymmetry.
   - Cluster clipping mitigation: steering-level separation forces, pushy cop collision
     shapes. Cops crashing comedically = feature; tumbling every frame = bug.
7. **Bust condition ("caught"):** box-in timer — 2+ cop cars within ~15 m while player
   speed < ~15 mph, held ~3 s. Breaking speed resets it (comeback mechanic). Idling to
   cheese is impossible (stopped car + cops = timer fills fastest). Ways to die all
   feed this one timer: PIT'd/spun, rammed to stop, coward's park.
8. **BUSTED setpiece:** rip-out, GTA style. World freezes/fades, camera dollies from
   chase cam, cop pawns exit, grab/yank animation, player = RAGDOLL sack, BUSTED title
   card + sirens/dispatch yelling, then live LLM roast reads over it. ONE skeleton cop
   rig reused for every bust type (only character animation asset in the game; buy/find
   rigged pawn or crudest blocky one). No foot chase, no bespoke choreography variants.
9. **Escalation:** purely time-keyed stage ladder (score IS time; difficulty is its twin).
   No wanted-star UI, no crime/behavior points.
   - 0:00–1:00 — 1–2 pursuers
   - 1:00–2:30 — 3–4 pursuers, cutters on (first PIT attempts)
   - 2:30–4:00 — spike strips on player's road, paired cutters
   - 4:00+ — coordinated shut-downs (cutters ahead + pack behind); density creep
     every ~90 s.
   Stage transitions are also commentary cue points. Helicopter: at most a decorative
   tension light, never a road-ignoring entity.
10. **Damage:** ONE scalar `condition` 100→0, drained by impacts ∝ collision speed.
    One degradation curve: top speed + grip sag; <50% steering wobble/pull;
    **floor-clamped at ~50% top speed** (drivable wreck, never a crawl). Spikes feed
    the same scalar. No repair ever (condition is a hidden second clock). No HUD bar —
    visuals are the gauge: light smoke → heavy smoke → sparks, trailing bumper, flat
    wobble. Condition thresholds fire commentary. No subsystem meters, no mesh
    deformation (dents = particles + detached parts).
11. **Commentary system:** event-driven, pre-baked offline. Event taxonomy (speed
    milestones, first PIT, spikes, off-road, box-in close, stage transitions, condition
    thresholds, bust) → LLM drafts 5–10 lines/event in chase-watch voice → user curates
    → batch TTS to .ogg → game picks random on event. Zero runtime LLM for events
    (timing is the joke; latency kills it). TWO layers, GTA-radio style: hype "chase
    watch host" + fake dispatch chatter ("he's reached 120, he's reached 120") —
    dispatch doubles as HUD/escalation feedback.
    EXCEPTION: live LLM writes a per-run ROAST at game over ("6m12s, died doing 97 into
    a Dollar General parking lot") + TTS. Zero timing pressure, makes death funny,
    drives replays.
    Line pools keyed by EVENT; city-specific strings in a per-city data file.
    Real YouTube clips only as short non-synced stingers, never as spine.
12. **Art style: material-realistic, not model-realistic.** "Footage," not "sim."
    - Buildings: extruded OSM footprints + CC0 scan PBR (ambientCG/Poly Haven: asphalt,
      concrete, stucco, glass, brick), tiled per building, facade atlases for mid-rises.
    - Light: real HDRI sky (Florida dusk/overcast) + volumetric fog; hazy horizon.
    - Vehicles: CC0 car models (Quaternius packs, Sketchfab CC0 interceptors); wheel
      rigging to VehicleBody3D is the only annoying part.
    - Rooftop scatter (HVAC, vents, chain-link) = highest-yield trick for chase-cam
      angle. Palms: CC0, procedural scatter, DESTRUCTIBLE (median-climp comedy).
    - Dashcam post stack ON FROM DAY ONE: color grade (blown highlights), film grain,
      slight motion blur, chromatic aberration, vignette. All screenshots evaluated in
      final tone.
    - Traffic: simple road-graph A* cars at/below speed limits = obstacles, share the
      cop pathfinding system.
13. **Session shape:** 3–8 min runs then endless density creep. Score attack with a
    chase skin: roast + best-time screen, "one more run" is the whole loop. NO
    campaign/missions/garage.
14. **Platform/input:** desktop PC (Godot 4.x on this box, Linux). Keyboard first
    (WASD/arrows + space handbrake); gamepad = trivial Godot input-map addition.
    NOTE: Godot 4.7 binary from Telescope setup is gone from ~/Downloads; re-download
    a Godot 4.x stable at build time.
15. **Multi-city:** bake pipeline takes `(city_name, bbox)` args from day one; v1
    ships Tampa only. Commentary city-flavor externalized per decision 11. Future:
    Detroit/Orlando/Houston = re-bake + re-tune lines.
16. **Iteration doctrine:** gameplay WILL evolve through play. Architecture serves
    fast feel-iteration: tunable resources for all physics/stage/damage numbers,
    hot-reload-friendly systems. Vertical slice first (greybox playable chase) before
    any art polish.

## Invariants (don't violate while iterating)
- Score = survival time; difficulty = time-keyed stages. No behavior-based wanted levels.
- One bust condition (box-in timer). No health-death, no foot chase.
- One damage scalar, floor-clamped.
- Cops road-locked; player not.
- Commentary: event pool baked, roast live.
- City data = OSM bake, single static scene per city.

## Mode B — "THE INTERVIEW" (LOCKED via grill 2026-11-27)
Second game mode: a 10 s REAL bodycam/interview clip cold-opens an investigation
conversation; the player then talks live by microphone with an LLM playing the
other side. Two perspectives: COP (investigate; goal = arrest) and SUBJECT
(questioned; goal = walk free). Not a dialog tree — live voice roleplay with a
scored hidden game state.

**Locked decisions:**
- B1. Personal-first; never monetized. Clip SOURCING for LOCAL use: any
  public-record/YouTube bodycam compilation. [SUPERSEDED IN PART by B10 — sharing
  was reframed in grill round 2, 2026-11-27.]

<!-- grill round 2 (2026-11-27): share branch reopened+locked -->
- B10. SHARE TARGET: free public release (itch.io), non-commercial. Real bodycam
  clips ARE shipped inside the download. Sourcing rule: ANY source,
  risk-tolerant — user accepts takedown exposure; comply-if-hit, no licensing
  pipeline, no manifest requirement. (User overruled both the no-ship-clips and
  official-PD-source recommendations; decided, do not relitigate.)
- B11. Model tier: 4B-class Q4 GGUF baseline (Qwen3-4B-Instruct tier,
  Apache-2.0 redistributable), llama.cpp auto GPU-or-CPU dispatch. <3B banned:
  persona + judge JSON coherence collapse breaks the fairness core. CPU path
  stays playable because judge latency hides under TTS (B4).
- B12. Model delivery: FIRST-RUN DOWNLOAD of pinned GGUF (exact HF URL +
  sha256) into app data dir, progress as in-scene loading card. Game zip
  (~300 MB: UI + llama-server/whisper binaries + clips + cases) stays under
  itch's 1 GB/file cap; works offline after first run. Model updates = bump pin.
- B13. Form factor: portable launcher exe per OS (static Go binary) owning the
  stack lifecycle — spawns llama-server + whisper children, serves the dev web
  UI on localhost, opens system browser, clean exit. No Tauri/installer.
  Phone play = LAN URL from the launcher: MUST serve self-signed HTTPS
  (getUserMedia dead on insecure origins); README one-line warning accepted.
<!-- end grill round 2 -->
- B2. Live LLM conversation, not clip-branch tree. The 10 s clip is scene-setting
  only; the exchange is generated live against the model persona.
- B3. TWO-MODEL system: roleplayer stays in character (never sees the scoreboard);
  a separate JUDGE scores every turn and triggers endings.
- B4. Judge schema every turn: {evidence_delta: -1..+2, note: one line, end:
  none|arrest|walk}. Judge runs concurrent with TTS playback (latency hidden).
  Scene ends on judge `end` call OR hard cap ~15 exchanges. Accumulated judge
  notes ARE the end-of-scene recap (roast pattern reused). evidence_delta can go
  negative both ways (contradictions cost the subject; clean clarifications walk
  evidence back) — comeback mechanic in miniature.
- B5. Runtime = STANDALONE LOCAL WEB APP (browser: getUserMedia, <video>,
  <audio>, HTTP to local llama.cpp), same repo, cop-slop menu links to it if it
  sticks. Godot port only after fun is proven.
- B6. Push-to-talk (hold space / hold mic button; mic open only while player
  speaks — no barge-in) + local whisper.cpp STT. Dual-target: phone Chrome + desktop.
- B7. ONE dedicated llama.cpp serve on :8081, loaded only while the mode runs
  (unload on tab close), roleplayer + judge share it, different system prompts,
  judge forced to JSON grammar. :8080 (Strata) untouched. Model = swappable file,
  SSOT-tunable.
- B8. Cases = FICTIONALIZED derivatives of clips: clip sets crime/tone/character
  type; case file invents names, details, and 3-5 planted tells (closed world the
  judge can score; real-name roleplay banned). v1 = 3 cases: one case mirrored
  COP+SUBJECT both directions + one wildcard.
- B9. Tone = DEADPAN documentary. No authored jokes in the persona; comedy is
  emergent (player improvisation + roast recap). TTS: edge-tts v1, piper later
  for full-local.

**Mode B invariants:** real named people never roleplayed; judge never merged
into the roleplayer; hidden state only (no evidence HUD during scene — the cop's
own questions telegraph pressure, deadpan style); turn cap always enforced;
mode works without the model loaded (clip plays, "station offline" card).

**Mode B build order:** (a) transcript/clip author pass — pick 3 compilations,
download clips (video-download skill), LLM-proposed case files + tells, curate;
(b) web shell: clip play -> push-to-talk -> whisper -> :8081 roleplayer ->
edge-tts loop, single case, no judge; (c) judge turn + JSON grammar + end/recap;
(d) SUBJECT mirror on the same case; (e) polish: 3rd case, phone layout,
piper swap experiment; (f) SHARE PASS LAST: Go launcher exe, first-run model
downloader w/ sha256, per-OS zips, itch page. Build (a)-(e) exactly as if
personal-only; packaging is additive.

## Build order (vertical-slice-first)
1. Godot 4.x install + project scaffold + git (repo exists).
2. Bake pipeline: Overpass bbox → road mesh + elevated bridges + extruded building
   footprints + `road_graph.json` (+ speed limits). Verify Tampa OSM counts.
3. Greybox playable: load baked Tampa, arcade VehicleBody3D, camera, dashcam post
   from day one.
4. Road-graph A* + pursuers + box-in timer + BUSTED (audio-only placeholder).
5. Stage ladder + spikes + condition damage + traffic.
6. Commentary event taxonomy → LLM line drafts → curate → TTS bake → wire.
7. Cop rig + rip-out setpiece + live LLM roast.
8. Art pass: PBR/HDRI/props/palms/vehicle models.
9. Mode B "The Interview": live-voice LLM interrogation mode, web app in-repo
   (design LOCKED — see Mode B locked section; follow Mode B build order).

**Asset-creation note (2026-11-27):** asset generation (rigs, models, textures,
commentary line drafts, TTS voices, HDRI/props — steps 6–8 assets generally) will
be done with a separate model, NOT inside these build runs. Build runs stick to
code/systems work and placeholder assets only.
