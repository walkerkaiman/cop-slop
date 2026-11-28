# UX note: intro loop (owner-directed 2026-11-28)

Owner decisions for the run loop (binding for future slices):

- **Session-scoped power-ups**: purchased perks persist ONLY within a play
  session; a session ends when the game sits idle for a certain timeout, at
  which point progress resets and the game returns to the intro screen.
- **Intro screen "COP SLOP"**: title screen with a button.
- **Intro video**: pressing the button plays a REAL-LIFE police-chase video
  (about a dozen clips on disk); a DIFFERENT one plays at the start of EVERY
  map — new run => new video, non-repeating until the pool cycles.
- **Loop**: intro video -> run -> player caught -> power-ups (shop) screen ->
  new map begins -> next intro video plays.
- **Maps**: procedurally generated dense city (see bake/gen_city.py +
  data/cities/synth). Runs are ~2 minutes, so maps don't need variety
  scenery — they need DENSITY (big buildings, tight blocks) and BUDGET-
  HARDWARE SMOOTHNESS. Optimization is a hard requirement: runtime
  occlusion culling ON (CityOccluders + use_occlusion_culling=true),
  keep draw calls / mesh counts low.
- **Roast/dialog LLM**: still used to generate text, but NO LONGER LIVE —
  pre-bake or template-only; no network calls during a run.