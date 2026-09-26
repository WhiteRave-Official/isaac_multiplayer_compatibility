@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*
if errorlevel 1 (
  echo.
  echo IMC installation failed.
) else (
  echo.
  echo IMC installation completed.
)
pause
