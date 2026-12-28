@echo off
rem Bygger dist\MacroToolbox-<version>.zip.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" %*
if "%~1"=="" pause
