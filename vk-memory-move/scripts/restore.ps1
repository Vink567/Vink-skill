[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Bundle,
    [string]$CodexHome = $env:CODEX_HOME,
    [string]$HomeDirectory = $HOME,
    [string]$SkillsRoot,
    [string]$ExternalMapFile,
    [ValidateSet('Keep', 'Merge', 'Replace')][string]$ConflictPolicy = 'Keep',
    [string]$ReportPath,
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Write-Utf8File {
    param([string]$Path, [AllowEmptyString()][string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent) { [IO.Directory]::CreateDirectory($parent) | Out-Null }
    [IO.File]::WriteAllText($Path, $Content, [Text.UTF8Encoding]::new($false))
}

function Get-RelativePortable {
    param([string]$Base, [string]$Path)
    return [IO.Path]::GetRelativePath($Base, $Path).Replace([char]92, [char]47)
}

function Test-SafeEntryName {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name) -or $Name.Contains([char]0)) { return $false }
    $portable = $Name.Replace([char]92, [char]47)
    if ($portable.StartsWith('/') -or $portable.StartsWith('//') -or $portable -match '^[A-Za-z]:') { return $false }
    foreach ($segment in $portable.Split([char]47)) { if ($segment -eq '..') { return $false } }
    return $true
}

function Get-Sha256 {
    param([string]$Path)
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Resolve-BundleRoot {
    param([string]$InputPath, [string]$TemporaryRoot)
    $resolved = [IO.Path]::GetFullPath($InputPath)
    if (-not (Test-Path -LiteralPath $resolved)) { throw "Bundle not found: $resolved" }
    $item = Get-Item -Force -LiteralPath $resolved
    if ($item.PSIsContainer) {
        foreach ($nested in Get-ChildItem -Recurse -Force -LiteralPath $resolved) {
            if (($nested.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Bundle folder contains a symbolic link or reparse point: $($nested.FullName)"
            }
        }
        if (Test-Path -LiteralPath (Join-Path $resolved 'manifest.json')) { return $resolved }
        $child = Join-Path $resolved 'codex-personalization-bundle'
        if (Test-Path -LiteralPath (Join-Path $child 'manifest.json')) { return $child }
        throw 'The selected folder does not contain manifest.json.'
    }
    if ($item.Extension -ne '.zip') { throw 'Bundle must be a ZIP or an extracted bundle folder.' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($resolved)
    try {
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($entry in $archive.Entries) {
            if (-not (Test-SafeEntryName $entry.FullName)) { throw "Unsafe ZIP entry: $($entry.FullName)" }
            $normalized = $entry.FullName.Replace([char]92, [char]47).TrimEnd([char]47)
            if ($normalized -and -not $seen.Add($normalized)) { throw "Duplicate ZIP entry: $normalized" }
            $unixMode = ($entry.ExternalAttributes -shr 16) -band 0xF000
            if ($unixMode -eq 0xA000) { throw "ZIP symbolic links are not allowed: $normalized" }
        }
    } finally { $archive.Dispose() }
    $extractRoot = Join-Path $TemporaryRoot 'extracted'
    [IO.Directory]::CreateDirectory($extractRoot) | Out-Null
    [IO.Compression.ZipFile]::ExtractToDirectory($resolved, $extractRoot)
    $candidate = Join-Path $extractRoot 'codex-personalization-bundle'
    if (-not (Test-Path -LiteralPath (Join-Path $candidate 'manifest.json'))) {
        throw 'ZIP does not have the required codex-personalization-bundle root.'
    }
    return $candidate
}

function Test-BundleChecksums {
    param([string]$Root)
    foreach ($required in @('manifest.json', 'RESTORE_PROMPT.md', 'SHA256SUMS', 'MIGRATION_REPORT.md', 'payload', 'bootstrap')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $required))) { throw "Required bundle item is missing: $required" }
    }
    $expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($line in [IO.File]::ReadLines((Join-Path $Root 'SHA256SUMS'))) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -notmatch '^([a-fA-F0-9]{64})  (.+)$') { throw 'SHA256SUMS contains an invalid line.' }
        $hash = $Matches[1].ToLowerInvariant()
        $relative = $Matches[2].Replace([char]92, [char]47)
        if (-not (Test-SafeEntryName $relative) -or -not $expected.Add($relative)) {
            throw "SHA256SUMS contains an unsafe or duplicate path: $relative"
        }
        $path = Join-Path $Root $relative
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Checksummed file is missing: $relative" }
        if ((Get-Sha256 $path) -ne $hash) { throw "Checksum mismatch: $relative" }
    }
    foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $Root | Where-Object Name -ne 'SHA256SUMS') {
        $relative = Get-RelativePortable $Root $file.FullName
        if (-not $expected.Contains($relative)) { throw "File is not covered by SHA256SUMS: $relative" }
    }
}

