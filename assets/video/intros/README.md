# Intro videos

Short clips that play before the chase starts (boot and after the perk
shop) — context for why you're running from the cops. One is picked at
random each time. You curate this folder.

## How to add a clip

Godot 4.7 only plays **Ogg Theora (.ogv)** video — mp4/webm/mov will NOT
play. Convert your clip and drop it here:

    ffmpeg -i yourclip.mp4 -q:v 7 -q:a 4 -vf "scale=1280:-2" yourclip.ogv

Then regenerate the manifest (the game reads `intros.json`, not the
folder — exported PCKs can't be directory-scanned):

    python3 ../../bake/update_intros.py

That's it. Keep clips short (~10-30 s); any key skips playback.

## Files here
- `*.ogv`       the clips (curated by you)
- `intros.json` the playlist manifest (generated — don't hand-edit)
