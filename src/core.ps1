# =====================================================================
# FlashWiFi core.ps1 - 核心引擎
# 职责: 网络质量探测 / 三档智能加速策略 / 候选线路测速 / hosts 管理 /
#       DNS(改IP) 切换 / 全机网络优化 / 状态与日志
# 被 FlashWiFi.ps1 与后台任务点源(dot-source)加载, 不直接运行
# =====================================================================

$ErrorActionPreference = 'Continue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

# ------------------------- 配置区 -------------------------
$script:FwConfig = @{
    # 轻度"页面加速"档位涉及的域名(避免过度加速)
    PageDomains = @('github.com', 'www.github.com', 'codeload.github.com')
    # 深度加速档位涉及的全部域名
    AllDomains  = @(
        'github.com', 'www.github.com', 'codeload.github.com',
        'raw.githubusercontent.com', 'objects.githubusercontent.com',
        'api.github.com', 'gist.github.com', 'gist.githubusercontent.com',
        'avatars.githubusercontent.com'
    )
    # 候选线路来源: 多家公共 DoH DNS, 互为补充; 连续失败自动跳过, 系统 DNS 兜底
    DoHProviders = @(
        @{ Name = 'AliDNS';     Uri = 'https://dns.alidns.com/resolve' },
        @{ Name = 'DNSPod';     Uri = 'https://doh.pub/dns-query' },
        @{ Name = 'GoogleDNS';  Uri = 'https://dns.google/resolve' },
        @{ Name = 'Cloudflare'; Uri = 'https://cloudflare-dns.com/dns-query' }
    )
    # 判定"直连质量极佳"的阈值(毫秒): github.com TCP 443 建连延迟低于该值则不加速
    ExcellentTcpMs = 100
    ProbeTimeoutMs = 1200   # 单条线路 TCP 探测超时
    CandidateCap   = 4      # 每个域名最多实测的候选线路数
    DohTimeoutSec  = 4      # 单个 DoH 服务商解析超时
    Marker    = '# >>> FlashWiFi >>>'
    EndMarker = '# <<< FlashWiFi <<<'
    TaskName  = 'FlashWiFi'
}
$script:FwDohFail = @{}   # DoH 服务商连续失败计数(整进程生命周期内生效)

# ------------------------- 路径区 -------------------------
$script:FwDir      = if ($env:FLASHWIFI_HOME) { $env:FLASHWIFI_HOME } else { Join-Path $env:LOCALAPPDATA 'FlashWiFi' }
try { New-Item -ItemType Directory -Path $FwDir -Force | Out-Null } catch { }
$script:FwLogPath      = Join-Path $FwDir 'flashwifi.log'
$script:FwStatePath    = Join-Path $FwDir 'state.xml'
$script:FwSettingsPath = Join-Path $FwDir 'settings.json'
$script:FwHostsPath    = Join-Path $env:SystemRoot 'system32\drivers\etc\hosts'
$script:FwHostsBackup  = Join-Path $FwDir 'hosts.bak'

# DNS 预设(改 IP 能力): 标签 -> IPv4 DNS 服务器列表
$script:FwDnsPresets = [ordered]@{
    'Cloudflare 1.1.1.1' = @('1.1.1.1', '1.0.0.1')
    'Google 8.8.8.8'     = @('8.8.8.8', '8.8.4.4')
    'AliDNS 223.5.5.5'   = @('223.5.5.5', '223.6.6.6')
    'DNSPod 119.29.29.29' = @('119.29.29.29', '182.254.116.116')
    'AUTO (恢复自动获取)' = $null
}

# ------------------------- 基础工具 -------------------------
function Write-FwLog {
    param([string]$Text)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text
    try { Add-Content -LiteralPath $FwLogPath -Value $line -Encoding UTF8 } catch { }
    return $line
}

function Test-FwPublicIPv4 {
    param([string]$IP)
    if ($IP -notmatch '^(\d{1,3}\.){3}\d{1,3}$') { return $false }
    if ($IP -match '^(10\.|127\.|169\.254\.|192\.168\.|0\.)') { return $false }
    if ($IP -match '^172\.(1[6-9]|2[0-9]|3[01])\.') { return $false }
    return $true
}

