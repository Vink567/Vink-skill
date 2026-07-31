Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:BundleFormatVersion = '1.0'
$script:DeniedDirectoryNames = @(
    '.git', '.svn', '.hg', 'node_modules', '__pycache__', 'cache', 'logs',
    'sessions', 'archived_sessions', 'attachments', 'generated_images',
    'browser', 'secrets', 'mcp-oauth-locks'
)
$script:DeniedFilePatterns = @(
    'auth.json', '*.sqlite', '*.sqlite-shm', '*.sqlite-wal', '*.db', '*.db-shm',
    '*.db-wal', '*.log', '*.cookie', '*.cookies', '.env', '.env.*',
    '*credential*', '*password*', '*secret*', '*token*', 'installation_id',
    'cap_sid', 'session_index.jsonl', '*.exe', '*.dll', '*.dylib', '*.pem',
    '*.p12', '*.pfx', '*.key'
)

function Write-Utf8File {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent) { [IO.Directory]::CreateDirectory($parent) | Out-Null }
    [IO.File]::WriteAllText($Path, $Content, [Text.UTF8Encoding]::new($false))
}

function Get-PortableRelativePath {
    param([Parameter(Mandatory)][string]$Base, [Parameter(Mandatory)][string]$Path)
    return [IO.Path]::GetRelativePath(
        [IO.Path]::GetFullPath($Base),
        [IO.Path]::GetFullPath($Path)
    ).Replace([char]92, [char]47)
}

function Test-PathInside {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Root)
    $candidate = [IO.Path]::GetFullPath($Path).TrimEnd([char]92, [char]47) + [IO.Path]::DirectorySeparatorChar
    $container = [IO.Path]::GetFullPath($Root).TrimEnd([char]92, [char]47) + [IO.Path]::DirectorySeparatorChar
    return $candidate.StartsWith($container, [StringComparison]::OrdinalIgnoreCase)
}

function Test-DeniedRelativePath {
    param([Parameter(Mandatory)][string]$RelativePath)
    foreach ($segment in $RelativePath.Replace([char]92, [char]47).Split([char]47)) {
        if ($script:DeniedDirectoryNames -contains $segment) { return $true }
    }
    return $false
}

function Test-DeniedItem {
    param([Parameter(Mandatory)][IO.FileSystemInfo]$Item)
    if ($Item.PSIsContainer -and $script:DeniedDirectoryNames -contains $Item.Name) { return $true }
    if (-not $Item.PSIsContainer) {
        foreach ($pattern in $script:DeniedFilePatterns) {
            if ($Item.Name -like $pattern) { return $true }
        }
    }
    return $false
}

function Resolve-LinkSource {
    param([Parameter(Mandatory)][string]$Path)
    $item = Get-Item -Force -LiteralPath $Path
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) { return $item.FullName }
    $target = @($item.Target)[0]
    if ([string]::IsNullOrWhiteSpace($target)) { throw "Cannot resolve link target: $Path" }
    if (-not [IO.Path]::IsPathRooted($target)) { $target = Join-Path $item.Parent.FullName $target }
    return (Resolve-Path -LiteralPath $target).Path
}

function Copy-PortableTree {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Destination)
    $resolved = Resolve-LinkSource $Source
    $root = Get-Item -Force -LiteralPath $resolved
    if (Test-DeniedItem $root) { throw "Denied export source: $Source" }
    if (-not $root.PSIsContainer) {
        [IO.Directory]::CreateDirectory((Split-Path -Parent $Destination)) | Out-Null
        Copy-Item -Force -LiteralPath $resolved -Destination $Destination
        return
    }
    [IO.Directory]::CreateDirectory($Destination) | Out-Null
    foreach ($item in Get-ChildItem -Recurse -Force -LiteralPath $resolved) {
        $relative = [IO.Path]::GetRelativePath($resolved, $item.FullName)
        $target = Join-Path $Destination $relative
        if ((Test-DeniedRelativePath $relative) -or (Test-DeniedItem $item)) { continue }
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if ($item.PSIsContainer) {
            [IO.Directory]::CreateDirectory($target) | Out-Null
        } else {
            [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
            Copy-Item -Force -LiteralPath $item.FullName -Destination $target
        }
    }
}

function Test-TextFile {
    param([Parameter(Mandatory)][string]$Path)
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
        $limit = [Math]::Min($bytes.Length, 8192)
        for ($index = 0; $index -lt $limit; $index++) {
            if ($bytes[$index] -eq 0) { return $false }
        }
        return $true
    } catch { return $false }
}

function Get-TextEntropy {
    param([Parameter(Mandatory)][string]$Value)
    if ($Value.Length -eq 0) { return 0.0 }
    $entropy = 0.0
    foreach ($group in ($Value.ToCharArray() | Group-Object)) {
        $probability = $group.Count / [double]$Value.Length
        $entropy -= $probability * [Math]::Log($probability, 2)
    }
    return $entropy
}

