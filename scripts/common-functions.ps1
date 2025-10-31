# =============================================================================
# Agent OS Common Functions (PowerShell)
# Shared utilities for Agent OS scripts
# =============================================================================

# Colors for output (using Write-Host -ForegroundColor)
$script:Colors = @{
    Red    = 'Red'
    Green  = 'Green'
    Yellow = 'Yellow'
    Blue   = 'Cyan'
    Purple = 'Magenta'
}

# -----------------------------------------------------------------------------
# Global Variables (set by scripts that source this file)
# -----------------------------------------------------------------------------
# These should be set by the calling script:
# $BaseDir, $ProjectDir, $DryRun, $Verbose

# -----------------------------------------------------------------------------
# Output Functions
# -----------------------------------------------------------------------------

function Print-Color {
    param(
        [string]$Color,
        [string]$Message
    )
    Write-Host $Message -ForegroundColor $Color
}

function Print-Section {
    param([string]$Message)
    Write-Host ""
    Print-Color $script:Colors.Blue "=== $Message ==="
    Write-Host ""
}

function Print-Status {
    param([string]$Message)
    Print-Color $script:Colors.Blue $Message
}

function Print-Success {
    param([string]$Message)
    Print-Color $script:Colors.Green "✓ $Message"
}

function Print-Warning {
    param([string]$Message)
    Print-Color $script:Colors.Yellow "⚠️  $Message"
}

function Print-Error {
    param([string]$Message)
    Print-Color $script:Colors.Red "✗ $Message"
}

function Print-Verbose {
    param([string]$Message)
    if ($script:Verbose) {
        Write-Host "[VERBOSE] $Message" -ForegroundColor Gray
    }
}

# -----------------------------------------------------------------------------
# String Normalization Functions
# -----------------------------------------------------------------------------

function Normalize-Name {
    param([string]$Input)
    
    $normalized = $Input.ToLower()
    $normalized = $normalized -replace '[ _]', '-'
    $normalized = $normalized -replace '[^a-z0-9-]', ''
    return $normalized
}

# -----------------------------------------------------------------------------
# Improved YAML Parsing Functions
# -----------------------------------------------------------------------------

function Get-YamlValue {
    param(
        [string]$File,
        [string]$Key,
        [string]$Default = ""
    )
    
    if (-not (Test-Path $File)) {
        return $Default
    }
    
    try {
        $content = Get-Content $File -Raw
        $lines = $content -split "`n"
        
        foreach ($line in $lines) {
            # Normalize tabs to spaces and trim
            $line = $line -replace "`t", "    "
            $line = $line.Trim()
            
            # Match key: value pattern
            if ($line -match "^$Key\s*:\s*(.*)$") {
                $value = $matches[1].Trim()
                # Remove quotes if present
                $value = $value -replace "^[`"']|[`"']$", ""
                if ($value) {
                    return $value
                }
            }
        }
    }
    catch {
        Print-Verbose "Error reading YAML file: $File"
    }
    
    return $Default
}

function Get-YamlArray {
    param(
        [string]$File,
        [string]$Key
    )
    
    if (-not (Test-Path $File)) {
        return @()
    }
    
    try {
        $content = Get-Content $File
        $found = $false
        $keyIndent = -1
        $arrayIndent = -1
        $results = @()
        
        foreach ($line in $content) {
            # Normalize tabs to spaces
            $normalized = $line -replace "`t", "    "
            
            # Get indentation level
            $indent = 0
            if ($normalized -match '^(\s*)') {
                $indent = $matches[1].Length
            }
            
            $trimmed = $normalized.Trim()
            
            # Found the key
            if (-not $found -and $trimmed -match "^$Key\s*:") {
                $found = $true
                $keyIndent = $indent
                continue
            }
            
            # Process array items under the key
            if ($found) {
                # If we hit a line with same or less indentation as key, stop
                if ($trimmed -and $indent -le $keyIndent) {
                    break
                }
                
                # Look for array items (- item)
                if ($trimmed -match '^-\s+(.+)$') {
                    # Set array indent from first item
                    if ($arrayIndent -eq -1) {
                        $arrayIndent = $indent
                    }
                    
                    # Only process items at the expected indentation
                    if ($indent -eq $arrayIndent) {
                        $value = $matches[1]
                        # Remove quotes if present
                        $value = $value -replace "^[`"']|[`"']$", ""
                        $results += $value
                    }
                }
            }
        }
        
        return $results
    }
    catch {
        Print-Verbose "Error reading YAML array from file: $File"
        return @()
    }
}

# -----------------------------------------------------------------------------
# File Operations Functions
# -----------------------------------------------------------------------------