function Measure-FwTcpLatency {
    param([string]$IP, [int]$Port = 443, [int]$TimeoutMs = 0)
    if ($TimeoutMs -le 0) { $TimeoutMs = $FwConfig.ProbeTimeoutMs }
    $client = New-Object Net.Sockets.TcpClient
    try {
        $sw  = [Diagnostics.Stopwatch]::StartNew()
        $iar = $client.BeginConnect($IP, $Port, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne($TimeoutMs) -and $client.Connected) {
            $client.EndConnect($iar)
            return $sw.ElapsedMilliseconds
        }
        return -1
    } catch { return -1 } finally { $client.Close() }
}

# ------------------------- 设置与状态 -------------------------
function Get-FwSettings {
    $def = @{ enabled = $false; mode = 'auto'; interval = 3; watcherPid = 0 }
    try {
        if (Test-Path -LiteralPath $FwSettingsPath) {
            $j = Get-Content -LiteralPath $FwSettingsPath -Raw | ConvertFrom-Json
            foreach ($k in @($def.Keys)) { if ($null -ne $j.$k) { $def[$k] = $j.$k } }
        }
    } catch { }
    return $def
}

function Set-FwSettings {
    param([hashtable]$Value)
    try { $Value | ConvertTo-Json -Compress | Set-Content -LiteralPath $FwSettingsPath -Encoding ASCII } catch { }
}

function Set-FwState {
    param($Value)
    try { $Value | Export-Clixml -LiteralPath $FwStatePath -Force -Depth 5 } catch { }
}

function Get-FwState {
    try {
        if (Test-Path -LiteralPath $FwStatePath) { return Import-Clixml -LiteralPath $FwStatePath }
    } catch { }
    return $null
}

function Get-FwWatcherRunning {
    param($Settings)
    if (-not $Settings) { $Settings = Get-FwSettings }
    $wp = [int]$Settings.watcherPid
    if ($wp -le 0) { return $false }
    return [bool](Get-Process -Id $wp -ErrorAction SilentlyContinue)
}

# ------------------------- hosts 管理 -------------------------
function Get-FwHostsBlockText {
    try {
        if (-not (Test-Path -LiteralPath $FwHostsPath)) { return '' }
        $raw = [IO.File]::ReadAllText($FwHostsPath)
        $m = [regex]::Match($raw, [regex]::Escape($FwConfig.Marker) + '(?s).*?' + [regex]::Escape($FwConfig.EndMarker))
        if ($m.Success) { return $m.Value }
    } catch { }
    return ''
}

function Get-FwActiveBlockMap {
    $map = @{}
    $txt = Get-FwHostsBlockText
    if ($txt) {
        foreach ($ln in ($txt -split '\r?\n')) {
            $m = [regex]::Match($ln.Trim(), '^(\d{1,3}(\.\d{1,3}){3})\s+([\w.-]+)')
            if ($m.Success) { $map[$m.Groups[3].Value] = $m.Groups[1].Value }
        }
    }
    return $map
}

function Set-FwHostsReadOnlySafe {
    param([string]$Path, [bool]$Value)
    try {
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.IsReadOnly -ne $Value) { $item.IsReadOnly = [bool]$Value }
    } catch { }
}

function Update-FwHosts {
    param($Routes)   # 数组, 元素含 IP/Domain/Latency/Source
    $orig = $false
    try { $orig = (Get-Item -LiteralPath $FwHostsPath -Force).IsReadOnly } catch { }
    Set-FwHostsReadOnlySafe $FwHostsPath $false
    if (-not (Test-Path -LiteralPath $FwHostsBackup)) {
        try { Copy-Item -LiteralPath $FwHostsPath -Destination $FwHostsBackup -Force } catch { }
    }
    $raw   = [IO.File]::ReadAllText($FwHostsPath)
    $clean = [regex]::Replace($raw, '\r?\n?' + [regex]::Escape($FwConfig.Marker) + '(?s).*?' + [regex]::Escape($FwConfig.EndMarker), '')
    $lines = @($FwConfig.Marker, ('# FlashWiFi auto-generated ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')))
    foreach ($r in $Routes) {
        $lines += ('{0,-24}{1}  # {2}ms via {3}' -f $r.IP, $r.Domain, $r.Latency, $r.Source)
    }
    $lines += $FwConfig.EndMarker
    $new = $clean.TrimEnd("`r", "`n") + "`r`n" + ($lines -join "`r`n") + "`r`n"
    [IO.File]::WriteAllText($FwHostsPath, $new, [Text.Encoding]::ASCII)
    Set-FwHostsReadOnlySafe $FwHostsPath ([bool]$orig)
}

