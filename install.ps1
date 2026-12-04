# ============================================================
#  mihomo-gate 安装脚本
#  作用：注册两个计划任务 + 创建桌面快捷方式
#  用法：右键「使用 PowerShell 运行」，或在管理员 PowerShell 里：
#        powershell -ExecutionPolicy Bypass -File install.ps1
#  卸载：powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall
# ============================================================
param([switch]$Uninstall)

$Root    = $PSScriptRoot
$TunTask = 'MihomoTun'
$UiTask  = 'MihomoUI'

function Need-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host "请用「管理员身份」运行本脚本。" -ForegroundColor Red
        exit 1
    }
}

# ---------------- 卸载 ----------------
if ($Uninstall) {
    Need-Admin
    foreach ($t in @($TunTask, $UiTask)) {
        if (Get-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $t -Confirm:$false
            Write-Host "已删除任务 $t"
        }
    }
    schtasks /end /tn $TunTask 2>$null | Out-Null
    taskkill /F /IM mihomo.exe 2>$null | Out-Null

    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'mihomo-gate.lnk'
    if (Test-Path $lnk) { Remove-Item $lnk -Force; Write-Host "已删除桌面快捷方式" }

    Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'web_server\.py' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

    Write-Host "`n卸载完成（程序文件保留，自行删除目录即可）" -ForegroundColor Green
    exit 0
}

# ---------------- 安装 ----------------
Need-Admin

Write-Host "检查文件…"
if (-not (Test-Path (Join-Path $Root 'core\mihomo.exe'))) {
    Write-Host "缺少 core\mihomo.exe。请先下载 mihomo 内核放到 core 目录（见 README）。" -ForegroundColor Red
    exit 1
}
if (-not (Test-Path (Join-Path $Root 'core\wintun.dll'))) {
    Write-Host "缺少 core\wintun.dll。TUN 网卡需要它（见 README）。" -ForegroundColor Red
    exit 1
}
if (-not (Test-Path (Join-Path $Root 'config.yaml'))) {
    Write-Host "缺少 config.yaml。请复制 config.example.yaml 并填入你的订阅地址。" -ForegroundColor Red
    exit 1
}
if (-not (Get-Command pythonw -ErrorAction SilentlyContinue)) {
    Write-Host "未找到 pythonw。面板服务需要 Python 3（安装时勾选 Add to PATH）。" -ForegroundColor Yellow
}

Write-Host "注册内核任务（开机 / SYSTEM / 需要 TUN 权限）…"
Unregister-ScheduledTask -TaskName $TunTask -Confirm:$false -ErrorAction SilentlyContinue
$act1 = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument ('/c "' + $Root + '\run_tun.cmd"')
$trg1 = New-ScheduledTaskTrigger -AtStartup
$pri1 = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$set1 = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit 0 -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
Register-ScheduledTask -TaskName $TunTask -Action $act1 -Trigger $trg1 -Principal $pri1 `
    -Settings $set1 -Description 'mihomo-gate 内核（TUN）' -Force | Out-Null

Write-Host "注册托盘任务（登录 / 当前用户）…"
Unregister-ScheduledTask -TaskName $UiTask -Confirm:$false -ErrorAction SilentlyContinue
$user = "$env:USERDOMAIN\$env:USERNAME"
$act2 = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('"' + $Root + '\boot.vbs"')
$trg2 = New-ScheduledTaskTrigger -AtLogOn -User $user
$pri2 = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
$set2 = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit 0 -StartWhenAvailable
Register-ScheduledTask -TaskName $UiTask -Action $act2 -Trigger $trg2 -Principal $pri2 `
    -Settings $set2 -Description 'mihomo-gate 托盘与面板' -Force | Out-Null

Write-Host "创建桌面快捷方式…"
$icoPath = Join-Path $Root 'mihomo.ico'
$ws = New-Object -ComObject WScript.Shell
$lnk = $ws.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'mihomo-gate.lnk'))
$lnk.TargetPath = "$env:SystemRoot\System32\wscript.exe"
$lnk.Arguments = '"' + (Join-Path $Root 'open.vbs') + '"'
if (Test-Path $icoPath) { $lnk.IconLocation = "$icoPath,0" }
$lnk.WorkingDirectory = $Root
$lnk.Description = 'mihomo-gate 控制面板'
$lnk.Save()

Write-Host "`n安装完成。" -ForegroundColor Green
Write-Host "  立即启动：schtasks /run /tn $TunTask   然后双击桌面的 mihomo-gate"
Write-Host "  查看日志：$Root\mihomo.log"
Write-Host "  卸载：    powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall"