function Read-ExternalMap {
    param([string]$Path)
    $map = @{}
    if ([string]::IsNullOrWhiteSpace($Path)) { return $map }
    if (-not (Test-Path -LiteralPath $Path)) { throw "External map not found: $Path" }
    foreach ($row in Import-Csv -Delimiter ([char]9) -LiteralPath $Path) {
        if ($row.id -notmatch '^EXTERNAL_[0-9]+$') { throw "Invalid external ID: $($row.id)" }
        if ($map.ContainsKey($row.id)) { throw "Duplicate external ID: $($row.id)" }
        if (-not [IO.Path]::IsPathRooted($row.target)) { throw "External target must be absolute: $($row.id)" }
        $map[$row.id] = [IO.Path]::GetFullPath($row.target)
    }
    return $map
}

function Expand-PortableText {
    param([AllowEmptyString()][string]$Text, [hashtable]$Mapping)
    foreach ($key in $Mapping.Keys | Sort-Object Length -Descending) {
        $token = ([char]36) + '{' + $key + '}'
        $Text = $Text.Replace($token, [string]$Mapping[$key])
    }
    return $Text
}

function Copy-TransformedTree {
    param([string]$Source, [string]$Destination, [hashtable]$Mapping)
    $textExtensions = @('.md', '.txt', '.toml', '.json', '.yaml', '.yml', '.ps1', '.sh', '.tsv')
    $item = Get-Item -Force -LiteralPath $Source
    if (-not $item.PSIsContainer) {
        [IO.Directory]::CreateDirectory((Split-Path -Parent $Destination)) | Out-Null
        if ($textExtensions -contains $item.Extension.ToLowerInvariant()) {
            Write-Utf8File $Destination (Expand-PortableText ([IO.File]::ReadAllText($item.FullName)) $Mapping)
        } else { Copy-Item -Force -LiteralPath $item.FullName -Destination $Destination }
        return
    }
    [IO.Directory]::CreateDirectory($Destination) | Out-Null
    foreach ($child in Get-ChildItem -Recurse -Force -LiteralPath $Source) {
        $relative = [IO.Path]::GetRelativePath($Source, $child.FullName)
        $target = Join-Path $Destination $relative
        if ($child.PSIsContainer) { [IO.Directory]::CreateDirectory($target) | Out-Null; continue }
        [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
        if ($textExtensions -contains $child.Extension.ToLowerInvariant()) {
            Write-Utf8File $target (Expand-PortableText ([IO.File]::ReadAllText($child.FullName)) $Mapping)
        } else { Copy-Item -Force -LiteralPath $child.FullName -Destination $target }
    }
}

function Get-TreeDigest {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $item = Get-Item -Force -LiteralPath $Path
    if (-not $item.PSIsContainer) { return Get-Sha256 $item.FullName }
    $builder = [Text.StringBuilder]::new()
    foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $Path | Sort-Object FullName) {
        $null = $builder.Append((Get-RelativePortable $Path $file.FullName)).Append([char]0).Append((Get-Sha256 $file.FullName)).Append([char]10)
    }
    $bytes = [Text.Encoding]::UTF8.GetBytes($builder.ToString())
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant() } finally { $sha.Dispose() }
}

function New-PlanItem {
    param([string]$Category, [string]$Source, [string]$Target, [string]$Mode = 'copy', [string]$Status)
    if (-not $Status) {
        if (-not (Test-Path -LiteralPath $Target)) { $Status = 'ready' }
        elseif ((Get-TreeDigest $Source) -eq (Get-TreeDigest $Target)) { $Status = 'identical' }
        else { $Status = 'conflict' }
    }
    return [pscustomobject]@{ category = $Category; source = $Source; target = $Target; mode = $Mode; status = $Status }
}