function Ensure-Dir {
    param([string]$Dir)
    
    if ($script:DryRun) {
        if (-not (Test-Path $Dir)) {
            Print-Verbose "Would create directory: $Dir"
        }
    }
    else {
        if (-not (Test-Path $Dir)) {
            New-Item -ItemType Directory -Path $Dir -Force | Out-Null
            Print-Verbose "Created directory: $Dir"
        }
    }
}

function Copy-FileWithDryRun {
    param(
        [string]$Source,
        [string]$Dest
    )
    
    if ($script:DryRun) {
        return $Dest
    }
    else {
        $destDir = Split-Path -Parent $Dest
        Ensure-Dir $destDir
        Copy-Item $Source $Dest -Force
        Print-Verbose "Copied: $Source -> $Dest"
        return $Dest
    }
}

function Write-FileWithDryRun {
    param(
        [string]$Content,
        [string]$Dest
    )
    
    if ($script:DryRun) {
        return $Dest
    }
    else {
        $destDir = Split-Path -Parent $Dest
        Ensure-Dir $destDir
        Set-Content -Path $Dest -Value $Content -NoNewline
        Print-Verbose "Wrote file: $Dest"
        return $Dest
    }
}

function Should-SkipFile {
    param(
        [string]$File,
        [bool]$OverwriteAll,
        [bool]$OverwriteType,
        [string]$FileType
    )
    
    if ($OverwriteAll) {
        return $false  # Don't skip
    }
    
    if (-not (Test-Path $File)) {
        return $false  # Don't skip - file doesn't exist
    }
    
    # Check specific overwrite flags
    switch ($FileType) {
        "agent"    { if ($OverwriteType) { return $false } }
        "command"  { if ($OverwriteType) { return $false } }
        "standard" { if ($OverwriteType) { return $false } }
    }
    
    return $true  # Skip file
}

# -----------------------------------------------------------------------------
# Profile Functions
# -----------------------------------------------------------------------------

function Get-ProfileFile {
    param(
        [string]$Profile,
        [string]$FilePath,
        [string]$BaseDir
    )
    
    $currentProfile = $Profile
    $visitedProfiles = @()
    
    while ($true) {
        # Check for circular inheritance
        if ($visitedProfiles -contains $currentProfile) {
            Print-Verbose "Circular inheritance detected at profile: $currentProfile"
            return ""
        }
        $visitedProfiles += $currentProfile
        
        $profileDir = Join-Path $BaseDir "profiles\$currentProfile"
        $fullPath = Join-Path $profileDir $FilePath
        
        # Check if file exists in current profile
        if (Test-Path $fullPath) {
            return $fullPath
        }
        
        # Check for inheritance
        $profileConfig = Join-Path $profileDir "profile-config.yml"
        if (-not (Test-Path $profileConfig)) {
            return ""
        }
        
        $inheritsFrom = Get-YamlValue $profileConfig "inherits_from" "default"
        
        if ($inheritsFrom -eq "false" -or -not $inheritsFrom) {
            return ""
        }
        
        # Check if file is excluded
        $excludedPatterns = Get-YamlArray $profileConfig "exclude_inherited_files"
        foreach ($pattern in $excludedPatterns) {
            if (Match-Pattern $FilePath $pattern) {
                return ""
            }
        }
        
        $currentProfile = $inheritsFrom
    }
}

function Get-ProfileFiles {
    param(
        [string]$Profile,
        [string]$BaseDir,
        [string]$SubDir = ""
    )
    
    $currentProfile = $Profile
    $visitedProfiles = @()
    $excludedPatterns = @()
    
    # First, collect exclusion patterns
    while ($true) {
        if ($visitedProfiles -contains $currentProfile) {
            break
        }
        $visitedProfiles += $currentProfile
        
        $profileDir = Join-Path $BaseDir "profiles\$currentProfile"
        $profileConfig = Join-Path $profileDir "profile-config.yml"
        
        if (Test-Path $profileConfig) {
            $patterns = Get-YamlArray $profileConfig "exclude_inherited_files"
            $excludedPatterns += $patterns
            
            $inheritsFrom = Get-YamlValue $profileConfig "inherits_from" "default"
            if ($inheritsFrom -eq "false" -or -not $inheritsFrom) {
                break
            }
            $currentProfile = $inheritsFrom
        }
        else {
            break
        }
    }
    
    # Now collect files starting from base profile
    $profilesToProcess = @()
    $currentProfile = $Profile
    $visitedProfiles = @()
    
    while ($true) {
        if ($visitedProfiles -contains $currentProfile) {
            break
        }
        $visitedProfiles += $currentProfile
        $profilesToProcess = @($currentProfile) + $profilesToProcess
        
        $profileDir = Join-Path $BaseDir "profiles\$currentProfile"
        $profileConfig = Join-Path $profileDir "profile-config.yml"
        
        if (Test-Path $profileConfig) {
            $inheritsFrom = Get-YamlValue $profileConfig "inherits_from" "default"
            if ($inheritsFrom -eq "false" -or -not $inheritsFrom) {
                break
            }
            $currentProfile = $inheritsFrom
        }
        else {
            break
        }
    }
    
    # Process profiles from base to specific
    $allFiles = @{}
    foreach ($procProfile in $profilesToProcess) {
        $profileDir = Join-Path $BaseDir "profiles\$procProfile"
        $searchDir = $profileDir
        
        if ($SubDir) {
            $searchDir = Join-Path $profileDir $SubDir
        }
        
        if (Test-Path $searchDir) {
            $files = Get-ChildItem -Path $searchDir -Include *.md,*.yml,*.yaml -Recurse -File -ErrorAction SilentlyContinue
            
            foreach ($file in $files) {
                $relativePath = $file.FullName.Substring($profileDir.Length + 1) -replace '\\', '/'
                
                # Check if excluded
                $excluded = $false
                foreach ($pattern in $excludedPatterns) {
                    if ($pattern -and (Match-Pattern $relativePath $pattern)) {
                        $excluded = $true
                        break
                    }
                }
                
                if (-not $excluded -and -not $allFiles.ContainsKey($relativePath)) {
                    $allFiles[$relativePath] = $true
                }
            }
        }
    }
    
    return ($allFiles.Keys | Sort-Object)
}

