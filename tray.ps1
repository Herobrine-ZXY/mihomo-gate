# ============================================================
#  mihomo-gate 托盘控制台
#  依赖 Windows 自带的 .NET WinForms，不需要安装任何东西
#  路径全部相对脚本自身，整个目录可随意搬动
# ============================================================
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$Root  = $PSScriptRoot
$Panel = 'http://127.0.0.1:8081/'
$Api   = 'http://127.0.0.1:9090'
$Task  = 'MihomoTun'
$UiTsk = 'MihomoUI'
$GRP   = '🚀节点选择'
$LogF  = Join-Path $Root 'tray.log'

function Log([string]$m) {
    try { ('{0} {1}' -f (Get-Date -Format 'HH:mm:ss'), $m) | Out-File -FilePath $LogF -Append -Encoding utf8 } catch {}
}

# ---------- 单实例（命名互斥体）----------
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'MihomoTrayMutex', [ref]$created)
if (-not $created) { Log '已有实例在运行，退出'; exit }

Log 'tray 启动'

# ---------- 状态探测 ----------
function Test-Panel {
    try { Invoke-WebRequest -Uri $Panel -UseBasicParsing -TimeoutSec 2 | Out-Null; return $true } catch { return $false }
}
function Test-Core {
    try { Invoke-RestMethod -Uri "$Api/version" -TimeoutSec 2 | Out-Null; return $true } catch { return $false }
}
function Get-Now {
    try {
        $p = Invoke-RestMethod -Uri "$Api/proxies" -TimeoutSec 3
        $n = $p.proxies.$GRP.now
        if ($n) { return $n } else { return '-' }
    } catch { return '-' }
}
function Start-Panel {
    if (Test-Panel) { return }
    Start-Process -FilePath 'pythonw' -ArgumentList ('"' + (Join-Path $Root 'web_server.py') + '"') -WindowStyle Hidden
    Start-Sleep -Seconds 2
}

Start-Panel

# ---------- 图标 ----------
$icoPath = Join-Path $Root 'mihomo.ico'
if (Test-Path $icoPath) {
    $icon = New-Object System.Drawing.Icon($icoPath)
} else {
    $icon = [System.Drawing.SystemIcons]::Application
}

$ni = New-Object System.Windows.Forms.NotifyIcon
$ni.Icon = $icon
$ni.Text = 'mihomo-gate'
$ni.Visible = $true

# ---------- 菜单 ----------
$menu = New-Object System.Windows.Forms.ContextMenuStrip

$miOpen  = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '打开面板'
$miProcs = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '进程分流 / 启停'
$miSep1  = New-Object System.Windows.Forms.ToolStripSeparator
$miState = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '状态：-'
$miStart = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '启动内核'
$miStop  = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '停止内核'
$miSep2  = New-Object System.Windows.Forms.ToolStripSeparator
$miAuto  = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '开机自启'
$miSep3  = New-Object System.Windows.Forms.ToolStripSeparator
$miQuit  = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '完全退出'

$miState.Enabled = $false
$miAuto.CheckOnClick = $false

[void]$menu.Items.Add($miOpen)
[void]$menu.Items.Add($miProcs)
[void]$menu.Items.Add($miSep1)
[void]$menu.Items.Add($miState)
[void]$menu.Items.Add($miStart)
[void]$menu.Items.Add($miStop)
[void]$menu.Items.Add($miSep2)
[void]$menu.Items.Add($miAuto)
[void]$menu.Items.Add($miSep3)
[void]$menu.Items.Add($miQuit)

$ni.ContextMenuStrip = $menu

$menu.add_Opening({
    Start-Panel
    $coreOk = Test-Core
    $tunOk  = [bool](Get-NetAdapter -Name 'Mihomo' -ErrorAction SilentlyContinue)
    if ($coreOk -and $tunOk) {
        $miState.Text = '状态：运行中 · ' + (Get-Now)
        $miStart.Enabled = $false
        $miStop.Enabled = $true
        $ni.Text = 'mihomo-gate（运行中）'
    } elseif ($coreOk -and -not $tunOk) {
        # 内核在跑但 TUN 没建起来：端口通、代理其实没生效，必须修
        $miState.Text = '⚠ 内核在跑，但 TUN 未建立 —— 点「启动内核」修复'
        $miStart.Enabled = $true
        $miStop.Enabled = $true
        $ni.Text = 'mihomo-gate（⚠ TUN 未建立）'
    } else {
        $miState.Text = '状态：已停止'
        $miStart.Enabled = $true
        $miStop.Enabled = $false
        $ni.Text = 'mihomo-gate（已停止）'
    }
    $t = Get-ScheduledTask -TaskName $UiTsk -ErrorAction SilentlyContinue
    $miAuto.Checked = [bool]($t -and $t.State -ne 'Disabled')
})

# ---------- 动作 ----------
$miOpen.add_Click({ Start-Panel; Start-Process $Panel })
$miProcs.add_Click({ Start-Panel; Start-Process ($Panel + 'procs') })

$miStart.add_Click({
    # 内核可能还活着但 TUN 没建成，直接 /run 不会有任何效果，先彻底结束
    schtasks /end /tn $Task | Out-Null
    taskkill /F /IM mihomo.exe | Out-Null
    Start-Sleep -Seconds 2
    schtasks /run /tn $Task | Out-Null
    Log '手动启动内核（先结束旧进程）'
})

$miStop.add_Click({
    $r = [System.Windows.Forms.MessageBox]::Show(
        '停止后所有流量恢复直连。确定？', '停止内核',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($r -ne 'Yes') { return }
    schtasks /end /tn $Task | Out-Null
    taskkill /F /IM mihomo.exe | Out-Null
    Log '手动停止内核'
})

$miAuto.add_Click({
    $t = Get-ScheduledTask -TaskName $UiTsk -ErrorAction SilentlyContinue
    try {
        if ($t -and $t.State -ne 'Disabled') {
            Disable-ScheduledTask -TaskName $UiTsk -ErrorAction Stop | Out-Null
            Log '关闭开机自启'
        } else {
            Enable-ScheduledTask -TaskName $UiTsk -ErrorAction Stop | Out-Null
            Log '开启开机自启'
        }
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show('修改开机自启失败（需要管理员权限）：' + $_.Exception.Message, '提示')
    }
})

$miQuit.add_Click({
    $r = [System.Windows.Forms.MessageBox]::Show(
        "完全退出将：`n· 停止内核（网络恢复直连）`n· 关闭面板服务`n· 退出托盘`n`n确定？", '完全退出',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($r -ne 'Yes') { return }
    Log '完全退出'
    schtasks /end /tn $Task | Out-Null
    taskkill /F /IM mihomo.exe | Out-Null
    Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'web_server\.py' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    $ni.Visible = $false
    $ni.Dispose()
    [System.Windows.Forms.Application]::Exit()
})

$ni.add_MouseDoubleClick({ Start-Panel; Start-Process $Panel })

# ---------- 消息循环 ----------
Log '进入消息循环'
[System.Windows.Forms.Application]::Run()
Log '退出消息循环'
