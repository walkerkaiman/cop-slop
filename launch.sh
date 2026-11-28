#!/usr/bin/env bash
# Cop Slop desktop launcher
cd "$(dirname "$0")"
exec ./tools/Godot_v4.7.2-stable_linux.x86_64 --path "$PWD" "$@"
