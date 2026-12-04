@echo off
title KeyboardSplitter drivers OFF
if not exist "%~dp0scripts\KBS-OFF.ps1" (
  echo Missing: %~dp0scripts\KBS-OFF.ps1
  echo Copy the whole kbs-toggler folder, not just individual files.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\KBS-OFF.ps1" %*
