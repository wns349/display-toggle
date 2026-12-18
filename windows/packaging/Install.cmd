@echo off
rem Double-click to install the self-signed test build of the Store package.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-TestPackage.ps1"
