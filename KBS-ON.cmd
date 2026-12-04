@echo off
title KeyboardSplitter drivers ON
if not exist "%~dp0scripts\KBS-ON.ps1" (
  echo Missing: %~dp0scripts\KBS-ON.ps1
  echo Copy the whole kbs-toggler folder, not just individual files.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\KBS-ON.ps1" %*
