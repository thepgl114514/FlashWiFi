# =====================================================================
# FlashWiFi.ps1 - 控制面板 (图形界面 + 托盘 + 后台守护调度)
# 用法:
#   双击 FlashWiFi.cmd           打开控制面板(自动申请管理员)
#   FlashWiFi.ps1 -Monitor       以后台守护进程方式运行(由面板启动)
#   FlashWiFi.ps1 -Check         立即执行一次仅检测轮(由面板触发)
# 依赖: 同目录 src\core.ps1
# =====================================================================
param(
    [switch]$Monitor,
    [switch]$Check
)

. (Join-Path $PSScriptRoot 'src\core.ps1')

if ($Monitor) { Start-FwMonitorLoop; exit }
if ($Check)   { Invoke-FwCycle -ReportOnly | Out-Null; exit }

# ---------------- 管理员检查(改 hosts/DNS/netsh 必需) ----------------
try {
    $winId = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not (New-Object Security.Principal.WindowsPrincipal($winId)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host '需要管理员权限, 正在弹出 UAC 申请提权...' -ForegroundColor Yellow
        Start-Process powershell.exe -Verb RunAs -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath))
        exit
    }
} catch { }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# ================= 界面布局 =================
$form = New-Object Windows.Forms.Form
$form.Text = 'FlashWiFi - GitHub 智能加速器'
$form.ClientSize = New-Object Drawing.Size(760, 560)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.BackColor = [Drawing.Color]::White
$form.TopMost = $false

$title = New-Object Windows.Forms.Label
$title.Text = 'FlashWiFi'
$title.Font = New-Object Drawing.Font('Segoe UI', 20, [Drawing.FontStyle]::Bold)
$title.ForeColor = [Drawing.Color]::FromArgb(18, 52, 86)
$title.Location = New-Object Drawing.Point(20, 14)
$title.AutoSize = $true
$form.Controls.Add($title)

$subtitle = New-Object Windows.Forms.Label
$subtitle.Text = '自动监测 · 智能选线 · 三档加速 · 后台常驻'
$subtitle.Font = New-Object Drawing.Font('Segoe UI', 9)
$subtitle.ForeColor = [Drawing.Color]::Gray
$subtitle.Location = New-Object Drawing.Point(24, 58)
$subtitle.AutoSize = $true
$form.Controls.Add($subtitle)

# ---------- 状态卡片 ----------
$grpStatus = New-Object Windows.Forms.GroupBox
$grpStatus.Text = '实时状态'
$grpStatus.Location = New-Object Drawing.Point(20, 84)
$grpStatus.Size = New-Object Drawing.Size(350, 250)
$grpStatus.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpStatus)

$lblState = New-Object Windows.Forms.Label
$lblState.Location = New-Object Drawing.Point(14, 26)
$lblState.Size = New-Object Drawing.Size(320, 210)
$grpStatus.Controls.Add($lblState)

# ---------- 加速控制 ----------
$grpAcc = New-Object Windows.Forms.GroupBox
$grpAcc.Text = 'GitHub 加速'
$grpAcc.Location = New-Object Drawing.Point(388, 84)
$grpAcc.Size = New-Object Drawing.Size(352, 250)
$grpAcc.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpAcc)

$btnToggle = New-Object Windows.Forms.Button
$btnToggle.Text = '一键启用加速'
$btnToggle.Location = New-Object Drawing.Point(16, 28)
$btnToggle.Size = New-Object Drawing.Size(320, 44)
$btnToggle.Font = New-Object Drawing.Font('Segoe UI', 12, [Drawing.FontStyle]::Bold)
$btnToggle.BackColor = [Drawing.Color]::FromArgb(18, 52, 86)
$btnToggle.ForeColor = 'White'
$btnToggle.FlatStyle = 'Flat'
$grpAcc.Controls.Add($btnToggle)

