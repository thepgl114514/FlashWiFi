# =====================================================================
# FlashWiFi.ps1 v1.1 - 控制面板 (图形界面 + 托盘 + 后台守护调度)
# 用法:
#   双击 FlashWiFi.cmd           打开控制面板(自动申请管理员)
#   FlashWiFi.ps1 -Monitor       以后台守护进程方式运行(由面板启动)
#   FlashWiFi.ps1 -Check         立即执行一次检测轮(由面板触发)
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
$form.Text = 'FlashWiFi v1.1 - Windows 网络加速工具箱'
$form.ClientSize = New-Object Drawing.Size(820, 640)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.BackColor = [Drawing.Color]::White

$title = New-Object Windows.Forms.Label
$title.Text = 'FlashWiFi'
$title.Font = New-Object Drawing.Font('Segoe UI', 20, [Drawing.FontStyle]::Bold)
$title.ForeColor = [Drawing.Color]::FromArgb(18, 52, 86)
$title.Location = New-Object Drawing.Point(20, 12)
$title.AutoSize = $true
$form.Controls.Add($title)

$subtitle = New-Object Windows.Forms.Label
$subtitle.Text = '自动监测 · 三档智能加速 · DNS 改 IP · GitHub 专项优化 · 后台常驻'
$subtitle.Font = New-Object Drawing.Font('Segoe UI', 9)
$subtitle.ForeColor = [Drawing.Color]::Gray
$subtitle.Location = New-Object Drawing.Point(24, 56)
$subtitle.AutoSize = $true
$form.Controls.Add($subtitle)

# ---------- 状态卡片 ----------
$grpStatus = New-Object Windows.Forms.GroupBox
$grpStatus.Text = '实时状态'
$grpStatus.Location = New-Object Drawing.Point(20, 82)
$grpStatus.Size = New-Object Drawing.Size(380, 300)
$grpStatus.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpStatus)

$lblState = New-Object Windows.Forms.Label
$lblState.Location = New-Object Drawing.Point(14, 24)
$lblState.Size = New-Object Drawing.Size(354, 266)
$grpStatus.Controls.Add($lblState)

# ---------- 加速控制 ----------
$grpAcc = New-Object Windows.Forms.GroupBox
$grpAcc.Text = 'GitHub 加速'
$grpAcc.Location = New-Object Drawing.Point(418, 82)
$grpAcc.Size = New-Object Drawing.Size(382, 300)
$grpAcc.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpAcc)

$btnToggle = New-Object Windows.Forms.Button
$btnToggle.Text = '一键启用加速'
$btnToggle.Location = New-Object Drawing.Point(16, 26)
$btnToggle.Size = New-Object Drawing.Size(350, 44)
$btnToggle.Font = New-Object Drawing.Font('Segoe UI', 12, [Drawing.FontStyle]::Bold)
$btnToggle.BackColor = [Drawing.Color]::FromArgb(18, 52, 86)
$btnToggle.ForeColor = 'White'
$btnToggle.FlatStyle = 'Flat'
$grpAcc.Controls.Add($btnToggle)

$lblMode = New-Object Windows.Forms.Label
$lblMode.Text = '加速档位:'
$lblMode.Location = New-Object Drawing.Point(16, 84)
$lblMode.AutoSize = $true
$grpAcc.Controls.Add($lblMode)

$rbAuto = New-Object Windows.Forms.RadioButton
$rbAuto.Text = '智能自动 (极佳不加速/偏慢轻度/不可达深度)'
$rbAuto.Location = New-Object Drawing.Point(86, 82)
$rbAuto.Size = New-Object Drawing.Size(286, 20)
$grpAcc.Controls.Add($rbAuto)

$rbPage = New-Object Windows.Forms.RadioButton
$rbPage.Text = '强制页面加速 (仅核心域名, 不过度加速)'
$rbPage.Location = New-Object Drawing.Point(86, 104)
$rbPage.Size = New-Object Drawing.Size(286, 20)
$grpAcc.Controls.Add($rbPage)

$rbFull = New-Object Windows.Forms.RadioButton
$rbFull.Text = '强制深度加速 (全部 13 个专项域名)'
$rbFull.Location = New-Object Drawing.Point(86, 126)
$rbFull.Size = New-Object Drawing.Size(286, 20)
$grpAcc.Controls.Add($rbFull)

$lblInterval = New-Object Windows.Forms.Label
$lblInterval.Text = '监测间隔(分钟):'
$lblInterval.Location = New-Object Drawing.Point(16, 158)
$lblInterval.AutoSize = $true
$grpAcc.Controls.Add($lblInterval)

$numInterval = New-Object Windows.Forms.NumericUpDown
$numInterval.Location = New-Object Drawing.Point(132, 156)
$numInterval.Size = New-Object Drawing.Size(60, 24)
$numInterval.Minimum = 1
$numInterval.Maximum = 60
$numInterval.Value = 3
$grpAcc.Controls.Add($numInterval)

