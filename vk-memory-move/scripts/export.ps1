[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$CodexHome = $env:CODEX_HOME,
    [string]$HomeDirectory = $HOME,
    [string]$ExternalDecisionFile,
    [switch]$InventoryOnly,
    [switch]$AutoSkipExternal
)

. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'export-support.ps1')

if ([string]::IsNullOrWhiteSpace($HomeDirectory)) {
    throw 'HOME could not be resolved. Pass -HomeDirectory explicitly.'
}
$HomeDirectory = [IO.Path]::GetFullPath($HomeDirectory)
if ([string]::IsNullOrWhiteSpace($CodexHome)) { $CodexHome = Join-Path $HomeDirectory '.codex' }
$CodexHome = [IO.Path]::GetFullPath($CodexHome)
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
$documents = [Environment]::GetFolderPath('MyDocuments')
if ([string]::IsNullOrWhiteSpace($documents)) { $documents = Join-Path $HomeDirectory 'Documents' }
$skillRoot = Split-Path -Parent $PSScriptRoot
[IO.Directory]::CreateDirectory($OutputDirectory) | Out-Null

$agentsPath = Join-Path $CodexHome 'AGENTS.md'
$memoryRoot = Join-Path $CodexHome 'memories'
$promptRoot = Join-Path $CodexHome 'prompts'
$automationRoot = Join-Path $CodexHome 'automations'
$configPath = Join-Path $CodexHome 'config.toml'
$skills = @(Get-PersonalSkillDirectory $HomeDirectory $CodexHome)

$textSources = [Collections.Generic.List[string]]::new()
if (Test-Path -LiteralPath $agentsPath) { $textSources.Add($agentsPath) }
foreach ($skill in $skills) {
    foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $skill.path) {
        if ($file.Extension.ToLowerInvariant() -in @('.md', '.txt', '.toml', '.json', '.yaml', '.yml', '.ps1', '.sh')) {
            $relative = [IO.Path]::GetRelativePath($skill.path, $file.FullName)
            if (-not (Test-DeniedRelativePath $relative) -and -not (Test-DeniedItem $file)) {
                $textSources.Add($file.FullName)
            }
        }
    }
}
if (Test-Path -LiteralPath $automationRoot) {
    foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $automationRoot -Filter automation.toml) {
        $textSources.Add($file.FullName)
    }
}
if (Test-Path -LiteralPath $configPath) { $textSources.Add($configPath) }

$candidates = @(Get-ExternalReferenceCandidate @($textSources) $HomeDirectory $CodexHome $skillRoot)
$candidatePath = Join-Path $OutputDirectory 'external-candidates.tsv'
if ($candidates.Count -gt 0) {
    $candidates | Export-Csv -Delimiter ([char]9) -NoTypeInformation -Encoding utf8 -LiteralPath $candidatePath
} else {
    $tab = [char]9
    Write-Utf8File $candidatePath (('id', 'action', 'path', 'referenced_by', 'type', 'size_bytes', 'risk' -join $tab) + [Environment]::NewLine)
}

if ($InventoryOnly) {
    $dollar = [char]36
    $lines = @(
        '# Codex personalization export inventory',
        '',
        ('- Codex home: ' + $dollar + '{CODEX_HOME}'),
        ('- Personal skills: ' + $skills.Count),
        ('- External candidates: ' + $candidates.Count),
        '',
        ('Decision table: ' + $candidatePath),
        '',
        'No external file was copied. Use the automatic safe export to skip all candidates, or set actions to include, map-only, or skip when external content is required.'
    )
    $previewPath = Join-Path $OutputDirectory 'MIGRATION_INVENTORY.md'
    Write-Utf8File $previewPath (($lines -join [Environment]::NewLine) + [Environment]::NewLine)
    Write-Output "Inventory complete: $previewPath"
    Write-Output "External decisions: $candidatePath"
    exit 0
}

if ($AutoSkipExternal -and -not [string]::IsNullOrWhiteSpace($ExternalDecisionFile)) {
    throw 'Use either -AutoSkipExternal or -ExternalDecisionFile, not both.'
}
if ($AutoSkipExternal -and $candidates.Count -gt 0) {
    $autoDecisionPath = Join-Path $OutputDirectory 'external-decisions.auto.tsv'
    $autoDecisions = @($candidates | ForEach-Object {
        [pscustomobject]@{
            id = $_.id
            action = 'skip'
            path = $_.path
            referenced_by = $_.referenced_by
            type = $_.type
            size_bytes = $_.size_bytes
            risk = $_.risk
        }
    })
    $autoDecisions | Export-Csv -Delimiter ([char]9) -NoTypeInformation -Encoding utf8 -LiteralPath $autoDecisionPath
    $ExternalDecisionFile = $autoDecisionPath
    Write-Output "Auto-skipped external references: $($candidates.Count)"
    Write-Output "Automatic decisions: $autoDecisionPath"
}
$decisions = @(Read-ExternalDecision $candidates $ExternalDecisionFile)
$timestamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
$workRoot = Join-Path $OutputDirectory ('.memory-migrator-staging-' + [guid]::NewGuid().ToString('N'))
$bundleRoot = Join-Path $workRoot 'codex-personalization-bundle'
$payloadRoot = Join-Path $bundleRoot 'payload'
$warnings = [Collections.Generic.List[string]]::new()

