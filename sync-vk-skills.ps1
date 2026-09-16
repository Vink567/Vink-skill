$ErrorActionPreference = 'Stop'

$SourceRoot = 'D:\12076\Desktop\GrowVault\Skills'
$CodexRoot = 'C:\Users\12076\.codex\skills'

function Sync-VkSkill([string]$Name) {
    if ([string]::IsNullOrWhiteSpace($Name) -or $Name -notlike 'vk-*') { return }

    $source = Join-Path $SourceRoot $Name
    $target = Join-Path $CodexRoot $Name
    if (-not (Test-Path -LiteralPath $source -PathType Container)) { return }

    if (Test-Path -LiteralPath $target) {
        $item = Get-Item -LiteralPath $target -Force
        if ($item.LinkType -eq 'Junction' -and ($item.Target -contains $source)) { return }
        Write-Warning "跳过已有非 Junction 目录：$target"
        return
    }

    New-Item -ItemType Junction -Path $target -Target $source | Out-Null
    Write-Host "已创建 Junction：$Name"
}

New-Item -ItemType Directory -Path $CodexRoot -Force | Out-Null
Get-ChildItem -LiteralPath $SourceRoot -Directory -Filter 'vk-*' -Force |
    ForEach-Object { Sync-VkSkill $_.Name }

$watcher = New-Object System.IO.FileSystemWatcher
$watcher.Path = $SourceRoot
$watcher.Filter = 'vk-*'
$watcher.IncludeSubdirectories = $false
$watcher.EnableRaisingEvents = $true

$action = {
    Start-Sleep -Milliseconds 300
    try { Sync-VkSkill $Event.SourceEventArgs.Name } catch { Write-Warning $_.Exception.Message }
}

Register-ObjectEvent $watcher Created -Action $action | Out-Null
Register-ObjectEvent $watcher Renamed -Action $action | Out-Null

Write-Host "正在监控：$SourceRoot"
Write-Host "新建或重命名 vk-* 文件夹后会自动建立 Codex Junction。按 Ctrl+C 停止。"
try { while ($true) { Wait-Event -Timeout 5 | Out-Null } }
finally {
    $watcher.EnableRaisingEvents = $false
    $watcher.Dispose()
    Get-EventSubscriber | Unregister-Event -Force -ErrorAction SilentlyContinue
}
