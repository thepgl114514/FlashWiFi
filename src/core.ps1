# =====================================================================
# FlashWiFi core.ps1 v1.1 - 核心引擎
# 职责: 网络质量探测 / 三档智能加速策略 / 候选线路测速 / IP 记录缓存 /
#       hosts 管理 / DNS(改IP) 切换 / GitHub 专项优化 / 全机网络优化
# 被 FlashWiFi.ps1 与后台守护进程点源(dot-source)加载, 不直接运行
# =====================================================================

$ErrorActionPreference = 'Continue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

# ------------------------- 配置区 -------------------------
$script:FwConfig = @{
    # 轻度"页面加速"档位涉及的域名(避免过度加速)
    PageDomains = @('github.com', 'www.github.com', 'codeload.github.com', 'raw.githubusercontent.com')
    # 深度加速档位涉及的全部域名 (v1.1 由 9 个扩充到 13 个 GitHub 专项域名)
    AllDomains  = @(
        'github.com', 'www.github.com', 'codeload.github.com',
        'raw.githubusercontent.com', 'objects.githubusercontent.com',
        'github-releases.githubusercontent.com', 'release-assets.githubusercontent.com',
        'media.githubusercontent.com', 'cloud.githubusercontent.com',
        'camo.githubusercontent.com', 'api.github.com',
        'gist.github.com', 'ghcr.io'
    )
    # 候选线路来源: 多家公共 DoH DNS, 互为补充; 连续失败自动跳过, 系统 DNS 兜底
    DoHProviders = @(
        @{ Name = 'AliDNS';     Uri = 'https://dns.alidns.com/resolve' },
        @{ Name = 'DNSPod';     Uri = 'https://doh.pub/dns-query' },
        @{ Name = 'GoogleDNS';  Uri = 'https://dns.google/resolve' },
        @{ Name = 'Cloudflare'; Uri = 'https://cloudflare-dns.com/dns-query' }
    )
    ExcellentTcpMs = 100      # 直连极佳阈值(github.com TCP 443 建连延迟)
    ProbeTimeoutMs = 1200     # 单条线路 TCP 探测超时
    CandidateCap   = 5        # 每个域名最多实测的候选线路数
    DohTimeoutSec  = 4        # 单个 DoH 服务商解析超时
    IpRecordTtlDays = 7       # IP 记录缓存有效期
    IpRecordCap     = 12      # 每个域名保留的 IP 记录上限
    Marker    = '# >>> FlashWiFi >>>'
    EndMarker = '# <<< FlashWiFi <<<'
}
$script:FwDohFail = @{}   # DoH 服务商连续失败计数(进程生命周期内)

# ------------------------- 路径区 -------------------------
$script:FwDir       = if ($env:FLASHWIFI_HOME) { $env:FLASHWIFI_HOME } else { Join-Path $env:LOCALAPPDATA 'FlashWiFi' }
try { New-Item -ItemType Directory -Path $FwDir -Force | Out-Null } catch { }
$script:FwLogPath      = Join-Path $FwDir 'flashwifi.log'
$script:FwStatePath    = Join-Path $FwDir 'state.xml'
$script:FwSettingsPath = Join-Path $FwDir 'settings.json'
$script:FwIpCachePath  = Join-Path $FwDir 'ipcache.json'
$script:FwGitTunePath  = Join-Path $FwDir 'gittune.json'
$script:FwHostsPath    = Join-Path $env:SystemRoot 'system32\drivers\etc\hosts'
$script:FwHostsBackup  = Join-Path $FwDir 'hosts.bak'

# DNS 预设(改 IP 能力, v1.1 扩充): 标签 -> IPv4 DNS 服务器列表
$script:FwDnsPresets = [ordered]@{
    'Cloudflare 1.1.1.1'        = @('1.1.1.1', '1.0.0.1')
    'Google 8.8.8.8'            = @('8.8.8.8', '8.8.4.4')
    'Quad9 9.9.9.9 (安全)'      = @('9.9.9.9', '149.112.112.112')
    'AdGuard (无广告/无恶意)'   = @('94.140.14.14', '94.140.15.15')
    'ControlD (Family 过滤)'    = @('76.76.2.3', '76.76.10.3')
    '阿里 AliDNS 223.5.5.5'     = @('223.5.5.5', '223.6.6.6')
    '腾讯 DNSPod 119.29.29.29'  = @('119.29.29.29', '182.254.116.116')
    '114 DNS'                   = @('114.114.114.114', '114.114.115.115')
    'Hinet 中华电信'            = @('168.95.1.1', '168.95.192.1')
    'Yandex (无广告)'           = @('77.88.8.3', '77.88.8.7')
    'OpenDNS FamilyShield'      = @('208.67.222.123', '208.67.220.123')
    'AUTO (恢复自动获取)'       = $null
}

