@echo off
rem Bygger dist\MacroToolbox-<version>.zip.  "build.bat -Install" installerar aven i ..\MacroToolbox.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" %*
if "%~1"=="" pause