$btnCheckNow = New-Object Windows.Forms.Button
$btnCheckNow.Text = '立即检测 + GitHub 体检'
$btnCheckNow.Location = New-Object Drawing.Point(204, 152)
$btnCheckNow.Size = New-Object Drawing.Size(162, 32)
$btnCheckNow.FlatStyle = 'Flat'
$grpAcc.Controls.Add($btnCheckNow)

$lblAccHint = New-Object Windows.Forms.Label
$lblAccHint.Text = '启用后即使关闭本窗口, 后台仍持续监测并自动切换; 每次测速结果会存入 IP 转发记录, 越用选线越快越准。'
$lblAccHint.Location = New-Object Drawing.Point(16, 196)
$lblAccHint.Size = New-Object Drawing.Size(350, 46)
$lblAccHint.ForeColor = [Drawing.Color]::DimGray
$grpAcc.Controls.Add($lblAccHint)

# ---------- DNS 改IP ----------
$grpDns = New-Object Windows.Forms.GroupBox
$grpDns.Text = 'DNS 修改 (改 IP) · v1.1 扩充转发记录'
$grpDns.Location = New-Object Drawing.Point(20, 396)
$grpDns.Size = New-Object Drawing.Size(380, 158)
$grpDns.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpDns)

$cmbDns = New-Object Windows.Forms.ComboBox
$cmbDns.DropDownStyle = 'DropDownList'
$cmbDns.Location = New-Object Drawing.Point(14, 26)
$cmbDns.Size = New-Object Drawing.Size(216, 24)
foreach ($k in $FwDnsPresets.Keys) { [void]$cmbDns.Items.Add($k) }
$cmbDns.SelectedIndex = 0
$grpDns.Controls.Add($cmbDns)

$lblCustom = New-Object Windows.Forms.Label
$lblCustom.Text = '自定义:'
$lblCustom.Location = New-Object Drawing.Point(14, 60)
$lblCustom.AutoSize = $true
$grpDns.Controls.Add($lblCustom)

$txtCustomDns = New-Object Windows.Forms.TextBox
$txtCustomDns.Location = New-Object Drawing.Point(64, 57)
$txtCustomDns.Size = New-Object Drawing.Size(166, 24)
$txtCustomDns.PlaceholderText = '如 1.1.1.1 8.8.8.8'
$grpDns.Controls.Add($txtCustomDns)

$btnDnsApply = New-Object Windows.Forms.Button
$btnDnsApply.Text = '应用 DNS'
$btnDnsApply.Location = New-Object Drawing.Point(240, 24)
$btnDnsApply.Size = New-Object Drawing.Size(126, 30)
$btnDnsApply.FlatStyle = 'Flat'
$grpDns.Controls.Add($btnDnsApply)

$btnDnsRestore = New-Object Windows.Forms.Button
$btnDnsRestore.Text = '恢复自动'
$btnDnsRestore.Location = New-Object Drawing.Point(240, 56)
$btnDnsRestore.Size = New-Object Drawing.Size(126, 28)
$btnDnsRestore.FlatStyle = 'Flat'
$grpDns.Controls.Add($btnDnsRestore)

$lblDnsNow = New-Object Windows.Forms.Label
$lblDnsNow.Location = New-Object Drawing.Point(14, 92)
$lblDnsNow.Size = New-Object Drawing.Size(352, 60)
$lblDnsNow.ForeColor = [Drawing.Color]::DimGray
$grpDns.Controls.Add($lblDnsNow)

# ---------- 网络优化 ----------
$grpOpt = New-Object Windows.Forms.GroupBox
$grpOpt.Text = '系统优化 (全机 + GitHub 专项)'
$grpOpt.Location = New-Object Drawing.Point(418, 396)
$grpOpt.Size = New-Object Drawing.Size(382, 158)
$grpOpt.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpOpt)

$btnOptOn = New-Object Windows.Forms.Button
$btnOptOn.Text = '开启全机网络优化'
$btnOptOn.Location = New-Object Drawing.Point(16, 24)
$btnOptOn.Size = New-Object Drawing.Size(168, 32)
$btnOptOn.FlatStyle = 'Flat'
$grpOpt.Controls.Add($btnOptOn)

$btnOptOff = New-Object Windows.Forms.Button
$btnOptOff.Text = '恢复系统默认'
$btnOptOff.Location = New-Object Drawing.Point(198, 24)
$btnOptOff.Size = New-Object Drawing.Size(168, 32)
$btnOptOff.FlatStyle = 'Flat'
$grpOpt.Controls.Add($btnOptOff)

