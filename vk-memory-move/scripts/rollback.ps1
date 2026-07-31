[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BackupDirectory,
    [string]$CodexHome = $env:CODEX_HOME,
    [string]$HomeDirectory = $HOME,
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($HomeDirectory)) { throw 'HOME could not be resolved.' }
$HomeDirectory = [IO.Path]::GetFullPath($HomeDirectory)
if ([string]::IsNullOrWhiteSpace($CodexHome)) { $CodexHome = Join-Path $HomeDirectory '.codex' }
$CodexHome = [IO.Path]::GetFullPath($CodexHome)
$BackupDirectory = [IO.Path]::GetFullPath($BackupDirectory)
$backupContainer = [IO.Path]::GetFullPath((Join-Path $CodexHome 'backups/memory-migrator')).TrimEnd([char]92, [char]47) + [IO.Path]::DirectorySeparatorChar
$backupCandidate = $BackupDirectory.TrimEnd([char]92, [char]47) + [IO.Path]::DirectorySeparatorChar
if ($backupCandidate -eq $backupContainer -or -not $backupCandidate.StartsWith($backupContainer, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Backup directory must be inside $backupContainer"
}
$manifestPath = Join-Path $BackupDirectory 'backup-manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath)) { throw "Backup manifest not found: $manifestPath" }
$manifest = Get-Content -Raw -Encoding UTF8 -LiteralPath $manifestPath | ConvertFrom-Json
if ($manifest.version -ne 1) { throw "Unsupported backup format: $($manifest.version)" }

$lines = [Collections.Generic.List[string]]::new()
$lines.Add('# Codex personalization rollback preview')
$lines.Add('')
foreach ($entry in $manifest.entries) {
    if (-not [IO.Path]::IsPathRooted([string]$entry.target)) { throw "Unsafe relative rollback target: $($entry.target)" }
    $targetPath = [IO.Path]::GetFullPath([string]$entry.target).TrimEnd([char]92, [char]47)
    if ($targetPath -eq [IO.Path]::GetPathRoot($targetPath).TrimEnd([char]92, [char]47) -or
        $targetPath -eq $HomeDirectory.TrimEnd([char]92, [char]47) -or
        $targetPath -eq $CodexHome.TrimEnd([char]92, [char]47)) {
        throw "Unsafe broad rollback target: $targetPath"
    }
    if ($entry.existed) {
        if (-not $entry.backup -or [IO.Path]::IsPathRooted([string]$entry.backup) -or ([string]$entry.backup) -match '(^|[\\/])\.\.([\\/]|$)') {
            throw "Unsafe backup item path for: $($entry.target)"
        }
        $source = Join-Path $BackupDirectory ([string]$entry.backup)
        $sourceFull = [IO.Path]::GetFullPath($source)
        if (-not ($sourceFull + [IO.Path]::DirectorySeparatorChar).StartsWith($backupCandidate, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Backup item escapes the backup directory: $sourceFull"
        }
        if (-not (Test-Path -LiteralPath $source)) { throw "Backup item is missing: $source" }
        $lines.Add('- Restore: ' + $entry.target)
    } else {
        $lines.Add('- Remove newly created path: ' + $entry.target)
    }
}
$preview = Join-Path $BackupDirectory 'rollback-preview.md'
[IO.File]::WriteAllText($preview, (($lines -join [Environment]::NewLine) + [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
Write-Output "Rollback preview: $preview"
if (-not $Apply) { exit 0 }

foreach ($entry in $manifest.entries) {
    $target = [IO.Path]::GetFullPath([string]$entry.target)
    if (Test-Path -LiteralPath $target) { Remove-Item -Recurse -Force -LiteralPath $target }
    if ($entry.existed) {
        [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
        $source = Join-Path $BackupDirectory ([string]$entry.backup)
        $sourceItem = Get-Item -Force -LiteralPath $source
        if ($sourceItem.PSIsContainer) { Copy-Item -Recurse -Force -LiteralPath $source -Destination $target }
        else { Copy-Item -Force -LiteralPath $source -Destination $target }
    }
}
Write-Output 'Rollback applied.'
