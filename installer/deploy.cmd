@echo off
rem ============================================================
rem  leafysnap 安装后的部署步骤
rem  由 setup.exe 通过 [Run] 单独拉起（不继承安装器的进程环境，
rem  在安装器进程里直接部署会卡住，所以拆成独立窗口）
rem  target.txt 由安装器写入：第 1 行 = 目标目录，第 2 行 = 是否自动装小狼毫
rem ============================================================
setlocal
chcp 65001 >nul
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
echo   leafysnap  -  正在部署配置到：
echo   %TARGET%
echo.
echo   首次部署要编译 40MB+ 词库，约 1~3 分钟，请勿关闭本窗口。
echo.

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%HERE%post-install.ps1" -TargetDir "%TARGET%" %EXTRA%
set "CODE=%ERRORLEVEL%"

echo.
if "%CODE%"=="0" (
  echo   部署完成。按 Win+空格 切到小狼毫即可打字。
  echo   F4 或 Ctrl+` 打开方案选单（联想 / emoji / 简繁都在里面）。
) else if "%CODE%"=="3" (
  echo   配置已就位，但没有检测到小狼毫。
  echo   请先安装小狼毫：https://rime.im/download/
  echo   装好后在小狼毫托盘菜单点一次「重新部署」。
) else if "%CODE%"=="4" (
  echo   安装目录与小狼毫当前的配置目录不一致，未自动部署。
  echo   请在小狼毫里把「用户资料夹」指到上面的目录，或点托盘菜单「重新部署」。
) else if "%CODE%"=="5" (
  echo   部署超时没有完成。
  echo   请在小狼毫托盘菜单点一次「重新部署」。
) else (
  echo   部署没有成功，详情见：
  echo   %HERE%\deploy-*.log
)
echo.
echo   Press any key to close this window.
if not "%LEAFYSNAP_NOPAUSE%"=="1" timeout /t 60 >nul
exit /b %CODE%
