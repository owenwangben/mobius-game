@echo off
cd /d "%~dp0"
powershell -ExecutionPolicy Bypass -File "run_with_llm.ps1" -Format groq
pause
