#!/usr/bin/env bash
# Cop Slop desktop launcher: owner-facing game runs the GENERATIVE city
# (scenes/synth.tscn); the default main.tscn stays Tampa for the contract
# tests and headless probes.
cd "$(dirname "$0")"
exec ./tools/Godot_v4.7.2-stable_linux.x86_64 --path "$PWD" scenes/synth.tscn "$@"