function Match-Pattern {
    param(
        [string]$Path,
        [string]$Pattern
    )
    
    # Convert pattern to regex
    $regex = $Pattern -replace '\*\*', '.*'
    $regex = $regex -replace '\*', '[^/]*'
    $regex = "^$regex$"
    
    return $Path -match $regex
}

# -----------------------------------------------------------------------------
# Template Processing Functions
# -----------------------------------------------------------------------------

function Replace-PlaywrightTools {
    param([string]$Tools)
    
    $playwrightTools = "mcp__playwright__browser_close, mcp__playwright__browser_console_messages, mcp__playwright__browser_handle_dialog, mcp__playwright__browser_evaluate, mcp__playwright__browser_file_upload, mcp__playwright__browser_fill_form, mcp__playwright__browser_install, mcp__playwright__browser_press_key, mcp__playwright__browser_type, mcp__playwright__browser_navigate, mcp__playwright__browser_navigate_back, mcp__playwright__browser_network_requests, mcp__playwright__browser_take_screenshot, mcp__playwright__browser_snapshot, mcp__playwright__browser_click, mcp__playwright__browser_drag, mcp__playwright__browser_hover, mcp__playwright__browser_select_option, mcp__playwright__browser_tabs, mcp__playwright__browser_wait_for, mcp__ide__getDiagnostics, mcp__ide__executeCode, mcp__playwright__browser_resize"
    
    return $Tools -replace 'Playwright', $playwrightTools
}

function Process-Conditionals {
    param(
        [string]$Content,
        [string]$UseClaudeCodeSubagents = "true",
        [string]$StandardsAsClaudeCodeSkills = "true",
        [string]$CompiledSingleCommand = "false"
    )
    
    $lines = $Content -split "`r?`n"
    $result = @()
    $nestingLevel = 0
    $shouldInclude = $true
    $stack = New-Object System.Collections.Stack
    
    foreach ($line in $lines) {
        # Check for IF tags
        if ($line -match '\{\{IF\s+([a-z_]+)\}\}') {
            $flagName = $matches[1]
            
            # Evaluate condition
            $conditionMet = $false
            switch ($flagName) {
                "use_claude_code_subagents" {
                    if ($UseClaudeCodeSubagents -eq "true") { $conditionMet = $true }
                }
                "standards_as_claude_code_skills" {
                    if ($StandardsAsClaudeCodeSkills -eq "true") { $conditionMet = $true }
                }
                "compiled_single_command" {
                    if ($CompiledSingleCommand -eq "true") { $conditionMet = $true }
                }
                default {
                    Print-Warning "Unknown conditional flag: $flagName"
                }
            }
            
            # Push current shouldInclude onto stack
            $stack.Push($shouldInclude)
            
            # Update shouldInclude
            if ($shouldInclude -and $conditionMet) {
                $shouldInclude = $true
            }
            else {
                $shouldInclude = $false
            }
            
            $nestingLevel++
            continue
        }
        
        # Check for UNLESS tags
        if ($line -match '\{\{UNLESS\s+([a-z_]+)\}\}') {
            $flagName = $matches[1]
            
            # Evaluate condition (opposite of IF)
            $conditionMet = $false
            switch ($flagName) {
                "use_claude_code_subagents" {
                    if ($UseClaudeCodeSubagents -ne "true") { $conditionMet = $true }
                }
                "standards_as_claude_code_skills" {
                    if ($StandardsAsClaudeCodeSkills -ne "true") { $conditionMet = $true }
                }
                "compiled_single_command" {
                    if ($CompiledSingleCommand -ne "true") { $conditionMet = $true }
                }
                default {
                    Print-Warning "Unknown conditional flag: $flagName"
                }
            }
            
            # Push current shouldInclude onto stack
            $stack.Push($shouldInclude)
            
            # Update shouldInclude
            if ($shouldInclude -and $conditionMet) {
                $shouldInclude = $true
            }
            else {
                $shouldInclude = $false
            }
            
            $nestingLevel++
            continue
        }
        
        # Check for ENDIF tags
        if ($line -match '\{\{ENDIF\s+([a-z_]+)\}\}') {
            $nestingLevel--
            
            # Pop shouldInclude from stack
            if ($stack.Count -gt 0) {
                $shouldInclude = $stack.Pop()
            }
            else {
                $shouldInclude = $true
            }
            
            continue
        }
        
        # Check for ENDUNLESS tags
        if ($line -match '\{\{ENDUNLESS\s+([a-z_]+)\}\}') {
            $nestingLevel--
            
            # Pop shouldInclude from stack
            if ($stack.Count -gt 0) {
                $shouldInclude = $stack.Pop()
            }
            else {
                $shouldInclude = $true
            }
            
            continue
        }
        
        # Include line if shouldInclude is true
        if ($shouldInclude) {
            $result += $line
        }
    }
    
    # Check for unclosed conditionals
    if ($nestingLevel -ne 0) {
        Print-Warning "Unclosed conditional block detected (nesting level: $nestingLevel)"
    }
    
    return ($result -join "`n")
}