# Git 专项调优项: 键 -> 推荐值
$script:FwGitTune = [ordered]@{
    'http.postBuffer'        = '524288000'   # 500MB, 避免大仓库 push 因缓冲不足失败
    'http.lowSpeedLimit'     = '1000'        # 低于 1KB/s 判定卡死
    'http.lowSpeedTime'      = '60'          # 持续 60 秒才中止, 避免永久挂起
    'fetch.parallel'         = '4'           # 子模块/并行抓取
    'core.compression'       = '6'           # 打包压缩级别, 换取传输量
    'remote.origin.proxy'    = $null
    'url.https://github.com/.insteadOf' = 'git://github.com/'   # 禁止不安全的 git:// 协议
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

function Get-FwJson {
    param([string]$Path, $Default)
    try {
        if (Test-Path -LiteralPath $Path) {
            return (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json)
        }
    } catch { }
    return $Default
}

function Set-FwJson {
    param([string]$Path, $Value)
    try { $Value | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $Path -Encoding UTF8 } catch { }
}

# ------------------------- 设置与状态 -------------------------
function Get-FwSettings {
    $def = @{ enabled = $false; mode = 'auto'; interval = 3; watcherPid = 0 }
    $j = Get-FwJson -Path $FwSettingsPath -Default $null
    if ($j) { foreach ($k in @($def.Keys)) { if ($null -ne $j.$k) { $def[$k] = $j.$k } } }
    return $def
}

function Set-FwSettings {
    param([hashtable]$Value)
    Set-FwJson -Path $FwSettingsPath -Value $Value
}

function Set-FwState {
    param($Value)
    try { $Value | Export-Clixml -LiteralPath $FwStatePath -Force -Depth 6 } catch { }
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

# ------------------------- IP 记录缓存 (v1.1) -------------------------
# 结构: @{ domain = @( @{ip=;ms=;src=;ts=} ) }
function Read-FwIpCache {
    $raw = Get-FwJson -Path $FwIpCachePath -Default $null
    $map = @{}
    if ($raw) {
        try {
            foreach ($p in $raw.PSObject.Properties) {
                $arr = @()
                foreach ($it in @($p.Value)) {
                    if (-not $it.ip) { continue }
                    $ts = [datetime]$it.ts
                    if ((Get-Date) - $ts -gt [TimeSpan]::FromDays($FwConfig.IpRecordTtlDays)) { continue }
                    $arr += @{ ip = [string]$it.ip; ms = [int]$it.ms; src = [string]$it.src; ts = $it.ts }
                }
                if ($arr.Count) { $map[$p.Name] = $arr }
            }
        } catch { }
    }
    return $map
}

function Add-FwIpRecord {
    param([string]$Domain, [string]$IP, [int]$Ms, [string]$Source)
    if (-not (Test-FwPublicIPv4 $IP)) { return }
    $cache = Read-FwIpCache
    $list = @()
    if ($cache.ContainsKey($Domain)) { $list = @($cache[$Domain]) }
    $hit = $list | Where-Object { $_.ip -eq $IP } | Select-Object -First 1
    if ($hit) {
        if ($Ms -ge 0 -and ($hit.ms -le 0 -or $Ms -lt [int]$hit.ms)) { $hit.ms = $Ms }
        $hit.src = $Source
        $hit.ts = (Get-Date).ToString('o')
    } else {
        $list += @{ ip = $IP; ms = $Ms; src = $Source; ts = (Get-Date).ToString('o') }
    }
    $cache[$Domain] = @($list | Sort-Object { if ([int]$_.ms -le 0) { 999999 } else { [int]$_.ms } } | Select-Object -First $FwConfig.IpRecordCap)
    Set-FwJson -Path $FwIpCachePath -Value $cache
}

function Get-FwIpRecordStats {
    $cache = Read-FwIpCache
    $n = 0; $domains = 0
    foreach ($k in $cache.Keys) { $domains++; $n += @($cache[$k]).Count }
    return [pscustomobject]@{ Domains = $domains; Records = $n; Path = $FwIpCachePath }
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
    param($Routes)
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

# ------------------------- 候选线路 (含 IP 记录) -------------------------
function Get-FwCandidateIPs {
    # 返回按"已知最快优先"排序的候选数组: @{IP;Source;LastMs}
    param([string]$Domain, [hashtable]$BlockMap)
    $map = @{}
    $blockIp = if ($BlockMap -and $BlockMap.ContainsKey($Domain)) { $BlockMap[$Domain] } else { $null }

    foreach ($p in $FwConfig.DoHProviders) {
        if ([int]$FwDohFail[$p.Name] -ge 3) { continue }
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
    try {
        foreach ($addr in [Net.Dns]::GetHostAddresses($Domain)) {
            $ip = $addr.IPAddressToString
            if (-not (Test-FwPublicIPv4 $ip)) { continue }
            if (-not $map.ContainsKey($ip)) { $map[$ip] = 'SystemDNS' }
        }
    } catch { }

    # 合并历史 IP 记录(转发记录): 排除当前 hosts 注入项, 记录来源标注 Cache
    $cache = Read-FwIpCache
    $lastMs = @{}
    if ($cache.ContainsKey($Domain)) {
        foreach ($it in @($cache[$Domain])) {
            $ip = [string]$it.ip
            if (-not (Test-FwPublicIPv4 $ip)) { continue }
            if ($blockIp -and $ip -eq $blockIp) { continue }
            if (-not $map.ContainsKey($ip)) { $map[$ip] = 'Record' }
            if (-not $lastMs.ContainsKey($ip) -or ([int]$it.ms -ge 0 -and [int]$it.ms -lt [int]$lastMs[$ip])) { $lastMs[$ip] = [int]$it.ms }
        }
    }

    $out = @()
    foreach ($ip in $map.Keys) { $out += @{ IP = $ip; Source = $map[$ip]; LastMs = [int]$lastMs[$ip] } }
    return @($out | Sort-Object { if ($_.LastMs -le 0) { 900000 + (Get-Random -Maximum 1000) } else { $_.LastMs } })
}

function Select-FwBestRoute {
    param([string]$Domain, [hashtable]$BlockMap)
    $cands = @(Get-FwCandidateIPs -Domain $Domain -BlockMap $BlockMap)
    if ($cands.Count -eq 0) { return $null }
    $best = $null
    foreach ($c in ($cands | Select-Object -First $FwConfig.CandidateCap)) {
        $lat = Measure-FwTcpLatency $c.IP
        Add-FwIpRecord -Domain $Domain -IP $c.IP -Ms $lat -Source $c.Source   # 无论成败都记入 IP 转发记录
        if ($lat -lt 0) { continue }
        if ($null -eq $best -or $lat -lt $best.Latency) {
            $best = [pscustomobject]@{ Domain = $Domain; IP = $c.IP; Latency = $lat; Source = $c.Source }
        }
        if ($lat -le 10) { break }
    }
    return $best
}

# ------------------------- 直连质量基准 -------------------------
function Measure-FwDirectQuality {
    $blockMap = Get-FwActiveBlockMap
    $pool = @(Get-FwCandidateIPs -Domain 'github.com' -BlockMap $blockMap)
    if ($pool.Count -eq 0) {
        return [pscustomobject]@{ Reachable = $false; TcpMs = -1; Probed = 0 }
    }
    $best = -1; $probed = 0
    foreach ($c in ($pool | Select-Object -First 4)) {
        $lat = Measure-FwTcpLatency $c.IP
        $probed++
        if ($lat -lt 0) { continue }
        if ($best -lt 0 -or $lat -lt $best) { $best = $lat }
        if ($best -le 10) { break }
    }
    return [pscustomobject]@{ Reachable = ($best -ge 0); TcpMs = $best; Probed = $probed }
}

# ------------------------- GitHub 专项优化 (v1.1) -------------------------
function Get-FwCurl {
    try { $c = Get-Command curl.exe -ErrorAction Stop; return $c.Source } catch { return $null }
}

function Invoke-FwGithubHttpCheck {
    # 用 curl --resolve 强制走指定 IP 做真实 HTTPS 请求, 返回状态码/总耗时/下载速度
    param([string]$Url, [string]$Domain, [string]$IP, [string]$OutFile = $null, [int]$MaxTime = 10)
    $curl = Get-FwCurl
    if (-not $curl) { return $null }
    $nullDev = if ($OutFile) { $OutFile } else { 'NUL' }
    $arg = @('-sS','-o',$nullDev,'-w','%{http_code} %{time_total} %{speed_download}','--resolve',("{0}:443:{1}" -f $Domain, $IP),'--max-time',[string]$MaxTime,'--tlsv1.2',$Url)
    try {
        $out = (& $curl @arg 2>$null) -join ''
        if ($out -match '^\s*(\d{3})\s+([\d.]+)\s+(\d+)') {
            return [pscustomobject]@{
                Code      = [int]$Matches[1]
                Seconds   = [math]::Round([double]$Matches[2], 3)
                SpeedKBps = [math]::Round([long]$Matches[3] / 1KB, 1)
                Ip        = $IP; Domain = $Domain; Url = $Url
            }
        }
    } catch { }
    return $null
}

function Invoke-FwGithubBoost {
    # GitHub 专项体检: HTTP 可达性 + 真实下载速度 (走当前加速线路)
    $blockMap = Get-FwActiveBlockMap
    $targets = @(
        @{ Name = 'github.com 首页';   Domain = 'github.com';                Url = 'https://github.com/thepgl114514/FlashWiFi' },
        @{ Name = 'raw 文件';          Domain = 'raw.githubusercontent.com'; Url = 'https://raw.githubusercontent.com/thepgl114514/FlashWiFi/main/README.md' },
        @{ Name = 'codeload 归档';     Domain = 'codeload.github.com';       Url = 'https://codeload.github.com/thepgl114514/FlashWiFi/tar.gz/refs/heads/main' }
    )
    $rows = @(); $speed = 0.0
    foreach ($t in $targets) {
        $ip = if ($blockMap.ContainsKey($t.Domain)) { $blockMap[$t.Domain] } else { $null }
        if (-not $ip) {
            $r = $null
            try { $r = @(Get-FwCandidateIPs -Domain $t.Domain -BlockMap @{}) | Select-Object -First 1 } catch { }
            if ($r) { $ip = $r.IP }
        }
        if (-not $ip) { $rows += [pscustomobject]@{ Name = $t.Name; Code = 0; Seconds = -1; SpeedKBps = 0; Ip = '-' }; continue }
        $chk = $null
        try { $chk = Invoke-FwGithubHttpCheck -Url $t.Url -Domain $t.Domain -IP $ip -MaxTime 12 } catch { }
        if ($chk) {
            $rows += [pscustomobject]@{ Name = $t.Name; Code = $chk.Code; Seconds = $chk.Seconds; SpeedKBps = $chk.SpeedKBps; Ip = $ip }
            if ($t.Name -eq 'codeload 归档' -or ($speed -eq 0 -and $chk.SpeedKBps -gt 0)) { $speed = [math]::Max($speed, $chk.SpeedKBps) }
            Add-FwIpRecord -Domain $t.Domain -IP $ip -Ms ([int]($chk.Seconds * 1000)) -Source 'HTTP'
        } else {
            $rows += [pscustomobject]@{ Name = $t.Name; Code = 0; Seconds = -1; SpeedKBps = 0; Ip = $ip }
        }
    }
    return [pscustomobject]@{ CheckedAt = Get-Date; Rows = $rows; SpeedKBps = $speed }
}

function Set-FwGitTuning {
    $prev = @{}
    $applied = 0
    foreach ($k in $FwGitTune.Keys) {
        if ($null -eq $FwGitTune[$k]) { continue }
        $cur = ''
        try { $cur = (& git.exe config --global --get $k 2>$null) -join '' } catch { }
        $prev[$k] = $cur
        try {
            & git.exe config --global $k ([string]$FwGitTune[$k]) 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) { $applied++ }
        } catch { }
    }
    Set-FwJson -Path $FwGitTunePath -Value $prev
    Write-FwLog ('GitHub 专项 Git 调优已开启: ' + $applied + ' 项写入全局 git 配置(原值已备份)') | Out-Null
    return $applied
}

function Reset-FwGitTuning {
    $prev = Get-FwJson -Path $FwGitTunePath -Default $null
    $n = 0
    if ($prev) {
        foreach ($p in $prev.PSObject.Properties) {
            $val = [string]$p.Value
            try {
                if ([string]::IsNullOrEmpty($val)) { & git.exe config --global --unset $p.Name 2>$null | Out-Null }
                else { & git.exe config --global $p.Name $val 2>$null | Out-Null }
                $n++
            } catch { }
        }
        try { Remove-Item -LiteralPath $FwGitTunePath -Force -ErrorAction SilentlyContinue } catch { }
    }
    Write-FwLog ('GitHub Git 调优已恢复原设置 (' + $n + ' 项)') | Out-Null
    return $n
}

function Get-FwGitTuningStatus {
    try {
        $v = (& git.exe config --global --get http.postBuffer 2>$null) -join ''
        if ($v -eq $FwGitTune['http.postBuffer']) { return '已开启' }
        if ($v) { return '部分自定义 (' + $v + ')' }
    } catch { }
    return '未开启'
}

# ------------------------- 智能加速主循环 -------------------------
# 三档策略(Mode=auto 时自动判定):
#   none  直连且 TCP<=ExcellentTcpMs -> 不加速(已有条目自动清除)
#   page  直连但网速不佳             -> 轻度页面加速(仅核心域名, 不过度加速)
#   full  完全无法直连               -> 深度加速(13 个 GitHub 专项域名)
function Invoke-FwCycle {
    param(
        [string]$Mode = 'auto',
        [hashtable]$LastMap = $null,
        [switch]$WriteHosts,
        [switch]$ReportOnly,
        [switch]$SkipBoost
    )
    $q = Measure-FwDirectQuality
    $effective = $Mode
    if ($Mode -eq 'auto') {
        if (-not $q.Reachable) { $effective = 'full' }
        elseif ($q.TcpMs -le $FwConfig.ExcellentTcpMs) { $effective = 'none' }
        else { $effective = 'page' }
    }

    $newState = {
        param($eff, $entries, $boost)
        [pscustomobject]@{
            CheckedAt  = Get-Date
            Direct     = $q
            Mode       = $eff
            ModeConfig = $Mode
            Entries    = @($entries)
            Boost      = $boost
        }
    }

    if ($effective -eq 'none') {
        $removed = $false
        if (-not $ReportOnly) {
            $removed = Remove-FwHostsBlock
            if ($removed) { Update-FwDnsCache }
        }
        $boost = $null
        if (-not $SkipBoost) { try { $boost = Invoke-FwGithubBoost } catch { } }
        Write-FwLog ('档位=none 直连极佳(github.com TCP ' + $q.TcpMs + 'ms) 不加速' + $(if ($removed) { ' | 已自动移除 hosts 条目' } else { '' })) | Out-Null
        $st = & $newState 'none' @() $boost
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

    if ($ReportOnly) {
        $boost = $null
        if (-not $SkipBoost) { try { $boost = Invoke-FwGithubBoost } catch { } }
        $st = & $newState $effective $routes $boost
        Set-FwState $st
        Write-FwLog ('档位=' + $effective + '(仅检测) 最快线路: ' + (($routes | ForEach-Object { $_.Domain + '=' + $_.Latency + 'ms' }) -join ' ')) | Out-Null
        return @{ State = $st; LastMap = $LastMap }
    }

    if ($routes.Count -eq 0) {
        Write-FwLog ('档位=' + $effective + ' 未测出任何可用线路(网络异常?), 保持现状继续监测') | Out-Null
        $st = & $newState $effective @() $null
        Set-FwState $st
        return @{ State = $st; LastMap = if ($LastMap) { $LastMap } else { @{} } }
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
            Write-FwLog ('档位=' + $effective + ' 已切换最快线路 ' + $routes.Count + '/' + $domainSet.Count + ' 个域名 (直连TCP=' + $q.TcpMs + 'ms)') | Out-Null
        } catch {
            Write-FwLog ('写入 hosts 失败: ' + $_.Exception.Message) | Out-Null
        }
    } else {
        Write-FwLog ('档位=' + $effective + ' 直连TCP=' + $q.TcpMs + 'ms 线路无变化') | Out-Null
    }
    $boost = $null
    if (-not $SkipBoost) { try { $boost = Invoke-FwGithubBoost } catch { } }
    $st = & $newState $effective $routes $boost
    Set-FwState $st
    return @{ State = $st; LastMap = $newMap }
}

function Start-FwMonitorLoop {
    $lastMap = @{}
    Write-FwLog ('后台监测进程启动 PID=' + $PID) | Out-Null
    while ($true) {
        try {
            $s = Get-FwSettings
            if ([int]$s.watcherPid -ne $PID) { break }
            if ($s.enabled) {
                $res = Invoke-FwCycle -Mode ([string]$s.mode) -LastMap $lastMap -SkipBoost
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
    Write-FwLog ('后台监测进程退出 PID=' + $PID) | Out-Null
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
    $clean = @($Servers | Where-Object { $_ -match '^(\d{1,3}\.){3}\d{1,3}$' })
    if ($clean.Count -eq 0) { return 0 }
    $n = 0; $err = ''
    foreach ($a in Get-FwActiveAdapters) {
        try {
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $clean -ErrorAction Stop
            $n++
        } catch { $err = $_.Exception.Message }
    }
    Update-FwDnsCache
    if ($n -gt 0) { Write-FwLog ('DNS(改IP) 已切换为 ' + ($clean -join ' / ') + ' 影响 ' + $n + ' 个连接') | Out-Null }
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