$lblMode = New-Object Windows.Forms.Label
$lblMode.Text = '加速档位:'
$lblMode.Location = New-Object Drawing.Point(16, 86)
$lblMode.AutoSize = $true
$grpAcc.Controls.Add($lblMode)

$rbAuto = New-Object Windows.Forms.RadioButton
$rbAuto.Text = '智能自动 (推荐: 直连极佳不加速 / 偏慢轻度 / 不可达深度)'
$rbAuto.Location = New-Object Drawing.Point(86, 84)
$rbAuto.Size = New-Object Drawing.Size(258, 20)
$grpAcc.Controls.Add($rbAuto)

$rbPage = New-Object Windows.Forms.RadioButton
$rbPage.Text = '强制页面加速 (仅核心域名, 不过度加速)'
$rbPage.Location = New-Object Drawing.Point(86, 106)
$rbPage.Size = New-Object Drawing.Size(258, 20)
$grpAcc.Controls.Add($rbPage)

$rbFull = New-Object Windows.Forms.RadioButton
$rbFull.Text = '强制深度加速 (全部相关域名)'
$rbFull.Location = New-Object Drawing.Point(86, 128)
$rbFull.Size = New-Object Drawing.Size(258, 20)
$grpAcc.Controls.Add($rbFull)

$lblInterval = New-Object Windows.Forms.Label
$lblInterval.Text = '监测间隔(分钟):'
$lblInterval.Location = New-Object Drawing.Point(16, 160)
$lblInterval.AutoSize = $true
$grpAcc.Controls.Add($lblInterval)

$numInterval = New-Object Windows.Forms.NumericUpDown
$numInterval.Location = New-Object Drawing.Point(132, 158)
$numInterval.Size = New-Object Drawing.Size(60, 24)
$numInterval.Minimum = 1
$numInterval.Maximum = 60
$numInterval.Value = 3
$grpAcc.Controls.Add($numInterval)

$btnCheckNow = New-Object Windows.Forms.Button
$btnCheckNow.Text = '立即检测一次'
$btnCheckNow.Location = New-Object Drawing.Point(204, 154)
$btnCheckNow.Size = New-Object Drawing.Size(132, 32)
$btnCheckNow.FlatStyle = 'Flat'
$grpAcc.Controls.Add($btnCheckNow)

$lblAccHint = New-Object Windows.Forms.Label
$lblAccHint.Text = '启用后即使关闭本窗口, 后台仍会持续监测并自动切换线路。'
$lblAccHint.Location = New-Object Drawing.Point(16, 196)
$lblAccHint.Size = New-Object Drawing.Size(320, 40)
$lblAccHint.ForeColor = [Drawing.Color]::DimGray
$grpAcc.Controls.Add($lblAccHint)

# ---------- DNS 改IP ----------
$grpDns = New-Object Windows.Forms.GroupBox
$grpDns.Text = 'DNS 修改 (改 IP)'
$grpDns.Location = New-Object Drawing.Point(20, 348)
$grpDns.Size = New-Object Drawing.Size(350, 120)
$grpDns.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpDns)

$cmbDns = New-Object Windows.Forms.ComboBox
$cmbDns.DropDownStyle = 'DropDownList'
$cmbDns.Location = New-Object Drawing.Point(14, 26)
$cmbDns.Size = New-Object Drawing.Size(200, 24)
foreach ($k in $FwDnsPresets.Keys) { [void]$cmbDns.Items.Add($k) }
$cmbDns.SelectedIndex = 0
$grpDns.Controls.Add($cmbDns)

$btnDnsApply = New-Object Windows.Forms.Button
$btnDnsApply.Text = '应用 DNS'
$btnDnsApply.Location = New-Object Drawing.Point(224, 24)
$btnDnsApply.Size = New-Object Drawing.Size(110, 28)
$btnDnsApply.FlatStyle = 'Flat'
$grpDns.Controls.Add($btnDnsApply)