function Process-Workflows {
    param(
        [string]$Content,
        [string]$BaseDir,
        [string]$Profile,
        [string]$ProcessedFiles = ""
    )
    
    # Find all workflow references
    $workflowRefs = [regex]::Matches($Content, '\{\{workflows/([^}]+)\}\}') | ForEach-Object { $_.Value } | Select-Object -Unique
    
    foreach ($workflowRef in $workflowRefs) {
        if (-not $workflowRef) { continue }
        
        $workflowPath = $workflowRef -replace '\{\{workflows/', '' -replace '\}\}', ''
        
        # Avoid infinite recursion
        if ($ProcessedFiles -like "*$workflowPath*") {
            Print-Warning "Circular workflow reference detected: $workflowPath"
            continue
        }
        
        # Get workflow file
        $workflowFile = Get-ProfileFile $Profile "workflows\$workflowPath.md" $BaseDir
        
        if (Test-Path $workflowFile) {
            $workflowContent = Get-Content $workflowFile -Raw
            
            # Recursively process nested workflows
            $workflowContent = Process-Workflows $workflowContent $BaseDir $Profile "$ProcessedFiles $workflowPath"
            
            # Replace the workflow reference
            $Content = $Content -replace [regex]::Escape($workflowRef), $workflowContent
        }
        else {
            # Insert warning into content
            $warningMsg = "⚠️ This workflow file was not found in your Agent OS base installation at ~/agent-os/profiles/$Profile/workflows/$workflowPath.md"
            $Content = $Content -replace [regex]::Escape($workflowRef), "$workflowRef`n$warningMsg"
        }
    }
    
    return $Content
}

function Process-Standards {
    param(
        [string]$Content,
        [string]$BaseDir,
        [string]$Profile,
        [string[]]$StandardsPatterns
    )
    
    $standardsList = @()
    
    foreach ($pattern in $StandardsPatterns) {
        if (-not $pattern) { continue }
        
        $basePath = $pattern -replace '\*', ''
        
        if ($pattern -like '*`**') {
            # Wildcard pattern - find all files
            $searchDir = "standards\$basePath"
            $files = Get-ProfileFiles $Profile $BaseDir $searchDir
            
            foreach ($file in $files) {
                if ($file -like 'standards/*' -and $file -like '*.md') {
                    $standardsList += "@agent-os/$file"
                }
            }
        }
        else {
            # Specific file
            $filePath = "standards\$pattern.md"
            $fullFile = Get-ProfileFile $Profile $filePath $BaseDir
            if (Test-Path $fullFile) {
                $standardsList += "@agent-os/$filePath"
            }
        }
    }
    
    return ($standardsList | Sort-Object -Unique)
}

