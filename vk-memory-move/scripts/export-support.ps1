function Get-PersonalSkillDirectory {
    param([string]$HomeDirectory, [string]$CodexHome)
    $result = [Collections.Generic.List[object]]::new()
    $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($root in @((Join-Path $CodexHome 'skills'), (Join-Path $HomeDirectory '.agents/skills'))) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($item in Get-ChildItem -Directory -Force -LiteralPath $root | Sort-Object Name) {
            if ($item.Name.StartsWith('.') -or $names.Contains($item.Name)) { continue }
            $resolved = Resolve-LinkSource $item.FullName
            if (Test-Path -LiteralPath (Join-Path $resolved 'SKILL.md')) {
                $result.Add([pscustomobject]@{ name = $item.Name; path = $resolved })
                $null = $names.Add($item.Name)
            }
        }
    }
    return @($result)
}

function Get-LogicalSourceName {
    param([string]$Path, [string]$HomeDirectory, [string]$CodexHome)
    $dollar = [char]36
    if (Test-PathInside $Path $CodexHome) {
        return $dollar + '{CODEX_HOME}/' + (Get-PortableRelativePath $CodexHome $Path)
    }
    if (Test-PathInside $Path $HomeDirectory) {
        return $dollar + '{HOME}/' + (Get-PortableRelativePath $HomeDirectory $Path)
    }
    return [IO.Path]::GetFileName($Path)
}

function Get-ExternalReferenceCandidate {
    param(
        [string[]]$TextFiles,
        [string]$HomeDirectory,
        [string]$CodexHome,
        [string]$SkillRoot
    )
    $found = [Collections.Generic.List[object]]::new()
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($source in $TextFiles | Sort-Object -Unique) {
        if (-not (Test-Path -LiteralPath $source) -or -not (Test-TextFile $source)) { continue }
        foreach ($line in [IO.File]::ReadLines($source)) {
            $values = [Collections.Generic.List[string]]::new()
            $trimmed = $line.Trim().Trim([char]96, [char]34, [char]39)
            if ($trimmed) { $values.Add($trimmed) }
            foreach ($match in [regex]::Matches($line, '["'']([^"'']+)["'']')) {
                $values.Add($match.Groups[1].Value)
            }
            $pathPattern = '(?i)(?:[A-Z]:\\|/(?:Users|home|Volumes)/)[^"''<>|\r\n]+?\.(?:md|txt|json|toml|yaml|yml|png|jpe?g|webp|pdf|docx|pptx|xlsx)'
            foreach ($match in [regex]::Matches($line, $pathPattern)) { $values.Add($match.Value) }
            foreach ($candidate in $values) {
                $value = $candidate.Trim().TrimEnd('.', ',', ';', ':', ')', ']', '}')
                if (-not [IO.Path]::IsPathRooted($value) -or -not (Test-Path -LiteralPath $value)) { continue }
                $full = (Get-Item -Force -LiteralPath $value).FullName
                if ((Test-PathInside $full $CodexHome) -or (Test-PathInside $full $SkillRoot)) { continue }
                if (-not $seen.Add($full)) { continue }
                $item = Get-Item -Force -LiteralPath $full
                $size = if ($item.PSIsContainer) {
                    (Get-ChildItem -Recurse -File -Force -LiteralPath $full -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                } else { $item.Length }
                if ($null -eq $size) { $size = 0 }
                $found.Add([pscustomobject]@{
                    path = $full
                    referenced_by = Get-LogicalSourceName $source $HomeDirectory $CodexHome
                    type = if ($item.PSIsContainer) { 'directory' } else { 'file' }
                    size_bytes = [long]$size
                    risk = if ($size -gt 10MB) { 'high' } else { 'medium' }
                })
            }
        }
    }
    $result = [Collections.Generic.List[object]]::new()
    $index = 1
    foreach ($item in $found | Sort-Object path) {
        $result.Add([pscustomobject]@{
            id = "EXTERNAL_$index"
            action = 'decide'
            path = $item.path
            referenced_by = $item.referenced_by
            type = $item.type
            size_bytes = $item.size_bytes
            risk = $item.risk
        })
        $index++
    }
    return @($result)
}

function Read-ExternalDecision {
    param([object[]]$Candidates, [string]$Path)
    if ($Candidates.Count -eq 0) { return @() }
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        throw 'External references require -ExternalDecisionFile. Run -InventoryOnly first.'
    }
    $rows = @(Import-Csv -Delimiter ([char]9) -LiteralPath $Path)
    $byId = @{}
    foreach ($row in $rows) { $byId[$row.id] = $row }
    $result = [Collections.Generic.List[object]]::new()
    foreach ($candidate in $Candidates) {
        if (-not $byId.ContainsKey($candidate.id)) { throw "Missing decision for $($candidate.id)." }
        $row = $byId[$candidate.id]
        if ($row.path -ne $candidate.path) { throw "The path for $($candidate.id) changed. Rerun inventory." }
        if ($row.action -notin @('include', 'map-only', 'skip')) {
            throw "Invalid action for $($candidate.id): $($row.action)"
        }
        $result.Add([pscustomobject]@{
            id = $candidate.id
            action = $row.action
            path = $candidate.path
            referenced_by = $candidate.referenced_by
            type = $candidate.type
            size_bytes = $candidate.size_bytes
            risk = $candidate.risk
        })
    }
    return @($result)
}