[IO.Directory]::CreateDirectory((Join-Path $bundleRoot 'bootstrap')) | Out-Null
foreach ($relative in @('instructions', 'memory/sources', 'skills', 'prompts', 'external', 'integrations/automations')) {
    [IO.Directory]::CreateDirectory((Join-Path $payloadRoot $relative)) | Out-Null
}

try {
    $preScan = [Collections.Generic.List[string]]::new()
    foreach ($path in @($agentsPath, $memoryRoot, $promptRoot, $automationRoot, $configPath)) {
        if (Test-Path -LiteralPath $path) { $preScan.Add($path) }
    }
    foreach ($skill in $skills) { $preScan.Add($skill.path) }
    foreach ($decision in $decisions | Where-Object action -eq 'include') { $preScan.Add($decision.path) }
    Invoke-SecretScanner @($preScan) (Join-Path $OutputDirectory 'secret-scan-source.md')

    if (Test-Path -LiteralPath $agentsPath) {
        Copy-Item -Force -LiteralPath $agentsPath -Destination (Join-Path $payloadRoot 'instructions/AGENTS.md')
    }

    $memoryFiles = @()
    if (Test-Path -LiteralPath $memoryRoot) {
        $memoryFiles = @(
            Get-ChildItem -Recurse -File -Force -LiteralPath $memoryRoot -Filter '*.md' |
                Where-Object { -not (Test-DeniedRelativePath ([IO.Path]::GetRelativePath($memoryRoot, $_.FullName))) }
        )
        foreach ($file in $memoryFiles) {
            $relative = Get-PortableRelativePath $memoryRoot $file.FullName
            $destination = Join-Path (Join-Path $payloadRoot 'memory/sources') $relative
            [IO.Directory]::CreateDirectory((Split-Path -Parent $destination)) | Out-Null
            Copy-Item -Force -LiteralPath $file.FullName -Destination $destination
        }
    }
    $portableMemory = [Collections.Generic.List[string]]::new()
    $portableMemory.Add('# Portable Codex Memory')
    $portableMemory.Add('')
    $portableMemory.Add('Generated from reviewed Markdown memory sources. Explicit task instructions override this recall layer.')
    foreach ($file in $memoryFiles | Sort-Object FullName) {
        $portableMemory.Add('')
        $portableMemory.Add('## ' + (Get-PortableRelativePath $memoryRoot $file.FullName))
        $portableMemory.Add('')
        $portableMemory.Add([IO.File]::ReadAllText($file.FullName).Trim())
    }
    Write-Utf8File (Join-Path $payloadRoot 'memory/portable-memory.md') (($portableMemory -join [Environment]::NewLine) + [Environment]::NewLine)

    foreach ($skill in $skills) {
        Copy-PortableTree $skill.path (Join-Path $payloadRoot ('skills/' + $skill.name))
    }

    if (Test-Path -LiteralPath $promptRoot) {
        foreach ($file in Get-ChildItem -File -Force -LiteralPath $promptRoot -Filter '*.md') {
            Copy-Item -Force -LiteralPath $file.FullName -Destination (Join-Path $payloadRoot ('prompts/' + $file.Name))
        }
    }

    $automationIds = [Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $automationRoot) {
        foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $automationRoot -Filter automation.toml) {
            $id = $file.Directory.Name
            Copy-Item -Force -LiteralPath $file.FullName -Destination (Join-Path $payloadRoot ("integrations/automations/$id.toml"))
            $automationIds.Add($id)
        }
    }
    Write-PortableConfigFile $configPath (Join-Path $payloadRoot 'integrations/portable-config.toml')

    $intent = Get-IntegrationIntent $configPath
    $pluginsDocument = [ordered]@{
        status = 'pending-reinstall'
        marketplaces = @($intent.marketplaces)
        plugins = @($intent.plugins)
    }
    Write-Utf8File (Join-Path $payloadRoot 'integrations/plugins.json') (($pluginsDocument | ConvertTo-Json -Depth 8) + [Environment]::NewLine)
    Write-Utf8File (Join-Path $payloadRoot 'integrations/mcp.json') (([ordered]@{
        status = 'pending-auth-or-path-review'
        servers = @($intent.mcp)
    } | ConvertTo-Json -Depth 8) + [Environment]::NewLine)

    $externalManifest = [Collections.Generic.List[object]]::new()
    foreach ($decision in $decisions) {
        $payloadPath = $null
        if ($decision.action -eq 'include') {
            $leaf = [IO.Path]::GetFileName($decision.path.TrimEnd([char]92, [char]47))
            $destination = Join-Path $payloadRoot ("external/$($decision.id)/$leaf")
            Copy-PortableTree $decision.path $destination
            $payloadPath = 'payload/external/' + $decision.id + '/' + $leaf
        }
        $externalManifest.Add([ordered]@{
            id = $decision.id
            action = $decision.action
            type = $decision.type
            size_bytes = $decision.size_bytes
            risk = $decision.risk
            referenced_by = $decision.referenced_by
            payload = $payloadPath
        })
    }
    $tab = [char]9
    $externalLines = [Collections.Generic.List[string]]::new()
    $externalLines.Add(('id', 'action', 'type', 'size_bytes', 'risk', 'payload', 'referenced_by' -join $tab))
    foreach ($external in $externalManifest) {
        $values = @($external.id, $external.action, $external.type, $external.size_bytes, $external.risk, $external.payload, $external.referenced_by)
        foreach ($value in $values) {
            if ([string]$value -match "[`t`r`n]") { throw "External manifest field contains a tab or newline: $($external.id)" }
        }
        $externalLines.Add(($values -join $tab))
    }
    Write-Utf8File (Join-Path $payloadRoot 'integrations/external-references.tsv') (($externalLines -join [Environment]::NewLine) + [Environment]::NewLine)

    Convert-PayloadPaths $payloadRoot $HomeDirectory $CodexHome $documents $decisions
    Copy-Item -Force -LiteralPath (Join-Path $skillRoot 'assets/RESTORE_PROMPT.md') -Destination (Join-Path $bundleRoot 'RESTORE_PROMPT.md')
    foreach ($name in @('common.sh', 'restore.ps1', 'restore.sh', 'rollback.ps1', 'rollback.sh')) {
        $source = Join-Path $PSScriptRoot $name
        if (-not (Test-Path -LiteralPath $source)) { throw "Missing bootstrap script: $source" }
        Copy-Item -Force -LiteralPath $source -Destination (Join-Path $bundleRoot ('bootstrap/' + $name))
    }

    Invoke-SecretScanner @($payloadRoot) (Join-Path $OutputDirectory 'secret-scan-bundle.md')

    $report = [Collections.Generic.List[string]]::new()
    $report.Add('# Codex Personalization Migration Report')
    $report.Add('')
    $report.Add('- Format: 1.0')
    $report.Add('- Created: ' + (Get-Date).ToUniversalTime().ToString('o'))
    $report.Add('- Source platform: windows')
    $report.Add('- Skills: ' + $skills.Count)
    $report.Add('- Memory sources: ' + $memoryFiles.Count)
    $report.Add('- External references: ' + $decisions.Count)
    $report.Add('')
    $report.Add('Plugins, MCP servers, and automations remain pending until reconstructed and verified on the target computer.')
    if ($warnings.Count -gt 0) {
        $report.Add('')
        $report.Add('## Warnings')
        foreach ($warning in $warnings) { $report.Add('- ' + $warning) }
    }
    Write-Utf8File (Join-Path $bundleRoot 'MIGRATION_REPORT.md') (($report -join [Environment]::NewLine) + [Environment]::NewLine)

    $assets = [Collections.Generic.List[object]]::new()
    foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $bundleRoot | Where-Object Name -notin @('manifest.json', 'SHA256SUMS')) {
        $assets.Add([ordered]@{
            path = Get-PortableRelativePath $bundleRoot $file.FullName
            sha256 = Get-FileSha256 $file.FullName
            bytes = $file.Length
        })
    }
    $manifest = [ordered]@{
        formatVersion = '1.0'
        createdAt = (Get-Date).ToUniversalTime().ToString('o')
        sourcePlatform = 'windows'
        generator = [ordered]@{ name = 'vk-memory-move'; version = '0.1.3' }
        pathVariables = @('HOME', 'CODEX_HOME', 'DOCUMENTS') + @($decisions | ForEach-Object id)
        assets = @($assets)
        externalReferences = @($externalManifest)
        integrations = [ordered]@{
            plugins = @($intent.plugins | ForEach-Object id)
            mcp = @($intent.mcp | ForEach-Object name)
            automations = @($automationIds)
            status = 'pending'
        }
        warnings = @($warnings)
    }
    Write-Utf8File (Join-Path $bundleRoot 'manifest.json') (($manifest | ConvertTo-Json -Depth 12) + [Environment]::NewLine)
    Write-BundleChecksums $bundleRoot

    $zipPath = Join-Path $OutputDirectory "codex-personalization-$timestamp.zip"
    Compress-Archive -LiteralPath $bundleRoot -DestinationPath $zipPath -CompressionLevel Optimal
    $sidecar = $zipPath + '.sha256'
    Write-Utf8File $sidecar ((Get-FileSha256 $zipPath) + '  ' + [IO.Path]::GetFileName($zipPath) + [Environment]::NewLine)
    Write-Output "Bundle: $zipPath"
    Write-Output "SHA-256: $sidecar"
    Write-Output "External inventory: $candidatePath"
} finally {
    if (Test-Path -LiteralPath $workRoot) { Remove-Item -Recurse -Force -LiteralPath $workRoot }
}