function Process-PhaseTags {
    param(
        [string]$Content,
        [string]$BaseDir,
        [string]$Profile,
        [string]$Mode = ""
    )
    
    # If no mode specified, return content unchanged
    if (-not $Mode) {
        return $Content
    }
    
    # Find all PHASE tags
    $phaseRefs = [regex]::Matches($Content, '\{\{PHASE [^}]+\}\}') | ForEach-Object { $_.Value } | Select-Object -Unique
    
    if (-not $phaseRefs) {
        return $Content
    }
    
    foreach ($phaseRef in $phaseRefs) {
        if (-not $phaseRef) { continue }
        
        if ($Mode -eq "embed") {
            # Extract phase label and file reference
            if ($phaseRef -match '\{\{PHASE ([^:]+):\s*@agent-os/commands/(.+?)\}\}') {
                $phaseLabel = $matches[1]
                $fileRef = $matches[2]
                $fileName = (Split-Path -Leaf $fileRef) -replace '\.md$', ''
                
                # Convert filename to title
                $title = $fileName -replace '^\d+-', '' -replace '-', ' '
                $title = (Get-Culture).TextInfo.ToTitleCase($title)
                
                # Get the actual file path
                $cmdName = Split-Path -Parent $fileRef
                $filename = Split-Path -Leaf $fileRef
                $sourceFile = Get-ProfileFile $Profile "commands\$cmdName\single-agent\$filename" $BaseDir
                
                if (Test-Path $sourceFile) {
                    $fileContent = Get-Content $sourceFile -Raw
                    
                    # Process the file content through the compilation pipeline
                    $fileContent = Process-Conditionals $fileContent $script:EffectiveUseClaudeCodeSubagents $script:EffectiveStandardsAsClaudeCodeSkills "true"
                    $fileContent = Process-Workflows $fileContent $BaseDir $Profile ""
                    
                    # Process standards replacements
                    $standardsRefs = [regex]::Matches($fileContent, '\{\{standards/([^}]+)\}\}') | ForEach-Object { $_.Value } | Select-Object -Unique
                    foreach ($standardsRef in $standardsRefs) {
                        if (-not $standardsRef) { continue }
                        
                        $standardsPattern = $standardsRef -replace '\{\{standards/', '' -replace '\}\}', ''
                        $standardsList = Process-Standards $fileContent $BaseDir $Profile @($standardsPattern)
                        $standardsText = $standardsList -join "`n"
                        $fileContent = $fileContent -replace [regex]::Escape($standardsRef), $standardsText
                    }
                    
                    # Create replacement text with H1 header
                    $replacement = "# $phaseLabel`: $title`n`n$fileContent"
                    
                    # Replace the tag
                    $Content = $Content -replace [regex]::Escape($phaseRef), $replacement
                }
                else {
                    Print-Verbose "Warning: File not found for PHASE tag: $fileRef"
                }
            }
        }
    }
    
    return $Content
}

function Compile-Agent {
    param(
        [string]$SourceFile,
        [string]$DestFile,
        [string]$BaseDir,
        [string]$Profile,
        [string]$RoleData = "",
        [string]$PhaseMode = ""
    )
    
    $content = Get-Content $SourceFile -Raw
    
    # Process role replacements if provided
    if ($RoleData) {
        $lines = $RoleData -split "`r?`n"
        $i = 0
        while ($i -lt $lines.Count) {
            $line = $lines[$i]
            if ($line -match '^<<<(.+)>>>$') {
                $key = $matches[1]
                $value = ""
                $i++
                
                # Read until <<<END>>>
                while ($i -lt $lines.Count -and $lines[$i] -ne "<<<END>>>") {
                    if ($value) {
                        $value += "`n" + $lines[$i]
                    }
                    else {
                        $value = $lines[$i]
                    }
                    $i++
                }
                
                if ($key) {
                    $content = $content -replace [regex]::Escape("{{$key}}"), $value
                }
            }
            $i++
        }
    }
    
    # Process conditional compilation
    $content = Process-Conditionals $content $script:EffectiveUseClaudeCodeSubagents $script:EffectiveStandardsAsClaudeCodeSkills "false"
    
    # Process workflow replacements
    $content = Process-Workflows $content $BaseDir $Profile ""
    
    # Process standards replacements
    $standardsRefs = [regex]::Matches($content, '\{\{standards/([^}]+)\}\}') | ForEach-Object { $_.Value } | Select-Object -Unique
    foreach ($standardsRef in $standardsRefs) {
        if (-not $standardsRef) { continue }
        
        $standardsPattern = $standardsRef -replace '\{\{standards/', '' -replace '\}\}', ''
        $standardsList = Process-Standards $content $BaseDir $Profile @($standardsPattern)
        $standardsText = $standardsList -join "`n"
        $content = $content -replace [regex]::Escape($standardsRef), $standardsText
    }
    
    # Process PHASE tag replacements
    $content = Process-PhaseTags $content $BaseDir $Profile $PhaseMode
    
    # Replace Playwright in tools
    if ($content -match '^tools:.*Playwright') {
        $toolsLine = ($content -split "`n") | Where-Object { $_ -match '^tools:' } | Select-Object -First 1
        if ($toolsLine) {
            $newToolsLine = Replace-PlaywrightTools $toolsLine
            $content = $content -replace [regex]::Escape($toolsLine), $newToolsLine
        }
    }
    
    if ($script:DryRun) {
        return $DestFile
    }
    else {
        $destDir = Split-Path -Parent $DestFile
        Ensure-Dir $destDir
        Set-Content -Path $DestFile -Value $content -NoNewline
        Print-Verbose "Compiled agent: $DestFile"
        return $DestFile
    }
}

