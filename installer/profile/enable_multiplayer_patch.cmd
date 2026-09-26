@echo off
setlocal
title Isaac Multiplayer Compatibility Setup
chcp 65001 >nul
set "HELPER=%~dp0imc_patch_helper.exe"

echo [IMC] Starting native multiplayer patch setup...
if not exist "%HELPER%" (
  echo [IMC] ERROR: Missing native patch helper:
  echo %HELPER%
  goto :failed
)

if "%~1"=="" (
  "%HELPER%" apply
) else (
  "%HELPER%" apply "%~1"
)
if errorlevel 1 goto :failed

echo.
echo [IMC] Multiplayer patch setup completed successfully.
goto :finish

:failed
echo.
echo [IMC] Setup failed. Send the text shown above.

:finish
echo.
pause
exit /b %errorlevel%