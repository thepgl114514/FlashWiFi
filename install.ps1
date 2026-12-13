# FlashWiFi - 一键安装脚本
# 用法: PowerShell 中执行  irm https://raw.githubusercontent.com/thepgl114514/FlashWiFi/main/install.ps1 | iex
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$repo  = 'thepgl114514/FlashWiFi'
$dest  = Join-Path ([Environment]::GetFolderPath('Desktop')) 'FlashWiFi'
$raw   = "https://raw.githubusercontent.com/$repo/main"
$files = @('FlashWiFi.ps1', 'FlashWiFi.cmd', 'install.ps1', 'LICENSE', 'README.md', 'src/core.ps1', 'userscript/FlashWiFi-GitHub.user.js')

Write-Host "==> 正在下载 FlashWiFi 到桌面: $dest"
New-Item -ItemType Directory -Path (Join-Path $dest 'src') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $dest 'userscript') -Force | Out-Null
foreach ($f in $files) {
    $out = Join-Path $dest $f
    Invoke-WebRequest -Uri "$raw/$f" -OutFile $out -UseBasicParsing
    Write-Host ("    [OK] " + $f)
}
Write-Host ''
Write-Host '==> 安装完成! 正在启动 FlashWiFi 控制面板...'
Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f (Join-Path $dest 'FlashWiFi.ps1')))