function Compile-Command {
    param(
        [string]$SourceFile,
        [string]$DestFile,
        [string]$BaseDir,
        [string]$Profile,
        [string]$PhaseMode = ""
    )
    
    return Compile-Agent $SourceFile $DestFile $BaseDir $Profile "" $PhaseMode
}

# -----------------------------------------------------------------------------
# Version Functions
# -----------------------------------------------------------------------------

function Test-VersionCompatibility {
    param(
        [string]$BaseVersion,
        [string]$ProjectVersion
    )
    
    $baseMajor = ($BaseVersion -split '\.')[0]
    $projectMajor = ($ProjectVersion -split '\.')[0]
    
    return $baseMajor -eq $projectMajor
}

function Test-NeedsMigration {
    param([string]$ProjectVersion)
    
    if (-not $ProjectVersion) {
        return $true
    }
    
    $parts = $ProjectVersion -split '\.'
    $major = [int]$parts[0]
    $minor = [int]$parts[1]
    
    if ($major -lt 2) {
        return $true
    }
    elseif ($major -eq 2 -and $minor -lt 1) {
        return $true
    }
    
    return $false
}

# -----------------------------------------------------------------------------
# Installation Check Functions
# -----------------------------------------------------------------------------

function Test-AgentOsInstalled {
    param([string]$ProjectDir)
    
    $configFile = Join-Path $ProjectDir "agent-os\config.yml"
    return Test-Path $configFile
}

function Get-ProjectConfig {
    param(
        [string]$ProjectDir,
        [string]$Key
    )
    
    $configFile = Join-Path $ProjectDir "agent-os\config.yml"
    return Get-YamlValue $configFile $Key ""
}

# -----------------------------------------------------------------------------
# Validation Functions
# -----------------------------------------------------------------------------

function Test-BaseInstallation {
    if (-not (Test-Path $script:BaseDir)) {
        Print-Error "Agent OS base installation not found at $env:USERPROFILE\agent-os\"
        Write-Host ""
        Print-Status "Please run the base installation first:"
        Write-Host "  Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/buildermethods/agent-os/main/scripts/base-install.ps1' -OutFile base-install.ps1; .\base-install.ps1"
        Write-Host ""
        exit 1
    }
    
    $configFile = Join-Path $script:BaseDir "config.yml"
    if (-not (Test-Path $configFile)) {
        Print-Error "Base installation config.yml not found"
        exit 1
    }
    
    Print-Verbose "Base installation found at: $script:BaseDir"
}