function Remove-FwHostsBlock {
    try { $raw = [IO.File]::ReadAllText($FwHostsPath) } catch { return $false }
    if ($raw.IndexOf($FwConfig.Marker) -lt 0) { return $false }
    $orig = $false
    try { $orig = (Get-Item -LiteralPath $FwHostsPath -Force).IsReadOnly } catch { }
    Set-FwHostsReadOnlySafe $FwHostsPath $false
    $new = [regex]::Replace($raw, '\r?\n?' + [regex]::Escape($FwConfig.Marker) + '(?s).*?' + [regex]::Escape($FwConfig.EndMarker), '')
    [IO.File]::WriteAllText($FwHostsPath, $new, [Text.Encoding]::ASCII)
    Set-FwHostsReadOnlySafe $FwHostsPath ([bool]$orig)
    return $true
}

function Update-FwDnsCache { try { & ipconfig.exe /flushdns | Out-Null } catch { } }

# ------------------------- 候选线路 -------------------------
function Get-FwCandidateIPs {
    param([string]$Domain, [hashtable]$BlockMap)
    $map = @{}
    foreach ($p in $FwConfig.DoHProviders) {
        if ([int]$FwDohFail[$p.Name] -ge 3) { continue }   # 连续失败的服务商本轮起跳过
        try {
            $url  = '{0}?name={1}&type=A' -f $p.Uri, $Domain
            $resp = Invoke-RestMethod -Uri $url -Headers @{ Accept = 'application/dns-json' } -TimeoutSec $FwConfig.DohTimeoutSec
            $script:FwDohFail[$p.Name] = 0
            foreach ($a in @($resp.Answer)) {
                if ($a -and ([int]$a.type -eq 1) -and $a.data) {
                    $ip = [string]$a.data
                    if ((Test-FwPublicIPv4 $ip) -and (-not $map.ContainsKey($ip))) { $map[$ip] = $p.Name }
                }
            }
        } catch {
            $script:FwDohFail[$p.Name] = [int]$FwDohFail[$p.Name] + 1
        }
    }
    # 系统 DNS 兜底/补充: 排除当前 hosts 注入的 IP, 保证测的是"真实直连线路"
    $blockIp = if ($BlockMap -and $BlockMap.ContainsKey($Domain)) { $BlockMap[$Domain] } else { $null }
    try {
        foreach ($addr in [Net.Dns]::GetHostAddresses($Domain)) {
            $ip = $addr.IPAddressToString
            if (-not (Test-FwPublicIPv4 $ip)) { continue }
            if ($blockIp -and $ip -eq $blockIp) { continue }
            if (-not $map.ContainsKey($ip)) { $map[$ip] = 'SystemDNS' }
        }
    } catch { }
    return $map
}

function Select-FwBestRoute {
    param([string]$Domain, [hashtable]$BlockMap)
    $cands = Get-FwCandidateIPs -Domain $Domain -BlockMap $BlockMap
    if ($cands.Count -eq 0) { return $null }
    $best = $null
    foreach ($ip in @($cands.Keys) | Select-Object -First $FwConfig.CandidateCap) {
        $lat = Measure-FwTcpLatency $ip
        if ($lat -lt 0) { continue }
        if ($null -eq $best -or $lat -lt $best.Latency) {
            $best = [pscustomobject]@{ Domain = $Domain; IP = $ip; Latency = $lat; Source = $cands[$ip] }
        }
        if ($lat -le 10) { break }
    }
    return $best
}

# ------------------------- 直连质量基准 -------------------------
function Measure-FwDirectQuality {
    $blockMap = Get-FwActiveBlockMap
    $pool = Get-FwCandidateIPs -Domain 'github.com' -BlockMap $blockMap
    if ($pool.Count -eq 0) {
        return [pscustomobject]@{ Reachable = $false; TcpMs = -1; Probed = 0 }
    }
    $best = -1; $probed = 0
    foreach ($ip in @($pool.Keys) | Select-Object -First 4) {
        $lat = Measure-FwTcpLatency $ip
        $probed++
        if ($lat -lt 0) { continue }
        if ($best -lt 0 -or $lat -lt $best) { $best = $lat }
        if ($best -le 10) { break }
    }
    return [pscustomobject]@{ Reachable = ($best -ge 0); TcpMs = $best; Probed = $probed }
}