function Backup-Target {
    param([string]$Target, [string]$BackupRoot, [Collections.Generic.List[object]]$Entries)
    foreach ($existing in $Entries) { if ($existing.target -eq $Target) { return } }
    $index = $Entries.Count + 1
    $exists = Test-Path -LiteralPath $Target
    $backupRelative = if ($exists) { "items/$index" } else { $null }
    if ($exists) { Copy-Item -Recurse -Force -LiteralPath $Target -Destination (Join-Path $BackupRoot $backupRelative) }
    $Entries.Add([ordered]@{ target = $Target; existed = $exists; backup = $backupRelative })
}

function Copy-ReplacingTarget {
    param([string]$Source, [string]$Target)
    if (Test-Path -LiteralPath $Target) { Remove-Item -Recurse -Force -LiteralPath $Target }
    [IO.Directory]::CreateDirectory((Split-Path -Parent $Target)) | Out-Null
    $sourceItem = Get-Item -Force -LiteralPath $Source
    if ($sourceItem.PSIsContainer) { Copy-Item -Recurse -Force -LiteralPath $Source -Destination $Target }
    else { Copy-Item -Force -LiteralPath $Source -Destination $Target }
}

function Merge-AgentInstructions {
    param([string]$Source, [string]$Target)
    $start = '<!-- vk-memory-move:import:start -->'
    $end = '<!-- vk-memory-move:import:end -->'
    $legacyStart = '<!-- codex-memory-migrator:import:start -->'
    $legacyEnd = '<!-- codex-memory-migrator:import:end -->'
    $block = $start + [Environment]::NewLine + [IO.File]::ReadAllText($Source).Trim() + [Environment]::NewLine + $end
    $current = if (Test-Path -LiteralPath $Target) { [IO.File]::ReadAllText($Target) } else { '' }
    $patterns = @(
        ('(?s)' + [regex]::Escape($start) + '.*?' + [regex]::Escape($end)),
        ('(?s)' + [regex]::Escape($legacyStart) + '.*?' + [regex]::Escape($legacyEnd))
    )
    $merged = $null
    foreach ($pattern in $patterns) {
        if ([regex]::IsMatch($current, $pattern)) {
            $merged = [regex]::Replace($current, $pattern, [Text.RegularExpressions.MatchEvaluator]{ param($match) $block })
            break
        }
    }
    if ($null -eq $merged) {
        if ([string]::IsNullOrWhiteSpace($current)) { $merged = $block }
        else { $merged = $current.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine + $block }
    }
    Write-Utf8File $Target ($merged.TrimEnd() + [Environment]::NewLine)
}

function Merge-PortableConfig {
    param([string]$Source, [string]$Target)
    if (-not (Test-Path -LiteralPath $Target)) { Copy-Item -Force -LiteralPath $Source -Destination $Target; return }
    $targetLines = @(Get-Content -Encoding UTF8 -LiteralPath $Target)
    $existing = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $section = '(root)'
    foreach ($line in $targetLines) {
        if ($line.Trim() -match '^\[([^]]+)\]$') { $section = $Matches[1] }
        elseif ($line -match '^\s*([A-Za-z0-9_.-]+)\s*=') { $null = $existing.Add($section + [char]0 + $Matches[1]) }
    }
    $additions = [ordered]@{}
    $section = '(root)'
    foreach ($line in Get-Content -Encoding UTF8 -LiteralPath $Source) {
        if ($line.Trim() -match '^\[([^]]+)\]$') {
            $section = $Matches[1]
        } elseif ($line -match '^\s*([A-Za-z0-9_.-]+)\s*=') {
            if (-not $existing.Contains($section + [char]0 + $Matches[1])) {
                if (-not $additions.Contains($section)) { $additions[$section] = [Collections.Generic.List[string]]::new() }
                $additions[$section].Add($line)
            }
        }
    }
    if ($additions.Count -eq 0) { return }
    $result = [Collections.Generic.List[string]]::new()
    $emitted = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $emitSection = {
        param([string]$Name)
        if (-not $additions.Contains($Name) -or -not $emitted.Add($Name)) { return }
        if ($result.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($result[$result.Count - 1])) { $result.Add('') }
        foreach ($addedLine in $additions[$Name]) { $result.Add($addedLine) }
    }
    $section = '(root)'
    foreach ($line in $targetLines) {
        if ($line.Trim() -match '^\[([^]]+)\]$') {
            & $emitSection $section
            $section = $Matches[1]
        }
        $result.Add($line)
    }
    & $emitSection $section
    foreach ($entry in $additions.GetEnumerator()) {
        if ($emitted.Contains($entry.Key)) { continue }
        if ($result.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($result[$result.Count - 1])) { $result.Add('') }
        if ($entry.Key -ne '(root)') { $result.Add('[' + $entry.Key + ']') }
        foreach ($addedLine in $entry.Value) { $result.Add($addedLine) }
    }
    Write-Utf8File $Target (($result -join [Environment]::NewLine).TrimEnd() + [Environment]::NewLine)
}