function Test-NotBaseInstallation {
    $configFile = Join-Path $script:ProjectDir "agent-os\config.yml"
    if (Test-Path $configFile) {
        $baseInstall = Get-YamlValue $configFile "base_install" ""
        if ($baseInstall -eq "true") {
            Write-Host ""
            Print-Error "Cannot install Agent OS in base installation directory"
            Write-Host ""
            Write-Host "It appears you are in the location of your Agent OS base installation (your home directory)."
            Write-Host "To install Agent OS in a project, move to your project's root folder:"
            Write-Host ""
            Write-Host "  cd path\to\project"
            Write-Host ""
            Write-Host "And then run:"
            Write-Host ""
            Write-Host "  & `"$env:USERPROFILE\agent-os\scripts\project-install.ps1`""
            Write-Host ""
            exit 1
        }
    }
}

# -----------------------------------------------------------------------------
# Configuration Loading Helpers
# -----------------------------------------------------------------------------

function Load-BaseConfig {
    $configFile = Join-Path $script:BaseDir "config.yml"
    
    $script:BaseVersion = Get-YamlValue $configFile "version" "2.1.0"
    $script:BaseProfile = Get-YamlValue $configFile "profile" "default"
    $script:BaseClaudeCodeCommands = Get-YamlValue $configFile "claude_code_commands" "true"
    $script:BaseUseClaudeCodeSubagents = Get-YamlValue $configFile "use_claude_code_subagents" "true"
    $script:BaseAgentOsCommands = Get-YamlValue $configFile "agent_os_commands" "false"
    $script:BaseStandardsAsClaudeCodeSkills = Get-YamlValue $configFile "standards_as_claude_code_skills" "true"
    
    # Check for old config flags
    $script:MultiAgentMode = Get-YamlValue $configFile "multi_agent_mode" ""
    $script:SingleAgentMode = Get-YamlValue $configFile "single_agent_mode" ""
    $script:MultiAgentTool = Get-YamlValue $configFile "multi_agent_tool" ""
}

function Load-ProjectConfig {
    $configFile = Join-Path $script:ProjectDir "agent-os\config.yml"
    
    $script:ProjectVersion = Get-YamlValue $configFile "version" ""
    $script:ProjectProfile = Get-YamlValue $configFile "profile" ""
    $script:ProjectClaudeCodeCommands = Get-YamlValue $configFile "claude_code_commands" ""
    $script:ProjectUseClaudeCodeSubagents = Get-YamlValue $configFile "use_claude_code_subagents" ""
    $script:ProjectAgentOsCommands = Get-YamlValue $configFile "agent_os_commands" ""
    $script:ProjectStandardsAsClaudeCodeSkills = Get-YamlValue $configFile "standards_as_claude_code_skills" ""
    
    # Check for old config flags
    $script:MultiAgentMode = Get-YamlValue $configFile "multi_agent_mode" ""
    $script:SingleAgentMode = Get-YamlValue $configFile "single_agent_mode" ""
    $script:MultiAgentTool = Get-YamlValue $configFile "multi_agent_tool" ""
}

function Test-Config {
    param(
        [string]$ClaudeCodeCommands,
        [string]$UseClaudeCodeSubagents,
        [string]$AgentOsCommands,
        [string]$StandardsAsClaudeCodeSkills,
        [string]$Profile,
        [bool]$PrintWarnings = $true
    )
    
    # Validate at least one output is enabled
    if ($ClaudeCodeCommands -ne "true" -and $AgentOsCommands -ne "true") {
        Print-Error "At least one of 'claude_code_commands' or 'agent_os_commands' must be true"
        exit 1
    }
    
    # Validate subagents require Claude Code
    if ($UseClaudeCodeSubagents -eq "true" -and $ClaudeCodeCommands -ne "true") {
        if ($PrintWarnings) {
            Print-Warning "use_claude_code_subagents requires claude_code_commands to be true"
            Print-Warning "Ignoring subagent setting"
        }
    }
    
    # Validate standards as skills require Claude Code
    if ($StandardsAsClaudeCodeSkills -eq "true" -and $ClaudeCodeCommands -ne "true") {
        if ($PrintWarnings) {
            Print-Warning "standards_as_claude_code_skills requires claude_code_commands to be true"
            Print-Warning "Treating standards_as_claude_code_skills as false"
        }
        $script:EffectiveStandardsAsClaudeCodeSkills = "false"
    }
    
    # Validate profile exists
    $profilePath = Join-Path $script:BaseDir "profiles\$Profile"
    if (-not (Test-Path $profilePath)) {
        Print-Error "Profile not found: $Profile"
        exit 1
    }
}

function Write-ProjectConfig {
    param(
        [string]$Version,
        [string]$Profile,
        [string]$ClaudeCodeCommands,
        [string]$UseClaudeCodeSubagents,
        [string]$AgentOsCommands,
        [string]$StandardsAsClaudeCodeSkills
    )
    
    $dest = Join-Path $script:ProjectDir "agent-os\config.yml"
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    
    $configContent = @"
version: $Version
last_compiled: $timestamp

# ================================================
# Compiled with the following settings:
#
# To change these settings, run $env:USERPROFILE\agent-os\scripts\project-update.ps1 to re-compile your project with the new settings.
# ================================================
profile: $Profile
claude_code_commands: $ClaudeCodeCommands
use_claude_code_subagents: $UseClaudeCodeSubagents
agent_os_commands: $AgentOsCommands
standards_as_claude_code_skills: $StandardsAsClaudeCodeSkills
"@
    
    Write-FileWithDryRun $configContent $dest | Out-Null
}

# -----------------------------------------------------------------------------
# Claude Code Skills Functions
# -----------------------------------------------------------------------------

function ConvertTo-HumanName {
    param([string]$Filename)
    
    $acronyms = @("API", "CSS", "HTML", "SQL", "REST", "JSON", "XML", "HTTP", "HTTPS", "URL", "URI", "CLI", "GUI", "IDE", "SDK", "JWT")
    
    # Remove .md extension
    $name = $Filename -replace '\.md$', ''
    
    # Replace separators with spaces
    $name = $name -replace '[-_/]', ' '
    
    # Convert to lowercase
    $name = $name.ToLower()
    
    # Replace known acronyms with uppercase version
    foreach ($acronym in $acronyms) {
        $lowercase = $acronym.ToLower()
        $name = $name -replace "\b$lowercase\b", $acronym
    }
    
    return $name
}

function ConvertTo-HumanNameCapitalized {
    param([string]$Filename)
    
    $acronyms = @("API", "CSS", "HTML", "SQL", "REST", "JSON", "XML", "HTTP", "HTTPS", "URL", "URI", "CLI", "GUI", "IDE", "SDK", "JWT")
    
    # Remove .md extension
    $name = $Filename -replace '\.md$', ''
    
    # Replace separators with spaces
    $name = $name -replace '[-_/]', ' '
    
    # Capitalize first letter of each word
    $name = (Get-Culture).TextInfo.ToTitleCase($name.ToLower())
    
    # Replace known acronyms with uppercase version
    foreach ($acronym in $acronyms) {
        $name = $name -replace "(?i)\b$acronym\b", $acronym
    }
    
    return $name
}

function New-StandardSkill {
    param(
        [string]$StandardsFile,
        [string]$DestBase,
        [string]$BaseDir,
        [string]$Profile
    )
    
    # Convert path to skill name
    $skillName = $StandardsFile -replace '^standards[/\\]', '' -replace '\.md$', '' -replace '[/\\]', '-'
    
    # Get human-readable names
    $pathWithoutStandards = $StandardsFile -replace '^standards[/\\]', ''
    $humanName = ConvertTo-HumanName $pathWithoutStandards
    $humanNameCapitalized = ConvertTo-HumanNameCapitalized $pathWithoutStandards
    
    # Create skill directory
    $skillDir = Join-Path $DestBase ".claude\skills\$skillName"
    Ensure-Dir $skillDir
    
    # Get skill template
    $templateFile = Get-ProfileFile $Profile "claude-code-skill-template.md" $BaseDir
    if (-not (Test-Path $templateFile)) {
        Print-Error "Skill template not found: $templateFile"
        return
    }
    
    # Prepend agent-os/ to the standards file path
    $standardFilePathWithPrefix = "agent-os/$($StandardsFile -replace '\\', '/')"
    
    # Read and process template
    $skillContent = Get-Content $templateFile -Raw
    $skillContent = $skillContent -replace '\{\{standard_name_humanized\}\}', $humanName
    $skillContent = $skillContent -replace '\{\{standard_name_humanized_capitalized\}\}', $humanNameCapitalized
    $skillContent = $skillContent -replace '\{\{standard_file_path\}\}', $standardFilePathWithPrefix
    
    # Write SKILL.md
    $skillFile = Join-Path $skillDir "SKILL.md"
    if ($script:DryRun) {
        Write-Output $skillFile
    }
    else {
        Set-Content -Path $skillFile -Value $skillContent -NoNewline
        Print-Verbose "Created skill: $skillFile"
    }
}

function Install-ClaudeCodeSkills {
    # Only install skills if both flags are enabled
    if ($script:EffectiveStandardsAsClaudeCodeSkills -ne "true" -or $script:EffectiveClaudeCodeCommands -ne "true") {
        return
    }
    
    if (-not $script:DryRun) {
        Print-Status "Installing Claude Code Skills..."
    }
    
    $skillsCount = 0
    
    # Get all standards files
    $files = Get-ProfileFiles $script:EffectiveProfile $script:BaseDir "standards"
    foreach ($file in $files) {
        if ($file -like 'standards/*' -and $file -like '*.md') {
            New-StandardSkill $file $script:ProjectDir $script:BaseDir $script:EffectiveProfile
            
            $skillName = $file -replace '^standards[/\\]', '' -replace '\.md$', '' -replace '[/\\]', '-'
            $skillFile = Join-Path $script:ProjectDir ".claude\skills\$skillName\SKILL.md"
            if ($script:DryRun) {
                $script:InstalledFiles += $skillFile
            }
            $skillsCount++
        }
    }
    
    if (-not $script:DryRun) {
        if ($skillsCount -gt 0) {
            Write-Host "✓ Installed $skillsCount Claude Code Skills"
            Print-Color $script:Colors.Yellow "  👉 Be sure to run the /improve-skills command next using Claude Code"
        }
    }
}

function Install-ImproveSkillsCommand {
    # Only install if both Claude Code commands AND Skills are enabled
    if ($script:EffectiveStandardsAsClaudeCodeSkills -ne "true" -or $script:EffectiveClaudeCodeCommands -ne "true") {
        return
    }
    
    $targetDir = Join-Path $script:ProjectDir ".claude\commands\agent-os"
    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
    
    # Find the improve-skills command file
    $sourceFile = Get-ProfileFile $script:EffectiveProfile "commands\improve-skills\improve-skills.md" $script:BaseDir
    
    if (Test-Path $sourceFile) {
        $dest = Join-Path $targetDir "improve-skills.md"
        
        # Compile the command
        $compiled = Compile-Command $sourceFile $dest $script:BaseDir $script:EffectiveProfile
        
        if ($script:DryRun) {
            $script:InstalledFiles += $dest
        }
    }
}

# Export functions (PowerShell module pattern)
# Export-ModuleMember -Function *  # Only needed when used as a module, not when dot-sourced