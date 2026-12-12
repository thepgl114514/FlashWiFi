@echo off
rem =====================================================
rem  FlashWiFi - one-click launcher
rem  Opens the control panel (auto requests admin rights)
rem =====================================================
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0FlashWiFi.ps1"
