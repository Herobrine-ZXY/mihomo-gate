@echo off
rem ============================================================
rem  内核启动入口（由计划任务 MihomoTun 以 SYSTEM 身份调用）
rem  真正的逻辑在 run_tun.ps1：
rem    · 开机时先等默认路由出现（Wi-Fi 可能还没连上）
rem    · 启动后检查 TUN 是否建成，失败自动重试
rem ============================================================
setlocal
pushd "%~dp0"

if not exist "core\mihomo.exe" (
    echo [ERROR] core\mihomo.exe not found >> mihomo.log
    popd
    exit /b 1
)

powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0run_tun.ps1"

popd