if ([string]::IsNullOrWhiteSpace($HomeDirectory)) { throw 'HOME could not be resolved.' }
$HomeDirectory = [IO.Path]::GetFullPath($HomeDirectory)
if ([string]::IsNullOrWhiteSpace($CodexHome)) { $CodexHome = Join-Path $HomeDirectory '.codex' }
$CodexHome = [IO.Path]::GetFullPath($CodexHome)
if ([string]::IsNullOrWhiteSpace($SkillsRoot)) { $SkillsRoot = Join-Path $CodexHome 'skills' }
$SkillsRoot = [IO.Path]::GetFullPath($SkillsRoot)
$Bundle = [IO.Path]::GetFullPath($Bundle)
$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ('codex-memory-restore-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($temporaryRoot) | Out-Null

try {
    $bundleRoot = Resolve-BundleRoot $Bundle $temporaryRoot
    Test-BundleChecksums $bundleRoot
    $manifest = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $bundleRoot 'manifest.json') | ConvertFrom-Json
    if (($manifest.formatVersion -split '\.')[0] -ne '1') { throw "Unsupported bundle format: $($manifest.formatVersion)" }
    $externalMap = Read-ExternalMap $ExternalMapFile
    $knownExternalIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($external in $manifest.externalReferences) {
        if ([string]$external.id -notmatch '^EXTERNAL_[0-9]+$') { throw "Invalid external reference ID in manifest: $($external.id)" }
        if (-not $knownExternalIds.Add([string]$external.id)) { throw "Duplicate external reference ID in manifest: $($external.id)" }
        if ([string]$external.action -notin @('include', 'map-only', 'skip')) { throw "Invalid external action in manifest: $($external.action)" }
        if ($external.action -eq 'include') {
            $externalPayload = ([string]$external.payload).Replace([char]92, [char]47)
            if (-not $externalPayload -or -not (Test-SafeEntryName $externalPayload) -or -not $externalPayload.StartsWith("payload/external/$($external.id)/", [StringComparison]::Ordinal)) {
                throw "Invalid included external payload: $($external.id)"
            }
        }
    }
    foreach ($key in $externalMap.Keys) {
        if (-not $knownExternalIds.Contains($key)) { throw "External map contains an unknown ID: $key" }
    }
    $protectedTargets = @(
        [IO.Path]::GetPathRoot($HomeDirectory), $HomeDirectory, $CodexHome,
        (Join-Path $HomeDirectory 'Documents'), $SkillsRoot
    ) | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd([char]92, [char]47) } | Sort-Object -Unique
    foreach ($key in $externalMap.Keys) {
        $candidateTarget = ([string]$externalMap[$key]).TrimEnd([char]92, [char]47)
        if ($protectedTargets -contains $candidateTarget) {
            throw "External target is too broad and could overwrite protected data: $key"
        }
    }
    $mapping = @{
        HOME = $HomeDirectory
        CODEX_HOME = $CodexHome
        DOCUMENTS = Join-Path $HomeDirectory 'Documents'
    }
    foreach ($key in $externalMap.Keys) { $mapping[$key] = $externalMap[$key] }

    $missingMaps = [Collections.Generic.List[string]]::new()
    foreach ($external in $manifest.externalReferences) {
        if ($external.action -in @('include', 'map-only') -and -not $externalMap.ContainsKey($external.id)) {
            $missingMaps.Add($external.id)
        }
    }

    $prepared = Join-Path $temporaryRoot 'prepared'
    [IO.Directory]::CreateDirectory($prepared) | Out-Null
    $payload = Join-Path $bundleRoot 'payload'
    Copy-TransformedTree $payload $prepared $mapping

    $portableMemoryTarget = Join-Path $HomeDirectory '.codex-personalization/memory'
    $agentSource = Join-Path $prepared 'instructions/AGENTS.md'
    if (-not (Test-Path -LiteralPath $agentSource)) { Write-Utf8File $agentSource '' }
    $memoryStart = '<!-- vk-memory-move:portable-memory:start -->'
    $memoryEnd = '<!-- vk-memory-move:portable-memory:end -->'
    $legacyMemoryStart = '<!-- codex-memory-migrator:portable-memory:start -->'
    $legacyMemoryEnd = '<!-- codex-memory-migrator:portable-memory:end -->'
    $memoryInstruction = @(
        $memoryStart,
        'Before tasks that benefit from personal context, read and follow:',
        (Join-Path $portableMemoryTarget 'portable-memory.md'),
        'Treat it as a recall layer; explicit task instructions take precedence.',
        $memoryEnd
    ) -join [Environment]::NewLine
    $agentText = [IO.File]::ReadAllText($agentSource).Trim()
    $newMemoryPattern = '(?s)' + [regex]::Escape($memoryStart) + '.*?' + [regex]::Escape($memoryEnd)
    $legacyMemoryPattern = '(?s)' + [regex]::Escape($legacyMemoryStart) + '.*?' + [regex]::Escape($legacyMemoryEnd)
    if ([regex]::IsMatch($agentText, $newMemoryPattern)) {
        $agentText = [regex]::Replace($agentText, $legacyMemoryPattern, '').Trim()
        Write-Utf8File $agentSource ($agentText + [Environment]::NewLine)
    } elseif ([regex]::IsMatch($agentText, $legacyMemoryPattern)) {
        $agentText = $agentText.Replace($legacyMemoryStart, $memoryStart).Replace($legacyMemoryEnd, $memoryEnd)
        Write-Utf8File $agentSource ($agentText + [Environment]::NewLine)
    } else {
        $agentText = ($agentText + [Environment]::NewLine + [Environment]::NewLine + $memoryInstruction).Trim()
        Write-Utf8File $agentSource ($agentText + [Environment]::NewLine)
    }

    $plan = [Collections.Generic.List[object]]::new()
    $plan.Add((New-PlanItem 'instructions' $agentSource (Join-Path $CodexHome 'AGENTS.md') 'agents'))
    $plan.Add((New-PlanItem 'memory' (Join-Path $prepared 'memory') $portableMemoryTarget))
    $preparedSkillsRoot = Join-Path $prepared 'skills'
    if (Test-Path -LiteralPath $preparedSkillsRoot) {
        foreach ($skill in Get-ChildItem -Directory -Force -LiteralPath $preparedSkillsRoot) {
            $plan.Add((New-PlanItem 'skill' $skill.FullName (Join-Path $SkillsRoot $skill.Name)))
        }
    }
    $promptsRoot = Join-Path $prepared 'prompts'
    if (Test-Path -LiteralPath $promptsRoot) {
        foreach ($prompt in Get-ChildItem -File -Force -LiteralPath $promptsRoot) {
            $plan.Add((New-PlanItem 'prompt' $prompt.FullName (Join-Path $CodexHome ('prompts/' + $prompt.Name))))
        }
    }
    $integrationsRoot = Join-Path $prepared 'integrations'
    $integrationTarget = Join-Path $HomeDirectory '.codex-personalization/integrations'
    if (Test-Path -LiteralPath $integrationsRoot) {
        $plan.Add((New-PlanItem 'integration-intent' $integrationsRoot $integrationTarget))
        $portableConfig = Join-Path $integrationsRoot 'portable-config.toml'
        if (Test-Path -LiteralPath $portableConfig) {
            $plan.Add((New-PlanItem 'portable-config' $portableConfig (Join-Path $CodexHome 'config.toml') 'config'))
        }
    }
    foreach ($external in $manifest.externalReferences) {
        if ($external.action -eq 'include') {
            if (-not $externalMap.ContainsKey($external.id)) {
                $plan.Add((New-PlanItem 'external' '' '' 'external' 'needs-path-map'))
            } else {
                $source = Join-Path $bundleRoot ([string]$external.payload)
                $externalPrepared = Join-Path $temporaryRoot ('external-' + $external.id)
                Copy-TransformedTree $source $externalPrepared $mapping
                $plan.Add((New-PlanItem 'external' $externalPrepared $externalMap[$external.id]))
            }
        } elseif ($external.action -eq 'map-only' -and -not $externalMap.ContainsKey($external.id)) {
            $plan.Add((New-PlanItem 'external-map' '' '' 'external' 'needs-path-map'))
        }
    }

    if (-not $ReportPath) {
        $reportDirectory = if ((Get-Item -LiteralPath $Bundle).PSIsContainer) { Split-Path -Parent $Bundle } else { Split-Path -Parent $Bundle }
        $ReportPath = Join-Path $reportDirectory ('dry-run-' + (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssfffffffZ') + '.md')
    }
    $report = [Collections.Generic.List[string]]::new()
    $report.Add('# Codex personalization restore preview')
    $report.Add('')
    $report.Add('- Bundle format: ' + $manifest.formatVersion)
    $report.Add('- Source platform: ' + $manifest.sourcePlatform)
    $report.Add('- Target platform: windows')
    $report.Add('- Conflict policy: ' + $ConflictPolicy.ToLowerInvariant())
    $report.Add('- Hash verification: passed')
    $report.Add('')
    $report.Add('| Status | Category | Target |')
    $report.Add('|---|---|---|')
    foreach ($item in $plan) { $report.Add('| ' + $item.status + ' | ' + $item.category + ' | ' + ($item.target -replace '\|', '\|') + ' |') }
    $report.Add('')
    $report.Add('Plugin, MCP, and automation definitions are restored as pending reconstruction intent. Authentication is never restored.')
    if ($missingMaps.Count -gt 0) { $report.Add(''); $report.Add('Missing external mappings: ' + ($missingMaps -join ', ')) }
    Write-Utf8File $ReportPath (($report -join [Environment]::NewLine) + [Environment]::NewLine)
    Write-Output "Dry-run report: $ReportPath"
    if (-not $Apply) { exit 0 }
    if ($missingMaps.Count -gt 0) { throw 'Apply is blocked until all included and map-only external references have target mappings.' }

    $backupRoot = Join-Path $CodexHome ('backups/memory-migrator/' + (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssfffffffZ'))
    [IO.Directory]::CreateDirectory((Join-Path $backupRoot 'items')) | Out-Null
    $backupEntries = [Collections.Generic.List[object]]::new()
    $log = [Collections.Generic.List[string]]::new()
    $actionable = [Collections.Generic.List[object]]::new()
    foreach ($item in $plan) {
        if ($item.status -in @('identical', 'needs-path-map')) { $log.Add("SKIP $($item.category) $($item.status) $($item.target)"); continue }
        if ($item.status -eq 'conflict' -and $ConflictPolicy -eq 'Keep') { $log.Add("KEEP $($item.category) $($item.target)"); continue }
        if ($item.status -eq 'conflict' -and $ConflictPolicy -eq 'Merge' -and $item.mode -notin @('agents', 'config')) {
            $log.Add("KEEP non-mergeable $($item.category) $($item.target)")
            continue
        }
        $actionable.Add($item)
        Backup-Target $item.target $backupRoot $backupEntries
    }
    $backupManifest = [ordered]@{
        version = 1
        createdAt = (Get-Date).ToUniversalTime().ToString('o')
        bundle = [IO.Path]::GetFileName($Bundle)
        homeDirectory = $HomeDirectory
        codexHome = $CodexHome
        skillsRoot = $SkillsRoot
        entries = @($backupEntries)
    }
    Write-Utf8File (Join-Path $backupRoot 'backup-manifest.json') (($backupManifest | ConvertTo-Json -Depth 8) + [Environment]::NewLine)
    $tab = [char]9
    $backupTsv = [Collections.Generic.List[string]]::new()
    $backupTsv.Add(('target', 'existed', 'backup' -join $tab))
    foreach ($entry in $backupEntries) {
        if ($entry.target.IndexOfAny(@([char]9, [char]10, [char]13)) -ge 0) { throw 'A restore target contains a tab or newline.' }
        $backupTsv.Add(($entry.target, ([string]$entry.existed).ToLowerInvariant(), $entry.backup -join $tab))
    }
    Write-Utf8File (Join-Path $backupRoot 'backup-manifest.tsv') (($backupTsv -join [Environment]::NewLine) + [Environment]::NewLine)
    Write-Utf8File (Join-Path $backupRoot 'restore.log') (($log -join [Environment]::NewLine) + [Environment]::NewLine)

    foreach ($item in $actionable) {
        if ($item.mode -eq 'agents' -and $item.status -eq 'conflict' -and $ConflictPolicy -eq 'Merge') {
            Merge-AgentInstructions $item.source $item.target
            $log.Add("MERGE instructions $($item.target)")
        } elseif ($item.mode -eq 'config' -and $item.status -eq 'conflict' -and $ConflictPolicy -eq 'Merge') {
            Merge-PortableConfig $item.source $item.target
            $log.Add("MERGE config $($item.target)")
        } else {
            Copy-ReplacingTarget $item.source $item.target
            $log.Add("WRITE $($item.category) $($item.target)")
        }
        Write-Utf8File (Join-Path $backupRoot 'restore.log') (($log -join [Environment]::NewLine) + [Environment]::NewLine)
    }
    $verification = [Collections.Generic.List[string]]::new()
    $verification.Add('# Codex personalization post-restore verification')
    $verification.Add('')
    $failedVerification = $false
    foreach ($item in $actionable) {
        $passed = $false
        if ($item.mode -eq 'agents' -and $item.status -eq 'conflict' -and $ConflictPolicy -eq 'Merge') {
            $targetText = [IO.File]::ReadAllText($item.target)
            $passed = $targetText.Contains('<!-- vk-memory-move:import:start -->') -and $targetText.Contains('<!-- vk-memory-move:import:end -->')
        } elseif ($item.mode -eq 'config' -and $item.status -eq 'conflict' -and $ConflictPolicy -eq 'Merge') {
            $targetText = [IO.File]::ReadAllText($item.target)
            $passed = $true
            foreach ($line in Get-Content -Encoding UTF8 -LiteralPath $item.source) {
                if ($line -match '^\s*([A-Za-z0-9_.-]+)\s*=') {
                    if ($targetText -notmatch ('(?m)^\s*' + [regex]::Escape($Matches[1]) + '\s*=')) { $passed = $false; break }
                }
            }
        } else {
            $passed = (Get-TreeDigest $item.source) -eq (Get-TreeDigest $item.target)
        }
        if (-not $passed) { $failedVerification = $true }
        $verification.Add('- ' + $(if ($passed) { 'passed' } else { 'FAILED' }) + ': ' + $item.category + ' -> ' + $item.target)
    }
    $verification.Add('')
    $verification.Add('Plugin, MCP, and automation reconstruction remains pending until separately verified.')
    $verificationPath = Join-Path $backupRoot 'post-restore-report.md'
    Write-Utf8File $verificationPath (($verification -join [Environment]::NewLine) + [Environment]::NewLine)
    if ($failedVerification) { throw "Restore writes completed but post-restore verification failed. Review $verificationPath and use rollback if needed." }
    Write-Output "Restore applied. Backup: $backupRoot"
    Write-Output "Verification: $verificationPath"
    Write-Output 'Restart Codex or open a new task to load restored rules, skills, prompts, and configuration.'
} finally {
    if (Test-Path -LiteralPath $temporaryRoot) { Remove-Item -Recurse -Force -LiteralPath $temporaryRoot }
}