$lblDnsNow = New-Object Windows.Forms.Label
$lblDnsNow.Location = New-Object Drawing.Point(14, 62)
$lblDnsNow.Size = New-Object Drawing.Size(320, 50)
$lblDnsNow.ForeColor = [Drawing.Color]::DimGray
$grpDns.Controls.Add($lblDnsNow)

# ---------- 网络优化 ----------
$grpOpt = New-Object Windows.Forms.GroupBox
$grpOpt.Text = '全机网络优化'
$grpOpt.Location = New-Object Drawing.Point(388, 348)
$grpOpt.Size = New-Object Drawing.Size(352, 120)
$grpOpt.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpOpt)

$btnOptOn = New-Object Windows.Forms.Button
$btnOptOn.Text = '开启全机优化'
$btnOptOn.Location = New-Object Drawing.Point(16, 24)
$btnOptOn.Size = New-Object Drawing.Size(150, 32)
$btnOptOn.FlatStyle = 'Flat'
$grpOpt.Controls.Add($btnOptOn)

$btnOptOff = New-Object Windows.Forms.Button
$btnOptOff.Text = '恢复系统默认'
$btnOptOff.Location = New-Object Drawing.Point(180, 24)
$btnOptOff.Size = New-Object Drawing.Size(150, 32)
$btnOptOff.FlatStyle = 'Flat'
$grpOpt.Controls.Add($btnOptOff)

$lblOptNow = New-Object Windows.Forms.Label
$lblOptNow.Location = New-Object Drawing.Point(16, 64)
$lblOptNow.Size = New-Object Drawing.Size(320, 46)
$lblOptNow.ForeColor = [Drawing.Color]::DimGray
$grpOpt.Controls.Add($lblOptNow)

# ---------- 日志 ----------
$grpLog = New-Object Windows.Forms.GroupBox
$grpLog.Text = '运行日志 (完整日志: ' + $FwLogPath + ')'
$grpLog.Location = New-Object Drawing.Point(20, 476)
$grpLog.Size = New-Object Drawing.Size(720, 76)
$grpLog.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpLog)

$txtLog = New-Object Windows.Forms.TextBox
$txtLog.Multiline = $true
$txtLog.ReadOnly = $true
$txtLog.ScrollBars = 'Vertical'
$txtLog.Location = New-Object Drawing.Point(10, 18)
$txtLog.Size = New-Object Drawing.Size(700, 50)
$txtLog.Font = New-Object Drawing.Font('Consolas', 8)
$txtLog.BackColor = 'White'
$grpLog.Controls.Add($txtLog)

# ---------- 托盘 ----------
$notify = New-Object Windows.Forms.NotifyIcon
$notify.Icon = [Drawing.SystemIcons]::Application
$notify.Visible = $true
$notify.Text = 'FlashWiFi - 正在后台运行'
$menu = New-Object Windows.Forms.ContextMenuStrip
$miOpen = $menu.Items.Add('打开控制面板')
$miExit = $menu.Items.Add('退出面板(后台继续运行)')
$notify.ContextMenuStrip = $menu
$notify.Add_DoubleClick({ $form.Show(); $form.WindowState = 'Normal' })
$miOpen.Add_Click({ $form.Show(); $form.WindowState = 'Normal' })
$miExit.Add_Click({ $script:RealExit = $true; $form.Close() })

# ================= 逻辑 =================
function Mode-Text { param($m) switch ($m) { 'none' { '未加速(直连极佳)' } 'page' { '页面加速(轻度)' } 'full' { '深度加速(全量)' } default { '检测中...' } } }

$script:RealExit = $false
$script:TickN = 0

