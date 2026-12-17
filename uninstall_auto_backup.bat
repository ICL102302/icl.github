@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_auto_backup.ps1" -Remove
pause