$btnGitOn = New-Object Windows.Forms.Button
$btnGitOn.Text = '开启 Git 专项调优'
$btnGitOn.Location = New-Object Drawing.Point(16, 62)
$btnGitOn.Size = New-Object Drawing.Size(168, 32)
$btnGitOn.FlatStyle = 'Flat'
$grpOpt.Controls.Add($btnGitOn)

$btnGitOff = New-Object Windows.Forms.Button
$btnGitOff.Text = '还原 Git 设置'
$btnGitOff.Location = New-Object Drawing.Point(198, 62)
$btnGitOff.Size = New-Object Drawing.Size(168, 32)
$btnGitOff.FlatStyle = 'Flat'
$grpOpt.Controls.Add($btnGitOff)

$lblOptNow = New-Object Windows.Forms.Label
$lblOptNow.Location = New-Object Drawing.Point(16, 102)
$lblOptNow.Size = New-Object Drawing.Size(350, 50)
$lblOptNow.ForeColor = [Drawing.Color]::DimGray
$grpOpt.Controls.Add($lblOptNow)

# ---------- 日志 ----------
$grpLog = New-Object Windows.Forms.GroupBox
$grpLog.Text = '运行日志 (完整日志: ' + $FwLogPath + ')'
$grpLog.Location = New-Object Drawing.Point(20, 562)
$grpLog.Size = New-Object Drawing.Size(780, 70)
$grpLog.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.Controls.Add($grpLog)

$txtLog = New-Object Windows.Forms.TextBox
$txtLog.Multiline = $true
$txtLog.ReadOnly = $true
$txtLog.ScrollBars = 'Vertical'
$txtLog.Location = New-Object Drawing.Point(10, 16)
$txtLog.Size = New-Object Drawing.Size(760, 46)
$txtLog.Font = New-Object Drawing.Font('Consolas', 8)
$txtLog.BackColor = 'White'
$grpLog.Controls.Add($txtLog)

# ---------- 托盘 ----------
$notify = New-Object Windows.Forms.NotifyIcon
$notify.Icon = [Drawing.SystemIcons]::Application
$notify.Visible = $true
$notify.Text = 'FlashWiFi - 后台运行中'
$menu = New-Object Windows.Forms.ContextMenuStrip
$miOpen = $menu.Items.Add('打开控制面板')
$miExit = $menu.Items.Add('退出面板(后台继续运行)')
$notify.ContextMenuStrip = $menu
$notify.Add_DoubleClick({ $form.Show(); $form.WindowState = 'Normal' })
$miOpen.Add_Click({ $form.Show(); $form.WindowState = 'Normal' })
$miExit.Add_Click({ $script:RealExit = $true; $form.Close() })

# ================= 逻辑 =================
function Mode-Text { param($m) switch ($m) { 'none' { '未加速(直连极佳)' } 'page' { '页面加速(轻度)' } 'full' { '深度加速(13 域名)' } default { '检测中...' } } }

$script:RealExit = $false
$script:TickN = 0

$refresh = {
    try {
        $s   = Get-FwSettings
        $st  = Get-FwState
        $watching = Get-FwWatcherRunning $s
        $blockN = (Get-FwActiveBlockMap).Count
        $ips = Get-FwIpRecordStats

        $sb = New-Object Text.StringBuilder
        [void]$sb.AppendLine('后台监测:   ' + $(if ($watching -and $s.enabled) { '运行中 (PID ' + $s.watcherPid + ')' } elseif ($s.enabled) { '已启用, 正在拉起...' } else { '已停止' }))
        [void]$sb.AppendLine('当前档位:   ' + (Mode-Text $st.Mode))
        if ($st.Direct) {
            if ($st.Direct.Reachable) {
                [void]$sb.AppendLine('直连质量:   github.com TCP ' + $st.Direct.TcpMs + ' ms')
            } else {
                [void]$sb.AppendLine('直连质量:   无法直连 -> 深度加速')
            }
        } else { [void]$sb.AppendLine('直连质量:   尚未检测, 点下方检测按钮') }
        if ($st.Boost -and @($st.Boost.Rows).Count) {
            foreach ($r in @($st.Boost.Rows)) {
                [void]$sb.AppendLine('  ' + $r.Name + ': HTTP ' + $r.Code + ' / ' + $r.SpeedKBps + ' KB/s')
            }
        }
        [void]$sb.AppendLine('IP 记录:    ' + $ips.Records + ' 条 / ' + $ips.Domains + ' 个域名')
        [void]$sb.AppendLine('hosts 条目: ' + $blockN + ' 条   最近检查: ' + $(if ($st.CheckedAt) { $st.CheckedAt.ToString('HH:mm:ss') } else { '-' }))
        if ($st.Entries -and @($st.Entries).Count -gt 0) {
            [void]$sb.AppendLine('当前线路:')
            foreach ($e in @($st.Entries) | Select-Object -First 5) {
                [void]$sb.AppendLine('  ' + $e.Domain + ' -> ' + $e.IP + ' (' + $e.Latency + 'ms,' + $e.Source + ')')
            }
        }
        $lblState.Text = $sb.ToString()

        $btnToggle.Text = $(if ($s.enabled) { '停止加速' } else { '一键启用加速' })
        $btnToggle.BackColor = $(if ($s.enabled) { [Drawing.Color]::FromArgb(190, 60, 60) } else { [Drawing.Color]::FromArgb(18, 52, 86) })

        $script:TickN++
        if (($script:TickN % 2) -eq 0) {
            $dnsLines = @(Get-FwDnsStatus | ForEach-Object { $_.Name + ': ' + $_.Dns })
            $lblDnsNow.Text = '当前 DNS: ' + $(if ($dnsLines.Count) { $dnsLines -join ' | ' } else { '无活动连接' })
            $lblOptNow.Text = 'TCP 自动调优: ' + (Get-FwOptimizeStatus) + ' | Git 调优: ' + (Get-FwGitTuningStatus) + ' (含 git:// 重定向防护)'
        }
        if (($script:TickN % 3) -eq 0 -and (Test-Path -LiteralPath $FwLogPath)) {
            $newTxt = @(Get-Content -LiteralPath $FwLogPath -Tail 5 -ErrorAction SilentlyContinue) -join "`r`n"
            if ($txtLog.Text -ne $newTxt) { $txtLog.Text = $newTxt }
        }
    } catch { }
}

