@echo off
setlocal
title Isaac Multiplayer Compatibility Restore
chcp 65001 >nul
set "HELPER=%~dp0imc_patch_helper.exe"

echo [IMC] Starting native REPENTOGON restore...
if not exist "%HELPER%" (
  echo [IMC] ERROR: Missing native patch helper:
  echo %HELPER%
  goto :failed
)

if "%~1"=="" (
  "%HELPER%" restore
) else (
  "%HELPER%" restore "%~1"
)
if errorlevel 1 goto :failed

echo.
echo [IMC] REPENTOGON restore completed successfully.
goto :finish

:failed
echo.
echo [IMC] Restore failed. Send the text shown above.

:finish
echo.
pause
exit /b %errorlevel%