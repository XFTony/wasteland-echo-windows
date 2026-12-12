@echo off
chcp 65001 >nul
setlocal
set "PLAYTEST_DIR=%~dp0output\builds-market\windows"
if not exist "%PLAYTEST_DIR%\WastelandEcho.exe" (
  echo 未找到流派试玩包。
  pause
  exit /b 1
)
start "" /D "%PLAYTEST_DIR%" "%PLAYTEST_DIR%\WastelandEcho.exe"
