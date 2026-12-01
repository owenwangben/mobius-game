@echo off
cd /d "%~dp0"
"tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . -s res://tests/test_runner.gd
pause