$refresh = {
    try {
        $s   = Get-FwSettings
        $st  = Get-FwState
        $watching = Get-FwWatcherRunning $s
        $blockN = (Get-FwActiveBlockMap).Count

        $sb = New-Object Text.StringBuilder
        [void]$sb.AppendLine('后台监测:   ' + $(if ($watching -and $s.enabled) { '运行中 (PID ' + $s.watcherPid + ')' } elseif ($s.enabled) { '已启用, 正在拉起...' } else { '已停止' }))
        [void]$sb.AppendLine('当前档位:   ' + (Mode-Text $st.Mode))
        if ($st.Direct) {
            if ($st.Direct.Reachable) {
                [void]$sb.AppendLine('直连质量:   github.com TCP ' + $st.Direct.TcpMs + ' ms (' + $st.Direct.Probed + ' 条线路)')
            } else {
                [void]$sb.AppendLine('直连质量:   无法直连')
            }
        } else { [void]$sb.AppendLine('直连质量:   尚未检测, 点"立即检测一次"') }
        [void]$sb.AppendLine('最近检查:   ' + $(if ($st.CheckedAt) { $st.CheckedAt.ToString('yyyy-MM-dd HH:mm:ss') } else { '-' }))
        [void]$sb.AppendLine('hosts 条目: ' + $blockN + ' 条')
        if ($st.Entries -and @($st.Entries).Count -gt 0) {
            [void]$sb.AppendLine('')
            [void]$sb.AppendLine('当前线路:')
            foreach ($e in @($st.Entries) | Select-Object -First 6) {
                [void]$sb.AppendLine('  ' + $e.Domain + ' -> ' + $e.IP + ' (' + $e.Latency + 'ms)')
            }
        }
        $lblState.Text = $sb.ToString()

        $btnToggle.Text = $(if ($s.enabled) { '停止加速' } else { '一键启用加速' })
        $btnToggle.BackColor = $(if ($s.enabled) { [Drawing.Color]::FromArgb(190, 60, 60) } else { [Drawing.Color]::FromArgb(18, 52, 86) })

        $script:TickN++
        if (($script:TickN % 2) -eq 0) {
            $dnsLines = @(Get-FwDnsStatus | ForEach-Object { $_.Name + ': ' + $_.Dns })
            $lblDnsNow.Text = '当前 DNS: ' + $(if ($dnsLines.Count) { $dnsLines -join ' | ' } else { '无活动连接' })
            $opt = Get-FwOptimizeStatus
            $lblOptNow.Text = 'TCP 自动调优: ' + $opt + '(normal=系统默认; 开启优化会启用 DCTS/TFO/防网卡休眠等)'
        }
        if (($script:TickN % 3) -eq 0 -and (Test-Path -LiteralPath $FwLogPath)) {
            $tail = @(Get-Content -LiteralPath $FwLogPath -Tail 6 -ErrorAction SilentlyContinue)
            $newTxt = ($tail -join "`r`n")
            if ($txtLog.Text -ne $newTxt) {
                $txtLog.SelectionStart = $txtLog.TextLength
                $txtLog.ScrollToCaret()
                $txtLog.Text = $newTxt
            }
        }
    } catch { }
}

# 启用/停止
$btnToggle.Add_Click({
    try {
        $s = Get-FwSettings
        if (-not $s.enabled) {
            $mode = 'auto'
            if ($rbPage.Checked)  { $mode = 'page' }
            if ($rbFull.Checked)  { $mode = 'full' }
            # 杀掉遗留守护
            if ($s.watcherPid -gt 0) { Stop-Process -Id ([int]$s.watcherPid) -Force -ErrorAction SilentlyContinue }
            $s.enabled = $true; $s.mode = $mode; $s.interval = [int]$numInterval.Value; $s.watcherPid = 0
            Set-FwSettings $s
            $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList @(
                '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), '-Monitor')
            $s.watcherPid = $proc.Id
            Set-FwSettings $s
            Write-FwLog ('面板已启用加速: 档位=' + $mode + ' 间隔=' + $s.interval + '分钟 后台PID=' + $proc.Id) | Out-Null
        } else {
            $s.enabled = $false
            if ($s.watcherPid -gt 0) { Stop-Process -Id ([int]$s.watcherPid) -Force -ErrorAction SilentlyContinue }
            $s.watcherPid = 0
            Set-FwSettings $s
            [void](Remove-FwHostsBlock)
            Update-FwDnsCache
            Write-FwLog '面板已停止加速: 后台退出, hosts 加速条目已清除' | Out-Null
        }
        & $refresh
    } catch {
        [Windows.Forms.MessageBox]::Show('操作失败: ' + $_.Exception.Message, 'FlashWiFi') | Out-Null
    }
})

$btnCheckNow.Add_Click({
    try {
        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), '-Check')
        $lblState.Text = ('检测中...' + "`r`n" + $lblState.Text)
    } catch { }
})