# ------------------------- 智能加速主循环 -------------------------
# 三档策略(Mode=auto 时自动判定):
#   none  直连且 TCP<=ExcellentTcpMs      -> 不加速(已有条目自动清除)
#   page  直连但慢                         -> 轻度页面加速(仅核心域名)
#   full  直连不可达                       -> 深度加速(全部域名)
# 手动档位: page / full 直接强制执行对应策略
# -ReportOnly 仅检测不写 hosts; -WriteHosts 强制写入一次
function Invoke-FwCycle {
    param(
        [string]$Mode = 'auto',
        [hashtable]$LastMap = $null,
        [switch]$WriteHosts,
        [switch]$ReportOnly
    )
    $q = Measure-FwDirectQuality
    $effective = $Mode
    if ($Mode -eq 'auto') {
        if (-not $q.Reachable) { $effective = 'full' }
        elseif ($q.TcpMs -le $FwConfig.ExcellentTcpMs) { $effective = 'none' }
        else { $effective = 'page' }
    }

    $makeState = {
        param($eff)
        [pscustomobject]@{
            CheckedAt  = Get-Date
            Direct     = $q
            Mode       = $eff
            ModeConfig = $Mode
            Entries    = @()
        }
    }

    if ($effective -eq 'none') {
        $removed = $false
        if (-not $ReportOnly) {
            $removed = Remove-FwHostsBlock
            if ($removed) { Update-FwDnsCache }
        }
        Write-FwLog ('档位=none 直连极佳(github.com TCP {0}ms) 不加速{1}' -f $q.TcpMs, $(if ($removed) { ' | 已自动移除 hosts 条目' } else { '' })) | Out-Null
        $st = & $makeState 'none'
        Set-FwState $st
        return @{ State = $st; LastMap = @{} }
    }

    $domainSet = if ($effective -eq 'page') { $FwConfig.PageDomains } else { $FwConfig.AllDomains }
    $blockMap  = Get-FwActiveBlockMap
    $routes    = @()
    foreach ($d in $domainSet) {
        $r = $null
        try { $r = Select-FwBestRoute -Domain $d -BlockMap $blockMap } catch { }
        if ($r) { $routes += [pscustomobject]$r }
    }

    $st = & $makeState $effective
    $st.Entries = $routes

    if ($routes.Count -eq 0) {
        Write-FwLog ('档位={0} 但未测出任何可用线路(网络异常?), 保持现状继续监测' -f $effective) | Out-Null
        Set-FwState $st
        return @{ State = $st; LastMap = if ($LastMap) { $LastMap } else { @{} } }
    }

    if ($ReportOnly) {
        Write-FwLog ('档位={0}(仅检测) 候选最快: {1}' -f $effective, (($routes | ForEach-Object { '{0}={1}ms' -f $_.Domain, $_.Latency }) -join ' ')) | Out-Null
        Set-FwState $st
        return @{ State = $st; LastMap = $LastMap }
    }

    $newMap = @{}
    foreach ($r in $routes) { $newMap[$r.Domain] = $r.IP }
    $changed = [bool]$WriteHosts
    if (-not $changed) {
        if (-not $LastMap -or $LastMap.Count -ne $newMap.Count) { $changed = $true }
        else {
            foreach ($k in $newMap.Keys) { if ($LastMap[$k] -ne $newMap[$k]) { $changed = $true; break } }
        }
    }
    if ($changed) {
        try {
            Update-FwHosts $routes
            Update-FwDnsCache
            Write-FwLog ('档位={0} 已切换最快线路 {1}/{2} 个域名 (直连TCP={3}ms)' -f $effective, $routes.Count, $domainSet.Count, $q.TcpMs) | Out-Null
        } catch {
            Write-FwLog ('写入 hosts 失败: ' + $_.Exception.Message) | Out-Null
        }
    } else {
        Write-FwLog ('档位={0} 直连TCP={1}ms 线路无变化' -f $effective, $q.TcpMs) | Out-Null
    }
    Set-FwState $st
    return @{ State = $st; LastMap = $newMap }
}

