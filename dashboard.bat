@echo off
rem 打开面板：服务没起就拉起来，然后开浏览器
setlocal
pushd "%~dp0"

powershell -NoProfile -Command "try{Invoke-WebRequest -Uri 'http://127.0.0.1:8090/' -UseBasicParsing -TimeoutSec 2|Out-Null;exit 0}catch{exit 1}"
if errorlevel 1 (
    start "" /b pythonw "%~dp0web_server.py"
    timeout /t 2 >nul
)

start "" "http://127.0.0.1:8090/"
popd