# DNS
$btnDnsApply.Add_Click({
    try {
        $sel = [string]$cmbDns.SelectedItem
        $servers = $FwDnsPresets[$sel]
        if ($null -eq $servers) {
            $n = Restore-FwDns
            [Windows.Forms.MessageBox]::Show(('DNS 已恢复自动获取 ({0} 个连接)。' -f $n), 'FlashWiFi') | Out-Null
        } else {
            $n = Set-FwDns $servers
            if ($n -gt 0) {
                [Windows.Forms.MessageBox]::Show(('已将 {0} 个连接的 DNS 改为 {1}。' -f $n, ($servers -join ' / ')), 'FlashWiFi') | Out-Null
            } else {
                [Windows.Forms.MessageBox]::Show('未找到可用的活动网络连接, DNS 未修改。', 'FlashWiFi') | Out-Null
            }
        }
        & $refresh
    } catch {
        [Windows.Forms.MessageBox]::Show('DNS 操作失败: ' + $_.Exception.Message, 'FlashWiFi') | Out-Null
    }
})

# 网络优化
$btnOptOn.Add_Click({
    try {
        $ok = Enable-FwOptimize
        [Windows.Forms.MessageBox]::Show(('全机网络优化已开启 (' + $ok + '/5 项网络参数生效, 并对活动网卡关闭了"允许计算机关闭此设备以节约电源")。'), 'FlashWiFi') | Out-Null
        & $refresh
    } catch {
        [Windows.Forms.MessageBox]::Show('优化失败: ' + $_.Exception.Message, 'FlashWiFi') | Out-Null
    }
})
$btnOptOff.Add_Click({
    try {
        Disable-FwOptimize
        [Windows.Forms.MessageBox]::Show('已恢复为 Windows 通用默认设置。', 'FlashWiFi') | Out-Null
        & $refresh
    } catch { }
})

# 档位选择变化即保存
$saveMode = {
    try {
        $s = Get-FwSettings
        $mode = 'auto'
        if ($rbPage.Checked) { $mode = 'page' }
        if ($rbFull.Checked) { $mode = 'full' }
        $s.mode = $mode; $s.interval = [int]$numInterval.Value
        Set-FwSettings $s
        Write-FwLog ('档位设置已更新: ' + $mode + ' 间隔 ' + $s.interval + ' 分钟') | Out-Null
    } catch { }
}
$rbAuto.Add_Click($saveMode); $rbPage.Add_Click($saveMode); $rbFull.Add_Click($saveMode)
$numInterval.Add_ValueChanged($saveMode)

# 关闭最小化到托盘
$form.Add_FormClosing({
    if (-not $script:RealExit -and $form.WindowState -ne 'Minimized') {
        $_.Cancel = $true
        $form.Hide()
        $notify.ShowBalloonTip(2000, 'FlashWiFi', '已最小化到托盘。加速监测在后台继续运行。', 'None')
    }
})
$form.Add_Shown({
    $s = Get-FwSettings
    switch ([string]$s.mode) { 'page' { $rbPage.Checked = $true } 'full' { $rbFull.Checked = $true } default { $rbAuto.Checked = $true } }
    $numInterval.Value = [Math]::Min([Math]::Max(1, [int]$s.interval), 60)
    & $refresh
})

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 3000
$timer.Add_Tick($refresh)
$timer.Start()

& $refresh
[void]$form.ShowDialog()
$notify.Visible = $false
$notify.Dispose()