# 后台守护进程主循环: 行为完全由 settings.json 驱动
function Start-FwMonitorLoop {
    $lastMap = @{}
    Write-FwLog ("后台监测进程启动 PID=" + $PID) | Out-Null
    while ($true) {
        try {
            $s = Get-FwSettings
            if ([int]$s.watcherPid -ne $PID) { break }   # 被新进程接管或已被停止
            if ($s.enabled) {
                $res = Invoke-FwCycle -Mode ([string]$s.mode) -LastMap $lastMap
                $lastMap = $res.LastMap
            }
            $wait = [int]$s.interval
            if ($wait -lt 1) { $wait = 3 }
            Start-Sleep -Seconds ($wait * 60)
        } catch {
            Write-FwLog ('监测循环异常: ' + $_.Exception.Message) | Out-Null
            Start-Sleep -Seconds 15
        }
    }
    Write-FwLog ("后台监测进程退出 PID=" + $PID) | Out-Null
}

# ------------------------- DNS(改IP) 能力 -------------------------
function Get-FwActiveAdapters {
    try {
        return @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })
    } catch { return @() }
}

function Get-FwDnsStatus {
    $out = @()
    try {
        foreach ($a in Get-FwActiveAdapters) {
            $dns = (Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses
            $out += [pscustomobject]@{ Name = $a.Name; Dns = (@($dns) -join ', ') }
        }
    } catch { }
    return $out
}

function Set-FwDns {
    param([string[]]$Servers)
    $n = 0; $err = ''
    foreach ($a in Get-FwActiveAdapters) {
        try {
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $Servers -ErrorAction Stop
            $n++
        } catch { $err = $_.Exception.Message }
    }
    Update-FwDnsCache
    if ($n -gt 0) { Write-FwLog ('DNS(改IP) 已切换为 ' + ($Servers -join ' / ') + ' 影响 ' + $n + ' 个连接') | Out-Null }
    elseif ($err) { Write-FwLog ('DNS 切换失败: ' + $err) | Out-Null }
    return $n
}

function Restore-FwDns {
    $n = 0
    foreach ($a in Get-FwActiveAdapters) {
        try {
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses -ErrorAction Stop
            $n++
        } catch { }
    }
    Update-FwDnsCache
    Write-FwLog ('DNS 已恢复自动获取 (' + $n + ' 个连接)') | Out-Null
    return $n
}

# ------------------------- 全机网络优化 -------------------------
function Get-FwOptimizeStatus {
    try {
        $t = (& netsh.exe int tcp show global 2>$null) -join "`n"
        if ($t -match 'autotuning\s+\S*\s*:\s*(\w+)')   { return $Matches[1] }
        if ($t -match '接收窗口自动调节级别\s*:\s*(\w+)') { return $Matches[1] }
    } catch { }
    return 'unknown'
}

function Enable-FwOptimize {
    $cmds = @(
        'int tcp set global autotuninglevel=normal',
        'int tcp set global dcts=enabled',
        'int tcp set global fastopen=enabled',
        'int tcp set global initialrto=2000',
        'int ip set global taskoffload=enabled'
    )
    $ok = 0
    foreach ($c in $cmds) {
        try { & netsh.exe ($c -split ' ') 2>$null | Out-Null; $ok++ } catch { }
    }
    foreach ($a in Get-FwActiveAdapters) {
        try { Set-NetAdapterPowerManagement -Name $a.Name -AllowComputerToTurnOffAdapter Disabled -ErrorAction Stop } catch { }
    }
    Update-FwDnsCache
    Write-FwLog ('全机网络优化已开启: TCP自动调优/DCTS/TFO/RTO/任务卸载/网卡防休眠 (' + $ok + '/5 项生效)') | Out-Null
    return $ok
}

function Disable-FwOptimize {
    $cmds = @(
        'int tcp set global autotuninglevel=normal',
        'int tcp set global dcts=enabled',
        'int tcp set global fastopen=disabled',
        'int tcp set global initialrto=3000',
        'int ip set global taskoffload=enabled'
    )
    foreach ($c in $cmds) { try { & netsh.exe ($c -split ' ') 2>$null | Out-Null } catch { } }
    foreach ($a in Get-FwActiveAdapters) {
        try { Set-NetAdapterPowerManagement -Name $a.Name -AllowComputerToTurnOffAdapter Enabled -ErrorAction SilentlyContinue } catch { }
    }
    Update-FwDnsCache
    Write-FwLog '网络优化已恢复为 Windows 通用默认设置' | Out-Null
    return $true
}