# 启用/停止
$btnToggle.Add_Click({
    try {
        $s = Get-FwSettings
        if (-not $s.enabled) {
            $mode = 'auto'
            if ($rbPage.Checked) { $mode = 'page' }
            if ($rbFull.Checked) { $mode = 'full' }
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

# 立即检测(仅检测, 不改 hosts; 含 GitHub 体检)
$btnCheckNow.Add_Click({
    try {
        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), '-Check')
        $lblState.Text = ('检测 + GitHub 体检进行中, 约 10-30 秒...' + "`r`n" + $lblState.Text)
    } catch { }
})

# DNS 应用(预设或自定义)
$btnDnsApply.Add_Click({
    try {
        $servers = $null
        $custom = $txtCustomDns.Text.Trim()
        if ($custom) {
            $servers = @($custom -split '[,\s;]+' | Where-Object { $_ })
            $bad = @($servers | Where-Object { $_ -notmatch '^(\d{1,3}\.){3}\d{1,3}$' })
            if ($bad.Count) { [Windows.Forms.MessageBox]::Show('自定义 DNS 格式不正确: ' + ($bad -join ' '), 'FlashWiFi') | Out-Null; return }
        } else {
            $servers = $FwDnsPresets[[string]$cmbDns.SelectedItem]
        }
        if ($null -eq $servers -or @($servers).Count -eq 0) {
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
$btnDnsRestore.Add_Click({
    try { $n = Restore-FwDns; [Windows.Forms.MessageBox]::Show(('DNS 已恢复自动获取 ({0} 个连接)。' -f $n), 'FlashWiFi') | Out-Null; & $refresh } catch { }
})

# 全机网络优化
$btnOptOn.Add_Click({
    try {
        $ok = Enable-FwOptimize
        [Windows.Forms.MessageBox]::Show(('全机网络优化已开启 (' + $ok + '/5 项网络参数生效, 并关闭了活动网卡的省电断连开关)。'), 'FlashWiFi') | Out-Null
        & $refresh
    } catch {
        [Windows.Forms.MessageBox]::Show('优化失败: ' + $_.Exception.Message, 'FlashWiFi') | Out-Null
    }
})
$btnOptOff.Add_Click({
    try { Disable-FwOptimize; [Windows.Forms.MessageBox]::Show('已恢复为 Windows 通用默认设置。', 'FlashWiFi') | Out-Null; & $refresh } catch { }
})

# Git 专项调优
$btnGitOn.Add_Click({
    try {
        $ok = Set-FwGitTuning
        [Windows.Forms.MessageBox]::Show(('GitHub 专项 Git 调优已开启 (' + $ok + ' 项全局配置, 原值已备份, 可随时还原)。'), 'FlashWiFi') | Out-Null
        & $refresh
    } catch {
        [Windows.Forms.MessageBox]::Show('Git 调优失败: ' + $_.Exception.Message, 'FlashWiFi') | Out-Null
    }
})
$btnGitOff.Add_Click({
    try { $n = Reset-FwGitTuning; [Windows.Forms.MessageBox]::Show(('Git 设置已还原 (' + $n + ' 项)。'), 'FlashWiFi') | Out-Null; & $refresh } catch { }
})

# 档位选择即保存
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
        $notify.ShowBalloonTip(2000, 'FlashWiFi', '已最小化到托盘, 加速监测在后台继续运行。', 'None')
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
