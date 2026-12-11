@echo off
rem ============================================================
rem  leafysnap 一键安装（双击这个文件即可）
rem  想用完整离线包就带上参数：  install.cmd -Mode full
rem ============================================================
setlocal
chcp 65001 >nul
cd /d "%~dp0"

set "PS=powershell.exe"
where pwsh.exe >nul 2>nul && set "PS=pwsh.exe"

echo.
echo   leafysnap  -  Rime / Weasel input method installer
echo   Running with %PS% ...
echo.

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set "CODE=%ERRORLEVEL%"

echo.
if "%CODE%"=="0" (
  echo   Install finished. Press any key to close.
) else (
  echo   Install ended with exit code %CODE%. Press any key to close.
)
pause >nul
exit /b %CODE%
