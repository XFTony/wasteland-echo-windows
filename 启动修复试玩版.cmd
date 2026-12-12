@echo off
chcp 65001 >nul
setlocal
set "PLAYTEST_DIR=%~dp0output\review-fixes-2026-11-15\windows"
if not exist "%PLAYTEST_DIR%\WastelandEcho.exe" (
  echo 未找到修复试玩包，请先完成本轮 Windows 构建。
  pause
  exit /b 1
)
start "" /D "%PLAYTEST_DIR%" "%PLAYTEST_DIR%\WastelandEcho.exe"
exit /b 0
