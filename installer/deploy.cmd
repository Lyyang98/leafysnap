@echo off
rem ============================================================
rem  leafysnap deploy step, launched by setup.exe via [Run].
rem  NOTE: keep this file ASCII-only and CRLF.
rem  Mixing "chcp 65001" with non-ASCII text in a .cmd makes cmd.exe
rem  mis-parse the file (byte offsets shift after the codepage change).
rem  Chinese messages are printed by post-install.ps1 instead.
rem  target.txt: line 1 = install dir, line 2 = 1/0 auto-install Weasel
rem ============================================================
setlocal
set "HERE=%~dp0"
set "TARGET="
set "FLAG="
if exist "%HERE%target.txt" (
  for /f "usebackq delims=" %%i in ("%HERE%target.txt") do (
    if not defined TARGET (set "TARGET=%%i") else (set "FLAG=%%i")
  )
)
if "%TARGET%"=="" set "TARGET=%APPDATA%\Rime"
set "EXTRA="
if "%FLAG%"=="1" set "EXTRA=-InstallWeasel"

set "PS=powershell.exe"
where pwsh.exe >nul 2>nul && set "PS=pwsh.exe"

echo.
echo   leafysnap  -  deploying to:
echo   %TARGET%
echo.
echo   First deploy compiles 40MB+ dictionaries: 1-3 minutes. Keep this window open.
echo.

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%HERE%post-install.ps1" -TargetDir "%TARGET%" %EXTRA%
set "CODE=%ERRORLEVEL%"

echo.
if "%CODE%"=="0" echo   Done. Press Win+Space and start typing.
if "%CODE%"=="3" echo   Config installed, but Weasel is missing. See https://rime.im/download/
if "%CODE%"=="4" echo   Install dir differs from Weasel user dir; deploy skipped.
if "%CODE%"=="5" echo   Deploy timed out. Use Weasel tray menu - Redeploy.
if "%CODE%"=="1" echo   Deploy failed. See deploy-*.log in this folder.
echo.
if not "%LEAFYSNAP_NOPAUSE%"=="1" timeout /t 60 >nul
exit /b %CODE%