function Write-PortableConfigFile {
    param([string]$Source, [string]$Destination)
    if (-not (Test-Path -LiteralPath $Source)) { return }
    $sections = Get-TomlMap $Source
    $allowed = [ordered]@{
        '(root)' = @('model', 'model_reasoning_effort', 'disable_response_storage', 'personality')
        'desktop' = @('followUpQueueMode')
        'features' = @('memories', 'personality', 'fast_mode')
        'memories' = @('generate_memories', 'use_memories', 'disable_on_external_context', 'min_rate_limit_remaining_percent')
    }
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('# Portable preferences exported by vk-memory-move.')
    foreach ($entry in $allowed.GetEnumerator()) {
        if (-not $sections.ContainsKey($entry.Key)) { continue }
        $keys = @($entry.Value | Where-Object { $sections[$entry.Key].Contains($_) })
        if ($keys.Count -eq 0) { continue }
        if ($entry.Key -ne '(root)') {
            $lines.Add('')
            $lines.Add('[' + $entry.Key + ']')
        }
        foreach ($key in $keys) { $lines.Add("$key = $($sections[$entry.Key][$key])") }
    }
    if ($lines.Count -gt 1) {
        Write-Utf8File $Destination (($lines -join [Environment]::NewLine) + [Environment]::NewLine)
    }
}

function Convert-TomlScalar {
    param([object]$Value)
    if ($null -eq $Value) { return $null }
    $text = ([string]$Value).Trim()
    if ($text.Length -ge 2 -and (($text[0] -eq [char]34 -and $text[-1] -eq [char]34) -or ($text[0] -eq [char]39 -and $text[-1] -eq [char]39))) {
        return $text.Substring(1, $text.Length - 2)
    }
    return $text
}

function Get-IntegrationIntent {
    param([string]$ConfigPath)
    $marketplaces = [Collections.Generic.List[object]]::new()
    $plugins = [Collections.Generic.List[object]]::new()
    $mcp = [ordered]@{}
    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        return [pscustomobject]@{ marketplaces = @(); plugins = @(); mcp = @() }
    }
    $sections = Get-TomlMap $ConfigPath
    foreach ($section in $sections.Keys) {
        if ($section -match '^marketplaces\.(.+)$') {
            $values = $sections[$section]
            $marketplaces.Add([pscustomobject]@{
                name = $Matches[1].Trim([char]34, [char]39)
                source_type = Convert-TomlScalar $values['source_type']
                source = Convert-TomlScalar $values['source']
                ref = Convert-TomlScalar $values['ref']
            })
        } elseif ($section -match '^plugins\.(.+)$') {
            $plugins.Add([pscustomobject]@{
                id = $Matches[1].Trim([char]34, [char]39)
                enabled = Convert-TomlScalar $sections[$section]['enabled']
            })
        } elseif ($section -match '^mcp_servers\.([^.]+)(?:\.env)?$') {
            $name = $Matches[1]
            if (-not $mcp.Contains($name)) {
                $mcp[$name] = [ordered]@{
                    name = $name
                    url = $null
                    oauth_resource = $null
                    command = $null
                    args = $null
                    env_names = [Collections.Generic.List[string]]::new()
                }
            }
            if ($section.EndsWith('.env')) {
                foreach ($key in $sections[$section].Keys) { $mcp[$name].env_names.Add($key) }
            } else {
                foreach ($key in @('url', 'oauth_resource', 'command', 'args')) {
                    if ($sections[$section].Contains($key)) {
                        $mcp[$name][$key] = Convert-TomlScalar $sections[$section][$key]
                    }
                }
            }
        }
    }
    return [pscustomobject]@{ marketplaces = @($marketplaces); plugins = @($plugins); mcp = @($mcp.Values) }
}

function Convert-PayloadPaths {
    param(
        [string]$PayloadRoot,
        [string]$HomeDirectory,
        [string]$CodexHome,
        [string]$Documents,
        [object[]]$ExternalDecisions
    )
    $dollar = [char]36
    $mappings = [Collections.Generic.List[object]]::new()
    $mappings.Add([pscustomobject]@{ source = $CodexHome; token = $dollar + '{CODEX_HOME}' })
    $mappings.Add([pscustomobject]@{ source = $Documents; token = $dollar + '{DOCUMENTS}' })
    $mappings.Add([pscustomobject]@{ source = $HomeDirectory; token = $dollar + '{HOME}' })
    foreach ($decision in $ExternalDecisions) {
        $mappings.Add([pscustomobject]@{ source = $decision.path; token = $dollar + '{' + $decision.id + '}' })
    }
    $textExtensions = @('.md', '.txt', '.toml', '.json', '.yaml', '.yml', '.ps1', '.sh', '.tsv')
    foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $PayloadRoot) {
        if ($textExtensions -notcontains $file.Extension.ToLowerInvariant() -or -not (Test-TextFile $file.FullName)) { continue }
        $content = [IO.File]::ReadAllText($file.FullName)
        Write-Utf8File $file.FullName (Convert-ToPortablePathText $content @($mappings))
    }
}

function Write-BundleChecksums {
    param([string]$BundleRoot)
    $lines = [Collections.Generic.List[string]]::new()
    foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $BundleRoot | Where-Object Name -ne 'SHA256SUMS' | Sort-Object FullName) {
        $relative = Get-PortableRelativePath $BundleRoot $file.FullName
        $lines.Add("$(Get-FileSha256 $file.FullName)  $relative")
    }
    Write-Utf8File (Join-Path $BundleRoot 'SHA256SUMS') (($lines -join [Environment]::NewLine) + [Environment]::NewLine)
}
