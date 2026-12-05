# ============================================================
#  内核启动与自愈
#
#  开机时计划任务会在网络完全连上之前就触发，此时：
#    [TUN] default interface lost by monitor
#    Start TUN listening error: set ipv4 address: Element not found.
#  结果是内核进程活着、端口也监听着，但 TUN 没建起来，
#  流量全走直连 —— 看起来"没坏"，其实代理完全没生效。
#
#  所以这里做两件事：
#    1. 先等默认路由出现再启动
#    2. 启动后检查 TUN 网卡，没建成或中途消失就重试
# ============================================================

$Root = $PSScriptRoot
$Log  = Join-Path $Root 'watchdog.log'
$Exe  = Join-Path $Root 'core\mihomo.exe'
$Cfg  = Join-Path $Root 'config.yaml'

function Log([string]$m) {
    try { ('{0} {1}' -f (Get-Date -Format 'MM-dd HH:mm:ss'), $m) | Out-File -FilePath $Log -Append -Encoding utf8 } catch {}
}

function NetReady {
    $r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
         Where-Object { $_.NextHop -and $_.NextHop -ne '0.0.0.0' }
    return [bool]$r
}

function TunUp {
    return [bool](Get-NetAdapter -Name 'Mihomo' -ErrorAction SilentlyContinue)
}

Log '================ 启动流程开始 ================'

# ---------- 1. 等网络 ----------
$waited = 0
while (-not (NetReady) -and $waited -lt 180) {
    Start-Sleep -Seconds 3
    $waited += 3
}
if (NetReady) {
    $if = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
           Where-Object { $_.NextHop -and $_.NextHop -ne '0.0.0.0' } |
           Select-Object -First 1).InterfaceAlias
    Log ("网络就绪（等待 $waited 秒，默认路由走 $if）")
} else {
    Log "等待 $waited 秒仍无默认路由，仍然尝试启动"
}

# ---------- 2. 启动 + 校验 + 重试 ----------
for ($attempt = 1; $attempt -le 3; $attempt++) {
    Log "启动内核（第 $attempt 次）"

    $p = Start-Process -FilePath $Exe `
            -ArgumentList @('-d', "`"$Root`"", '-f', "`"$Cfg`"") `
            -WindowStyle Hidden -PassThru `
            -RedirectStandardOutput (Join-Path $Root 'mihomo.log') `
            -RedirectStandardError  (Join-Path $Root 'mihomo.err.log')

    # 给它时间建 TUN / 拉订阅
    Start-Sleep -Seconds 18

    if (TunUp) {
        Log "TUN 已建立（PID $($p.Id)），进入守护"
        # 保持存活：计划任务需要这个脚本一直挂着，子进程才不会被回收
        while ($true) {
            Start-Sleep -Seconds 30
            if ($p.HasExited) {
                Log "内核已退出（退出码 $($p.ExitCode)），结束由计划任务重启"
                break
            }
            if (-not (TunUp)) {
                Log 'TUN 中途消失，立即重启'
                try { Stop-Process -Id $p.Id -Force } catch {}
                Start-Sleep -Seconds 5
                break
            }
        }
        if ($p.HasExited -or -not (TunUp)) { continue }
        break
    }

    Log "第 $attempt 次未建成 TUN，结束该进程重试"
    try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {}
    Start-Sleep -Seconds 6
}

if (-not (TunUp)) {
    Log '三次尝试都失败，放弃（计划任务会稍后重启本脚本）'
}

Log '================ 启动流程结束 ================'
