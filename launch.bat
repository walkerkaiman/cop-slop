@echo off
rem Windows launcher: the generative city. Needs tools\Godot_v4.7.2-stable_win64.exe
cd /d "%~dp0"
"tools\Godot_v4.7.2-stable_win64.exe" --path "%CD%" scenes\synth.tscn %*
