@echo off
rem ============================================================
rem  内核启动脚本（相对路径，整个目录可以随便搬）
rem  由计划任务 MihomoTun 以 SYSTEM 身份调用
rem ============================================================
setlocal
pushd "%~dp0"

if not exist "core\mihomo.exe" (
    echo [ERROR] core\mihomo.exe not found >> mihomo.log
    popd
    exit /b 1
)

echo ===== start %DATE% %TIME% ===== >> mihomo.log
"core\mihomo.exe" -d . -f config.yaml >> mihomo.log 2>&1
echo ===== exit %DATE% %TIME% code=%ERRORLEVEL% ===== >> mihomo.log

popd
