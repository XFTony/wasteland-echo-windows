@echo off
chcp 65001 >nul
setlocal
set "PLAYTEST_DIR=%~dp0output\weapon-relay\windows"
if not exist "%PLAYTEST_DIR%\WastelandEcho.exe" (
  echo 未找到接力试玩包，请使用启动Godot开发版.cmd，或按 godot\README.md 构建。
  pause
  exit /b 1
)
start "" /D "%PLAYTEST_DIR%" "%PLAYTEST_DIR%\WastelandEcho.exe"