function Invoke-SecretScanner {
    param(
        [Parameter(Mandatory)][string[]]$Paths,
        [Parameter(Mandatory)][string]$ReportPath
    )
    $rules = [ordered]@{
        PRIVATE_KEY = '-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----'
        GITHUB_TOKEN = '\bgh[pousr]_[A-Za-z0-9]{20,}\b'
        OPENAI_KEY = '\bsk-[A-Za-z0-9_-]{20,}\b'
        AWS_ACCESS_KEY = '\bAKIA[0-9A-Z]{16}\b'
        BEARER_TOKEN = '(?i)authorization\s*[:=]\s*bearer\s+[A-Za-z0-9._~+/-]{12,}'
        JWT = '\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b'
        CREDENTIAL_ASSIGNMENT = '(?i)(api[_-]?key|access[_-]?token|client[_-]?secret|password)\s*[:=]\s*["'']?(?!<|example|placeholder|redacted)[A-Za-z0-9_./+~-]{12,}'
    }
    $files = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($path in $Paths) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $item = Get-Item -Force -LiteralPath $path
        if ($item.PSIsContainer) {
            foreach ($file in Get-ChildItem -Recurse -File -Force -LiteralPath $path) {
                $relative = [IO.Path]::GetRelativePath($path, $file.FullName)
                if (-not (Test-DeniedRelativePath $relative) -and -not (Test-DeniedItem $file)) {
                    $null = $files.Add($file.FullName)
                }
            }
        } elseif (-not (Test-DeniedItem $item)) { $null = $files.Add($item.FullName) }
    }
    $findings = [Collections.Generic.List[object]]::new()
    foreach ($file in $files) {
        if (-not (Test-TextFile $file)) { continue }
        $lineNumber = 0
        foreach ($line in [IO.File]::ReadLines($file)) {
            $lineNumber++
            foreach ($rule in $rules.GetEnumerator()) {
                if ($line -match $rule.Value) {
                    $findings.Add([pscustomobject]@{ rule = $rule.Key; file = $file; line = $lineNumber })
                }
            }
            if ($line -notmatch '(?i)(sha256|placeholder|example|redacted|dummy|pattern)') {
                foreach ($match in [regex]::Matches($line, '(?<![A-Za-z0-9])[A-Za-z0-9_+/=-]{40,}(?![A-Za-z0-9])')) {
                    $value = $match.Value
                    if ($value -match '[A-Z]' -and $value -match '[a-z]' -and $value -match '[0-9]' -and (Get-TextEntropy $value) -ge 4.2) {
                        $findings.Add([pscustomobject]@{ rule = 'HIGH_ENTROPY_TOKEN'; file = $file; line = $lineNumber })
                    }
                }
            }
        }
    }
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('# Secret scan')
    $lines.Add('')
    $lines.Add("Findings: $($findings.Count)")
    $lines.Add('')
    foreach ($finding in $findings) {
        $lines.Add("- $($finding.rule): $($finding.file):$($finding.line)")
    }
    Write-Utf8File $ReportPath (($lines -join [Environment]::NewLine) + [Environment]::NewLine)
    if ($findings.Count -gt 0) {
        throw "Secret scan blocked the operation. Review $ReportPath; suspected values were not printed."
    }
}

function Get-TomlMap {
    param([Parameter(Mandatory)][string]$Path)
    $sections = @{}
    $section = '(root)'
    $sections[$section] = [ordered]@{}
    foreach ($line in Get-Content -Encoding UTF8 -LiteralPath $Path) {
        if ($line.Trim() -match '^\[([^]]+)\]$') {
            $section = $Matches[1]
            if (-not $sections.ContainsKey($section)) { $sections[$section] = [ordered]@{} }
        } elseif ($line -match '^\s*([A-Za-z0-9_.-]+)\s*=\s*(.*?)\s*$') {
            $sections[$section][$Matches[1]] = $Matches[2]
        }
    }
    return $sections
}

function Convert-ToPortablePathText {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory)][object[]]$Mappings
    )
    foreach ($mapping in ($Mappings | Sort-Object { $_.source.Length } -Descending)) {
        if ([string]::IsNullOrWhiteSpace($mapping.source)) { continue }
        foreach ($source in @($mapping.source, $mapping.source.Replace('\', '/')) | Sort-Object -Unique) {
            $replacement = [string]$mapping.token
            $Text = [regex]::Replace(
                $Text,
                [regex]::Escape($source),
                [Text.RegularExpressions.MatchEvaluator]{ param($match) $replacement },
                [Text.RegularExpressions.RegexOptions]::IgnoreCase
            )
        }
    }
    return $Text
}

function Get-FileSha256 {
    param([Parameter(Mandatory)][string]$Path)
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Test-SafeArchiveEntryName {
    param([Parameter(Mandatory)][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name) -or $Name.Contains([char]0)) { return $false }
    $portable = $Name.Replace('\', '/')
    if ($portable.StartsWith('/') -or $portable.StartsWith('//') -or $portable -match '^[A-Za-z]:') { return $false }
    foreach ($segment in $portable.Split('/')) {
        if ($segment -eq '..') { return $false }
    }
    return $true
}
