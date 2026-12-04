# ============================================================
#  mihomo-gate 安装脚本
#  作用：注册两个计划任务（可选创建桌面快捷方式）
#  用法：
#     powershell -ExecutionPolicy Bypass -File install.ps1
#     powershell -ExecutionPolicy Bypass -File install.ps1 -NoShortcut   # MSI 调用
#     powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall
# ============================================================
param(
    [switch]$Uninstall,
    [switch]$NoShortcut
)

$Root    = $PSScriptRoot
$TunTask = 'MihomoTun'
$UiTask  = 'MihomoUI'

function Need-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host '请用「管理员身份」运行本脚本。' -ForegroundColor Red
        exit 1
    }
}

# ---------------- 卸载 ----------------
if ($Uninstall) {
    Need-Admin
    schtasks /end /tn $TunTask 2>$null | Out-Null
    taskkill /F /IM mihomo.exe 2>$null | Out-Null
    foreach ($t in @($TunTask, $UiTask)) {
        if (Get-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $t -Confirm:$false -ErrorAction SilentlyContinue
            Write-Host "已删除任务 $t"
        }
    }
    Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'web_server\.py' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'mihomo-gate.lnk'
    if (Test-Path $lnk) { Remove-Item $lnk -Force; Write-Host '已删除桌面快捷方式' }

    Write-Host '卸载完成' -ForegroundColor Green
    exit 0
}

# ---------------- 安装 ----------------
Need-Admin

Write-Host '检查文件…'
if (-not (Test-Path (Join-Path $Root 'core\mihomo.exe'))) {
    Write-Host '缺少 core\mihomo.exe，请从 mihomo releases 下载后放入 core 目录。' -ForegroundColor Red
    exit 1
}
if (-not (Test-Path (Join-Path $Root 'core\wintun.dll'))) {
    Write-Host '缺少 core\wintun.dll，TUN 网卡需要它（见 README）。' -ForegroundColor Red
    exit 1
}

# 首次安装：由模板生成 config.yaml
$cfg  = Join-Path $Root 'config.yaml'
$tmpl = Join-Path $Root 'config.example.yaml'
if (-not (Test-Path $cfg)) {
    if (Test-Path $tmpl) {
        Copy-Item $tmpl $cfg -Force
        Write-Host '已生成 config.yaml（还需要填入你的订阅地址）' -ForegroundColor Yellow
    } else {
        Write-Host '缺少 config.yaml 且没有模板，请手动创建。' -ForegroundColor Red
        exit 1
    }
}

# 模板里如果还留着占位符，说明订阅没填，此时不能让内核开机自启
# 否则 TUN 会起来但没有可用节点，整台机器会断网
$placeholder = $false
if (Test-Path $cfg) {
    $raw = Get-Content $cfg -Raw -ErrorAction SilentlyContinue
    if ($raw -match '<YOUR_SUBSCRIBE_URL>') { $placeholder = $true }
}

# 让普通用户能直接编辑配置，不必每次都提权
$users = '*S-1-5-32-545'
& icacls $Root /grant "${users}:(OI)(CI)M" /C /Q 2>$null | Out-Null
& icacls $cfg  /grant "${users}:M" /C /Q 2>$null | Out-Null

if (-not (Get-Command pythonw -ErrorAction SilentlyContinue)) {
    Write-Host '未找到 pythonw，面板服务需要 Python 3（安装时勾选 Add to PATH）。' -ForegroundColor Yellow
}

Write-Host '注册内核任务（开机 / SYSTEM / TUN 需要）…'
Unregister-ScheduledTask -TaskName $TunTask -Confirm:$false -ErrorAction SilentlyContinue
$act1 = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument ('/c "' + $Root + '\run_tun.cmd"')
$trg1 = New-ScheduledTaskTrigger -AtStartup
$pri1 = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$set1 = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit 0 -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
Register-ScheduledTask -TaskName $TunTask -Action $act1 -Trigger $trg1 -Principal $pri1 `
    -Settings $set1 -Description 'mihomo-gate 内核（TUN）' -Force | Out-Null

if ($placeholder) {
    Disable-ScheduledTask -TaskName $TunTask -ErrorAction SilentlyContinue | Out-Null
}

Write-Host '注册托盘任务（登录 / 当前用户）…'
Unregister-ScheduledTask -TaskName $UiTask -Confirm:$false -ErrorAction SilentlyContinue
$user = "$env:USERDOMAIN\$env:USERNAME"
$act2 = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('"' + $Root + '\boot.vbs"')
$trg2 = New-ScheduledTaskTrigger -AtLogOn -User $user
$pri2 = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
$set2 = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit 0 -StartWhenAvailable
Register-ScheduledTask -TaskName $UiTask -Action $act2 -Trigger $trg2 -Principal $pri2 `
    -Settings $set2 -Description 'mihomo-gate 托盘与面板' -Force | Out-Null

if (-not $NoShortcut) {
    Write-Host '创建桌面快捷方式…'
    $icoPath = Join-Path $Root 'mihomo.ico'
    $ws  = New-Object -ComObject WScript.Shell
    $lnk = $ws.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'mihomo-gate.lnk'))
    $lnk.TargetPath = "$env:SystemRoot\System32\wscript.exe"
    $lnk.Arguments = '"' + (Join-Path $Root 'open.vbs') + '"'
    if (Test-Path $icoPath) { $lnk.IconLocation = "$icoPath,0" }
    $lnk.WorkingDirectory = $Root
    $lnk.Description = 'mihomo-gate 控制面板'
    $lnk.Save()
}

Write-Host ''
Write-Host '安装完成。' -ForegroundColor Green
Write-Host "  填订阅：  notepad $cfg"
if ($placeholder) {
    Write-Host ''
    Write-Host '⚠ 注意：config.yaml 里还是占位符，内核开机自启已暂时禁用。' -ForegroundColor Yellow
    Write-Host "  填好订阅后执行：schtasks /change /tn $TunTask /enable" -ForegroundColor Yellow
    Write-Host "  再启动内核：    schtasks /run /tn $TunTask" -ForegroundColor Yellow
} else {
    Write-Host "  启动内核：schtasks /run /tn $TunTask"
}
Write-Host "  查看日志：$Root\mihomo.log"
