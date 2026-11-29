# Intro videos

Short clips that play before the chase starts (boot and after the perk
shop) — context for why you're running from the cops. One is picked at
random each time. You curate this folder.

## How to add a clip

Just drop the video here — **any format ffmpeg reads** (mp4, webm, mov,
mkv...). On the next launch the game converts it to `.ogv` (Godot only
plays Ogg Theora), refreshes `intros.json`, and it joins the rotation.
Delete the source file afterwards to keep the folder tidy.

Requirements: `ffmpeg` on PATH (local/dev runs only — exported builds
can't write into their own PCK, so ship pre-converted clips). Keep clips
short-ish (~10-30 s); any key skips playback.

## Files here
- `*.ogv`       converted clips (the playable format)
- `*.mp4` etc.  raw sources awaiting conversion (safe to delete after)
- `intros.json` the playlist manifest (auto-generated — don't hand-edit)