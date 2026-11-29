# Intro videos

Short clips that play before the chase starts (boot and after the perk
shop) — context for why you're running from the cops. One is picked at
random each time. You curate this folder.

## How to add a clip (do this BEFORE packaging)

    bash bake/convert_intro.sh yourclip.mp4

That converts the clip to `.ogv` (Godot only plays Ogg Theora) with a
2-second fade-in, validates it, and refreshes `intros.json`. Copy as
many files as you want in one command. Keep clips shortish (~10-30 s);
any key skips playback at runtime.

The game itself never runs ffmpeg — runtime is read-only.

## Files here
- `*.ogv`       converted clips (committed — these ship in the build)
- `intros.json` the playlist manifest (generated — don't hand-edit)
