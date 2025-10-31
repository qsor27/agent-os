# =============================================================================
# Agent OS Project Update Script (PowerShell)
# Updates Agent OS installation in a project
# =============================================================================

# Exit on error
$ErrorActionPreference = "Stop"

# Get the directory where this script is located
$script:ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BaseDir = Join-Path $env:USERPROFILE "agent-os"
$script:ProjectDir = Get-Location

# Source common functions
. (Join-Path $script:ScriptDir "common-functions.ps1")

# -----------------------------------------------------------------------------
# Default Values
# -----------------------------------------------------------------------------

$script:DryRun = $false
$script:Verbose = $false
$script:Profile = ""
$script:ClaudeCodeCommands = ""
$script:UseClaudeCodeSubagents = ""
$script:AgentOsCommands = ""
$script:StandardsAsClaudeCodeSkills = ""
$script:ReInstall = $false
$script:OverwriteAll = $false
$script:OverwriteAgents = $false
$script:OverwriteCommands = $false
$script:OverwriteStandards = $false
$script:SkippedFiles = @()
$script:UpdatedFiles = @()
$script:NewFiles = @()

# -----------------------------------------------------------------------------
# Help Function
# -----------------------------------------------------------------------------

function Show-Help {
    Write-Host @"
Usage: $($MyInvocation.MyCommand.Name) [OPTIONS]

Update Agent OS installation in the current project directory.

Options:
    -Profile PROFILE                           Use specified profile (default: from project config)
    -ClaudeCodeCommands [BOOL]                 Install Claude Code commands (true/false)
    -UseClaudeCodeSubagents [BOOL]             Use Claude Code subagents with delegation (true/false)
    -AgentOsCommands [BOOL]                    Install agent-os commands for other tools (true/false)
    -StandardsAsClaudeCodeSkills [BOOL]        Use Claude Code Skills for standards (true/false)
    -ReInstall                                 Delete and reinstall Agent OS
    -OverwriteAll                              Overwrite all existing files
    -OverwriteAgents                           Overwrite existing agent files
    -OverwriteCommands                         Overwrite existing command files
    -OverwriteStandards                        Overwrite existing standards files
    -DryRun                                    Show what would be done without doing it
    -Verbose                                   Show detailed output
    -Help                                      Show this help message

Note: Flags accept both hyphens and underscores (e.g., -UseClaudeCodeSubagents or -Use_Claude_Code_Subagents)

Examples:
    .\project-update.ps1
    .\project-update.ps1 -OverwriteAgents
    .\project-update.ps1 -ClaudeCodeCommands true -UseClaudeCodeSubagents true
    .\project-update.ps1 -DryRun -Verbose

"@
    exit 0
}

# -----------------------------------------------------------------------------
# Parse Command Line Arguments
# -----------------------------------------------------------------------------

function Parse-BoolFlag {
    param(
        [string]$CurrentValue,
        [string]$NextValue
    )

    if ($NextValue -eq "true" -or $NextValue -eq "false") {
        return @($NextValue, 2)
    }
    else {
        return @("true", 1)
    }
}

function Parse-Arguments {
    param([string[]]$Args)

    $i = 0
    while ($i -lt $Args.Count) {
        # Normalize flag by replacing underscores with hyphens
        $flag = $Args[$i] -replace '_', '-'

        switch -Regex ($flag) {
            '^-+Profile$' {
                $script:Profile = $Args[$i + 1]
                $i += 2
                break
            }
            '^-+ClaudeCodeCommands$' {
                $nextValue = if ($i + 1 -lt $Args.Count) { $Args[$i + 1] } else { "" }
                $result = Parse-BoolFlag $script:ClaudeCodeCommands $nextValue
                $script:ClaudeCodeCommands = $result[0]
                $i += $result[1]
                break
            }
            '^-+UseClaudeCodeSubagents$' {
                $nextValue = if ($i + 1 -lt $Args.Count) { $Args[$i + 1] } else { "" }
                $result = Parse-BoolFlag $script:UseClaudeCodeSubagents $nextValue
                $script:UseClaudeCodeSubagents = $result[0]
                $i += $result[1]
                break
            }
            '^-+AgentOsCommands$' {
                $nextValue = if ($i + 1 -lt $Args.Count) { $Args[$i + 1] } else { "" }
                $result = Parse-BoolFlag $script:AgentOsCommands $nextValue
                $script:AgentOsCommands = $result[0]
                $i += $result[1]
                break
            }
            '^-+StandardsAsClaudeCodeSkills$' {
                $nextValue = if ($i + 1 -lt $Args.Count) { $Args[$i + 1] } else { "" }
                $result = Parse-BoolFlag $script:StandardsAsClaudeCodeSkills $nextValue
                $script:StandardsAsClaudeCodeSkills = $result[0]
                $i += $result[1]
                break
            }
            '^-+ReInstall$' {
                $script:ReInstall = $true
                $i++
                break
            }
            '^-+OverwriteAll$' {
                $script:OverwriteAll = $true
                $i++
                break
            }
            '^-+OverwriteAgents$' {
                $script:OverwriteAgents = $true
                $i++
                break
            }
            '^-+OverwriteCommands$' {
                $script:OverwriteCommands = $true
                $i++
                break
            }
            '^-+OverwriteStandards$' {
                $script:OverwriteStandards = $true
                $i++
                break
            }
            '^-+DryRun$' {
                $script:DryRun = $true
                $i++
                break
            }
            '^-+Verbose$' {
                $script:Verbose = $true
                $i++
                break
            }
            '^-+H(elp)?$' {
                Show-Help
                break
            }
            default {
                Print-Error "Unknown option: $($Args[$i])"
                Show-Help
            }
        }
    }
}

# -----------------------------------------------------------------------------
# Validation Functions
# -----------------------------------------------------------------------------

function Test-Installations {
    # Check base installation using common function
    Test-BaseInstallation

    # Check project installation
    $configPath = Join-Path $script:ProjectDir "agent-os\config.yml"
    if (-not (Test-Path $configPath)) {
        Print-Error "Agent OS not installed in this project"
        Write-Host ""
        Print-Status "Please run project-install.ps1 first"
        exit 1
    }

    Print-Verbose "Project installation found at: $script:ProjectDir\agent-os"
}

# -----------------------------------------------------------------------------
# Configuration Functions
# -----------------------------------------------------------------------------

function Load-Configurations {
    # Load base and project configurations using common functions
    Load-BaseConfig
    Load-ProjectConfig

    # Set effective values
    # For update, base config is the "incoming" config (what we're updating TO)
    # Command line flags override base config
    $script:EffectiveProfile = if ($script:Profile) { $script:Profile } else { $script:BaseProfile }
    $script:EffectiveClaudeCodeCommands = if ($script:ClaudeCodeCommands) { $script:ClaudeCodeCommands } else { $script:BaseClaudeCodeCommands }
    $script:EffectiveUseClaudeCodeSubagents = if ($script:UseClaudeCodeSubagents) { $script:UseClaudeCodeSubagents } else { $script:BaseUseClaudeCodeSubagents }
    $script:EffectiveAgentOsCommands = if ($script:AgentOsCommands) { $script:AgentOsCommands } else { $script:BaseAgentOsCommands }
    $script:EffectiveStandardsAsClaudeCodeSkills = if ($script:StandardsAsClaudeCodeSkills) { $script:StandardsAsClaudeCodeSkills } else { $script:BaseStandardsAsClaudeCodeSkills }
    $script:EffectiveVersion = $script:BaseVersion

    # Validate config but suppress warnings (will show after user confirms update)
    Test-Config $script:EffectiveClaudeCodeCommands $script:EffectiveUseClaudeCodeSubagents $script:EffectiveAgentOsCommands $script:EffectiveStandardsAsClaudeCodeSkills $script:EffectiveProfile $false

    Print-Verbose "Base configuration:"
    Print-Verbose "  Version: $script:BaseVersion"
    Print-Verbose "  Profile: $script:BaseProfile"
    Print-Verbose "  Claude Code commands: $script:BaseClaudeCodeCommands"
    Print-Verbose "  Use Claude Code subagents: $script:BaseUseClaudeCodeSubagents"
    Print-Verbose "  Agent OS commands: $script:BaseAgentOsCommands"
    Print-Verbose "  Standards as Claude Code Skills: $script:BaseStandardsAsClaudeCodeSkills"

    Print-Verbose "Project configuration:"
    Print-Verbose "  Version: $script:ProjectVersion"
    Print-Verbose "  Profile: $script:ProjectProfile"
    Print-Verbose "  Claude Code commands: $script:ProjectClaudeCodeCommands"
    Print-Verbose "  Use Claude Code subagents: $script:ProjectUseClaudeCodeSubagents"
    Print-Verbose "  Agent OS commands: $script:ProjectAgentOsCommands"
    Print-Verbose "  Standards as Claude Code Skills: $script:ProjectStandardsAsClaudeCodeSkills"

    Print-Verbose "Effective configuration:"
    Print-Verbose "  Profile: $script:EffectiveProfile"
    Print-Verbose "  Claude Code commands: $script:EffectiveClaudeCodeCommands"
    Print-Verbose "  Use Claude Code subagents: $script:EffectiveUseClaudeCodeSubagents"
    Print-Verbose "  Agent OS commands: $script:EffectiveAgentOsCommands"
    Print-Verbose "  Standards as Claude Code Skills: $script:EffectiveStandardsAsClaudeCodeSkills"
}

# -----------------------------------------------------------------------------
# Update Functions
# -----------------------------------------------------------------------------

# Update standards files
function Update-Standards {
    Print-Status "Updating standards"

    $standardsUpdated = 0
    $standardsSkipped = 0
    $standardsNew = 0

    $files = Get-ProfileFiles $script:ProjectProfile $script:BaseDir "standards"
    foreach ($file in $files) {
        if ($file -like 'standards/*') {
            $source = Get-ProfileFile $script:ProjectProfile $file $script:BaseDir
            $dest = Join-Path $script:ProjectDir "agent-os\$file"

            if (Test-Path $source) {
                if (Should-SkipFile $dest $script:OverwriteAll $script:OverwriteStandards "standard") {
                    $script:SkippedFiles += $dest
                    $standardsSkipped++
                    Print-Verbose "Skipped: $dest"
                }
                else {
                    if (Test-Path $dest) {
                        $script:UpdatedFiles += $dest
                        $standardsUpdated++
                        Print-Verbose "Updated: $dest"
                    }
                    else {
                        $script:NewFiles += $dest
                        $standardsNew++
                        Print-Verbose "New file: $dest"
                    }
                    if (-not $script:DryRun) {
                        Copy-FileWithDryRun $source $dest | Out-Null
                    }
                }
            }
        }
    }

    if (-not $script:DryRun) {
        if ($standardsNew -gt 0) {
            Write-Host "✓ Added $standardsNew standards in agent-os/standards"
        }
        if ($standardsUpdated -gt 0) {
            Write-Host "✓ Updated $standardsUpdated standards in agent-os/standards"
        }
        if ($standardsSkipped -gt 0) {
            Print-Color $script:Colors.Yellow "$standardsSkipped files in agent-os/standards were not updated and overwritten. To update and overwrite these, re-run with -OverwriteStandards flag."
        }
    }
}

# Update single-agent commands
function Update-SingleAgentCommands {
    Print-Status "Updating single-agent commands..."
    $commandsUpdated = 0
    $commandsSkipped = 0
    $commandsNew = 0

    $files = Get-ProfileFiles $script:ProjectProfile $script:BaseDir "commands"
    foreach ($file in $files) {
        # Process single-agent command files OR orchestrate-tasks special case
        if ($file -like 'commands/*/single-agent/*' -or $file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
            $source = Get-ProfileFile $script:ProjectProfile $file $script:BaseDir
            if (Test-Path $source) {
                # Handle orchestrate-tasks specially (preserve folder structure)
                if ($file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
                    $dest = Join-Path $script:ProjectDir "agent-os\commands\orchestrate-tasks\orchestrate-tasks.md"
                }
                else {
                    # Strip the single-agent/ subfolder for agent-os/commands structure
                    $destFile = $file -replace '[\\/]single-agent', ''
                    $dest = Join-Path $script:ProjectDir "agent-os\$destFile"
                }

                if (Should-SkipFile $dest $script:OverwriteAll $script:OverwriteCommands "command") {
                    $script:SkippedFiles += $dest
                    $commandsSkipped++
                    Print-Verbose "Skipped: $dest"
                }
                else {
                    if (Test-Path $dest) {
                        $script:UpdatedFiles += $dest
                        $commandsUpdated++
                        Print-Verbose "Updated: $dest"
                    }
                    else {
                        $script:NewFiles += $dest
                        $commandsNew++
                        Print-Verbose "New file: $dest"
                    }
                    if (-not $script:DryRun) {
                        # Compile with PHASE embedding (mode="embed")
                        Compile-Command $source $dest $script:BaseDir $script:ProjectProfile "embed" | Out-Null
                    }
                }
            }
        }
    }

    if (-not $script:DryRun) {
        if ($commandsNew -gt 0) {
            Write-Host "✓ Added $commandsNew single-agent commands"
        }
        if ($commandsUpdated -gt 0) {
            Write-Host "✓ Updated $commandsUpdated single-agent commands"
        }
        if ($commandsSkipped -gt 0) {
            Print-Color $script:Colors.Yellow "$commandsSkipped commands were not updated and overwritten. To update and overwrite these, re-run with -OverwriteCommands flag."
        }
    }
}

# Update Claude Code agents and commands
function Update-ClaudeCodeFiles {
    Print-Status "Updating Claude Code tools"

    $commandsUpdated = 0
    $commandsSkipped = 0
    $commandsNew = 0
    $agentsUpdated = 0
    $agentsSkipped = 0
    $agentsNew = 0

    # Update commands in .claude/commands/agent-os/
    # Determine which command mode to use based on subagents setting
    if ($script:ProjectUseClaudeCodeSubagents -eq "true") {
        # Process multi-agent command files
        $files = Get-ProfileFiles $script:ProjectProfile $script:BaseDir "commands"
        foreach ($file in $files) {
            if ($file -like 'commands/*/multi-agent/*' -or $file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
                $source = Get-ProfileFile $script:ProjectProfile $file $script:BaseDir
                if (Test-Path $source) {
                    # Extract command name
                    if ($file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
                        $commandName = "orchestrate-tasks"
                    }
                    else {
                        $commandName = ($file -replace 'commands[\\/]', '' -replace '[\\/]multi-agent.*', '')
                    }
                    $dest = Join-Path $script:ProjectDir ".claude\commands\agent-os\$commandName.md"

                    if (Should-SkipFile $dest $script:OverwriteAll $script:OverwriteCommands "command") {
                        $script:SkippedFiles += $dest
                        $commandsSkipped++
                        Print-Verbose "Skipped: $dest"
                    }
                    else {
                        if (Test-Path $dest) {
                            $script:UpdatedFiles += $dest
                            $commandsUpdated++
                            Print-Verbose "Updated: $dest"
                        }
                        else {
                            $script:NewFiles += $dest
                            $commandsNew++
                            Print-Verbose "New file: $dest"
                        }
                        if (-not $script:DryRun) {
                            # Compile with workflow and standards injection (includes conditional compilation)
                            Compile-Command $source $dest $script:BaseDir $script:ProjectProfile "" | Out-Null
                        }
                    }
                }
            }
        }
    }
    else {
        # Process single-agent command files (only non-numbered files, with PHASE embedding)
        $files = Get-ProfileFiles $script:ProjectProfile $script:BaseDir "commands"
        foreach ($file in $files) {
            if ($file -like 'commands/*/single-agent/*' -or $file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
                $source = Get-ProfileFile $script:ProjectProfile $file $script:BaseDir
                if (Test-Path $source) {
                    # Handle orchestrate-tasks specially
                    if ($file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
                        $dest = Join-Path $script:ProjectDir ".claude\commands\agent-os\orchestrate-tasks.md"

                        if (Should-SkipFile $dest $script:OverwriteAll $script:OverwriteCommands "command") {
                            $script:SkippedFiles += $dest
                            $commandsSkipped++
                            Print-Verbose "Skipped: $dest"
                        }
                        else {
                            if (Test-Path $dest) {
                                $script:UpdatedFiles += $dest
                                $commandsUpdated++
                                Print-Verbose "Updated: $dest"
                            }
                            else {
                                $script:NewFiles += $dest
                                $commandsNew++
                                Print-Verbose "New file: $dest"
                            }
                            if (-not $script:DryRun) {
                                Compile-Command $source $dest $script:BaseDir $script:ProjectProfile "" | Out-Null
                            }
                        }
                    }
                    else {
                        # Only process non-numbered files
                        $filename = Split-Path -Leaf $file
                        if (-not ($filename -match '^\d+-.*\.md$')) {
                            $cmdName = ($file -replace 'commands[\\/]([^\\/]*)[\\/]single-agent[\\/].*', '$1')
                            $dest = Join-Path $script:ProjectDir ".claude\commands\agent-os\$cmdName.md"

                            if (Should-SkipFile $dest $script:OverwriteAll $script:OverwriteCommands "command") {
                                $script:SkippedFiles += $dest
                                $commandsSkipped++
                                Print-Verbose "Skipped: $dest"
                            }
                            else {
                                if (Test-Path $dest) {
                                    $script:UpdatedFiles += $dest
                                    $commandsUpdated++
                                    Print-Verbose "Updated: $dest"
                                }
                                else {
                                    $script:NewFiles += $dest
                                    $commandsNew++
                                    Print-Verbose "New file: $dest"
                                }
                                if (-not $script:DryRun) {
                                    # Compile with PHASE embedding (mode="embed")
                                    Compile-Command $source $dest $script:BaseDir $script:ProjectProfile "embed" | Out-Null
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    # Update static agents
    $files = Get-ProfileFiles $script:ProjectProfile $script:BaseDir "agents"
    foreach ($file in $files) {
        if ($file -like 'agents/*.md' -and $file -notlike 'agents/templates/*') {
            $source = Get-ProfileFile $script:ProjectProfile $file $script:BaseDir
            if (Test-Path $source) {
                $agentName = [System.IO.Path]::GetFileNameWithoutExtension($file)
                $dest = Join-Path $script:ProjectDir ".claude\agents\agent-os\$agentName.md"

                if (Should-SkipFile $dest $script:OverwriteAll $script:OverwriteAgents "agent") {
                    $script:SkippedFiles += $dest
                    Print-Verbose "Skipped: $dest"
                }
                else {
                    if (Test-Path $dest) {
                        $script:UpdatedFiles += $dest
                        Print-Verbose "Updated: $dest"
                    }
                    else {
                        $script:NewFiles += $dest
                        Print-Verbose "New file: $dest"
                    }
                    if (-not $script:DryRun) {
                        Compile-Agent $source $dest $script:BaseDir $script:ProjectProfile "" | Out-Null
                    }
                }
            }
        }
    }

    # Update specification agents
    $files = Get-ProfileFiles $script:ProjectProfile $script:BaseDir "agents/specification"
    foreach ($file in $files) {
        if ($file -like 'agents/specification/*.md') {
            $source = Get-ProfileFile $script:ProjectProfile $file $script:BaseDir
            if (Test-Path $source) {
                $agentName = [System.IO.Path]::GetFileNameWithoutExtension($file)
                $dest = Join-Path $script:ProjectDir ".claude\agents\agent-os\$agentName.md"

                if (Should-SkipFile $dest $script:OverwriteAll $script:OverwriteAgents "agent") {
                    $script:SkippedFiles += $dest
                    Print-Verbose "Skipped: $dest"
                }
                else {
                    if (Test-Path $dest) {
                        $script:UpdatedFiles += $dest
                        Print-Verbose "Updated: $dest"
                    }
                    else {
                        $script:NewFiles += $dest
                        Print-Verbose "New file: $dest"
                    }
                    if (-not $script:DryRun) {
                        Compile-Agent $source $dest $script:BaseDir $script:ProjectProfile "" | Out-Null
                    }
                }
            }
        }
    }

    if (-not $script:DryRun) {
        # Count commands separately
        $commandPattern = ".claude\commands\agent-os"
        $commandsActualUpdated = 0
        $commandsActualSkipped = 0
        $commandsActualNew = 0

        foreach ($file in $script:UpdatedFiles) {
            if ($file -like "*$commandPattern*") { $commandsActualUpdated++ }
        }

        foreach ($file in $script:NewFiles) {
            if ($file -like "*$commandPattern*") { $commandsActualNew++ }
        }

        foreach ($file in $script:SkippedFiles) {
            if ($file -like "*$commandPattern*") { $commandsActualSkipped++ }
        }

        if ($commandsActualNew -gt 0) {
            Write-Host "✓ Added $commandsActualNew Claude Code commands"
        }
        if ($commandsActualUpdated -gt 0) {
            Write-Host "✓ Updated $commandsActualUpdated Claude Code commands"
        }
        if ($commandsActualSkipped -gt 0) {
            Print-Color $script:Colors.Yellow "$commandsActualSkipped commands were not updated and overwritten. To update and overwrite these, re-run with -OverwriteCommands flag."
        }

        # Count agent files by checking SKIPPED_FILES, UPDATED_FILES, NEW_FILES
        $agentPattern = ".claude\agents\agent-os"
        $agentsUpdated = 0
        $agentsSkipped = 0
        $agentsNew = 0

        foreach ($file in $script:UpdatedFiles) {
            if ($file -like "*$agentPattern*") { $agentsUpdated++ }
        }

        foreach ($file in $script:NewFiles) {
            if ($file -like "*$agentPattern*") { $agentsNew++ }
        }

        foreach ($file in $script:SkippedFiles) {
            if ($file -like "*$agentPattern*") { $agentsSkipped++ }
        }

        if ($agentsNew -gt 0) {
            Write-Host "✓ Added $agentsNew Claude Code agents"
        }
        if ($agentsUpdated -gt 0) {
            Write-Host "✓ Updated $agentsUpdated Claude Code agents"
        }
        if ($agentsSkipped -gt 0) {
            Print-Color $script:Colors.Yellow "$agentsSkipped agents were not updated and overwritten. To update and overwrite these, re-run with -OverwriteAgents flag."
        }
    }
}

# Update agent-os folder and configuration
function Update-AgentOsFolder {
    Print-Status "Updating agent-os folder"

    # Update the configuration file
    Write-ProjectConfig $script:EffectiveVersion $script:ProjectProfile `
        $script:ProjectClaudeCodeCommands $script:ProjectUseClaudeCodeSubagents `
        $script:ProjectAgentOsCommands $script:ProjectStandardsAsClaudeCodeSkills

    if (-not $script:DryRun) {
        Write-Host "✓ Updated agent-os folder"
        Write-Host "✓ Updated agent-os project configuration"
    }
}

# Perform update
function Invoke-Update {
    # Display configuration at the top
    Write-Host ""
    Print-Status "Configuration:"
    Write-Host "  Profile: " -NoNewline
    Print-Color $script:Colors.Yellow $script:ProjectProfile
    Write-Host "  Claude Code commands: " -NoNewline
    Print-Color $script:Colors.Yellow $script:ProjectClaudeCodeCommands
    Write-Host "  Use Claude Code subagents: " -NoNewline
    Print-Color $script:Colors.Yellow $script:ProjectUseClaudeCodeSubagents
    Write-Host "  Standards as Claude Code Skills: " -NoNewline
    Print-Color $script:Colors.Yellow $script:ProjectStandardsAsClaudeCodeSkills
    Write-Host "  Agent OS commands: " -NoNewline
    Print-Color $script:Colors.Yellow $script:ProjectAgentOsCommands
    Write-Host ""

    # Update agent-os folder and configuration
    Update-AgentOsFolder
    Write-Host ""

    # Update components based on enabled flags
    Update-Standards
    Write-Host ""

    # Update Claude Code files if enabled
    if ($script:ProjectClaudeCodeCommands -eq "true") {
        if ($script:ProjectUseClaudeCodeSubagents -eq "true") {
            Update-ClaudeCodeFiles
            Write-Host ""
        }
        else {
            # Update commands without delegation
            Update-ClaudeCodeFiles
            Write-Host ""
        }
        # Install/update Claude Code Skills (uses install function since directory was cleaned)
        Install-ClaudeCodeSkills
        Install-ImproveSkillsCommand
        Write-Host ""
    }

    # Update agent-os commands if enabled
    if ($script:ProjectAgentOsCommands -eq "true") {
        Update-SingleAgentCommands
        Write-Host ""
    }

    if ($script:DryRun) {
        Print-Warning "DRY RUN - No files were actually modified"
        Write-Host ""

        if ($script:NewFiles.Count -gt 0) {
            Print-Status "New files that would be added:"
            foreach ($file in $script:NewFiles) {
                Write-Host "  + $file"
            }
            Write-Host ""
        }

        if ($script:UpdatedFiles.Count -gt 0) {
            Print-Status "Files that would be updated:"
            foreach ($file in $script:UpdatedFiles) {
                Write-Host "  ~ $file"
            }
            Write-Host ""
        }

        if ($script:SkippedFiles.Count -gt 0) {
            Print-Status "Files that would be skipped:"
            foreach ($file in $script:SkippedFiles) {
                Write-Host "  - $file"
            }
            Write-Host ""
        }

        $response = Read-Host "Proceed with actual update? (y/n)"
        if ($response -match '^[Yy]$') {
            $script:DryRun = $false
            $script:SkippedFiles = @()
            $script:UpdatedFiles = @()
            $script:NewFiles = @()
            Invoke-Update
        }
    }
    else {
        Print-Success "Agent OS has been successfully updated!"
        Write-Host ""
        Print-Color $script:Colors.Green "Visit the docs for guides on how to use Agent OS: https://buildermethods.com/agent-os"
        Write-Host ""
    }
}

# -----------------------------------------------------------------------------
# Migration Functions for v2.1.0
# -----------------------------------------------------------------------------

# Prompt user for update/migration - unified for all scenarios
function Get-UpdateConfirmation {
    param(
        [string]$CurrentVersion,
        [bool]$HasVersionDiff,
        [bool]$HasConfigDiff
    )

    $targetVersion = $script:BaseVersion

    # Determine if there are differences
    if ($HasVersionDiff -or $HasConfigDiff) {
        Write-Host ""
        Print-Color $script:Colors.Purple "=== Version/Configuration Update Required ==="
        Write-Host ""
        if ($script:DryRun) {
            Print-Warning "Dry run simulation"
        }
        Write-Host ""
        Print-Status "Your project's Agent OS version and/or configuration is different than the version you're trying to install."
    }
    else {
        Write-Host ""
        Print-Color $script:Colors.Purple "=== Confirm Update ==="
        Write-Host ""
        if ($script:DryRun) {
            Print-Warning "Dry run simulation"
        }
        Write-Host ""
        if ($script:DryRun) {
            Print-Status "Confirm you'd like to proceed with a DRY RUN update simulation."
        }
        else {
            Print-Status "Confirm you'd like to proceed with an update."
        }
    }
    Write-Host ""

    # Display current project config
    Print-Status "Current project's Agent OS:"
    if ($CurrentVersion) {
        Write-Host "  Version: $CurrentVersion"
    }
    else {
        Write-Host "  Version: (not specified)"
    }

    # Show old config values if they exist
    if ($script:MultiAgentMode -or $script:SingleAgentMode -or $script:MultiAgentTool) {
        Write-Host "  Config format: Legacy (multi_agent_mode, single_agent_mode, multi_agent_tool)"
    }
    elseif ($script:ProjectClaudeCodeCommands) {
        Write-Host "  Profile: $($script:ProjectProfile ? $script:ProjectProfile : 'default')"
        Write-Host "  Claude Code commands: $($script:ProjectClaudeCodeCommands ? $script:ProjectClaudeCodeCommands : 'false')"
        Write-Host "  Use Claude Code subagents: $($script:ProjectUseClaudeCodeSubagents ? $script:ProjectUseClaudeCodeSubagents : 'false')"
        Write-Host "  Agent OS commands: $($script:ProjectAgentOsCommands ? $script:ProjectAgentOsCommands : 'false')"
        Write-Host "  Standards as Claude Code Skills: $($script:ProjectStandardsAsClaudeCodeSkills ? $script:ProjectStandardsAsClaudeCodeSkills : 'false')"
    }
    else {
        Write-Host "  Config: Unable to read current configuration"
    }
    Write-Host ""

    # Display incoming config
    Print-Status "Incoming Agent OS:"
    Write-Host "  Version: $targetVersion"
    Write-Host "  Profile: $script:EffectiveProfile"
    Write-Host "  Claude Code commands: $script:EffectiveClaudeCodeCommands"
    Write-Host "  Use Claude Code subagents: $script:EffectiveUseClaudeCodeSubagents"
    Write-Host "  Agent OS commands: $script:EffectiveAgentOsCommands"
    Write-Host "  Standards as Claude Code Skills: $script:EffectiveStandardsAsClaudeCodeSkills"
    Write-Host ""

    # Show what will happen
    if ($script:DryRun) {
        Print-Status "Here's what WOULD happen if this were a real update (but it's a DRY RUN):"
    }
    else {
        Print-Status "Here's what will happen if you proceed:"
    }
    Write-Host ""
    Print-Color $script:Colors.Green "✔ These will remain intact:"
    Write-Host ""
    Write-Host "  - agent-os/specs/*"
    Write-Host "  - agent-os/product/*"
    Write-Host ""
    if ($script:DryRun) {
        Print-Color $script:Colors.Yellow "⚠️  These WOULD BE deleted and re-installed to match the new version and configurations if this were a real update (but it's a DRY RUN):"
    }
    else {
        Print-Color $script:Colors.Yellow "⚠️  These will be deleted and re-installed to match the new version and configurations:"
    }
    Write-Host ""
    Write-Host "  - agent-os/config.yml"
    Write-Host "  - agent-os/standards/"
    if ($script:EffectiveAgentOsCommands -eq "true" -or (Test-Path (Join-Path $script:ProjectDir "agent-os\commands"))) {
        Write-Host "  - agent-os/commands/"
    }
    if ($script:EffectiveUseClaudeCodeSubagents -eq "true" -or (Test-Path (Join-Path $script:ProjectDir ".claude\agents\agent-os"))) {
        Write-Host "  - .claude/agents/agent-os/"
    }
    if ($script:EffectiveClaudeCodeCommands -eq "true" -or (Test-Path (Join-Path $script:ProjectDir ".claude\commands\agent-os"))) {
        Write-Host "  - .claude/commands/agent-os/"
    }
    if ($script:EffectiveStandardsAsClaudeCodeSkills -eq "true" -or (Test-Path (Join-Path $script:ProjectDir ".claude\skills"))) {
        Write-Host "  - .claude/skills/ (Agent OS skills)"
    }
    Write-Host ""

    $response = Read-Host "Do you want to proceed? (y/n)"
    return $response -match '^[Yy]$'
}

# Perform cleanup before update - delete everything except specs/ and product/
function Invoke-UpdateCleanup {
    if ($script:DryRun) {
        Print-Warning "Dry run: Would prepare for update..."
        Write-Host ""
    }
    else {
        Print-Status "Preparing for update..."
        Write-Host ""
    }

    # Delete agent-os/standards/ (will be reinstalled)
    $standardsPath = Join-Path $script:ProjectDir "agent-os\standards"
    if (Test-Path $standardsPath) {
        Print-Status "Removing agent-os/standards/"
        if (-not $script:DryRun) {
            Remove-Item -Path $standardsPath -Recurse -Force
        }
    }

    # Delete agent-os/commands/ if exists
    $commandsPath = Join-Path $script:ProjectDir "agent-os\commands"
    if (Test-Path $commandsPath) {
        Print-Status "Removing agent-os/commands/"
        if (-not $script:DryRun) {
            Remove-Item -Path $commandsPath -Recurse -Force
        }
    }

    # Delete .claude/agents/agent-os/ if exists
    $agentsPath = Join-Path $script:ProjectDir ".claude\agents\agent-os"
    if (Test-Path $agentsPath) {
        Print-Status "Removing .claude/agents/agent-os/"
        if (-not $script:DryRun) {
            Remove-Item -Path $agentsPath -Recurse -Force
        }
    }

    # Delete .claude/commands/agent-os/ if exists
    $claudeCommandsPath = Join-Path $script:ProjectDir ".claude\commands\agent-os"
    if (Test-Path $claudeCommandsPath) {
        Print-Status "Removing .claude/commands/agent-os/"
        if (-not $script:DryRun) {
            Remove-Item -Path $claudeCommandsPath -Recurse -Force
        }
    }

    # Delete old .claude/skills/agent-os/ if exists (legacy location)
    $legacySkillsPath = Join-Path $script:ProjectDir ".claude\skills\agent-os"
    if (Test-Path $legacySkillsPath) {
        Print-Status "Removing legacy .claude/skills/agent-os/"
        if (-not $script:DryRun) {
            Remove-Item -Path $legacySkillsPath -Recurse -Force
        }
    }

    # Delete individual Agent OS skills (new location: .claude/skills/[skill-name]/)
    # Find all skills that match standards files from the profile
    $skillsBasePath = Join-Path $script:ProjectDir ".claude\skills"
    if (Test-Path $skillsBasePath) {
        $files = Get-ProfileFiles $script:ProjectProfile $script:BaseDir "standards"
        foreach ($file in $files) {
            if ($file -like 'standards/*' -and $file -like '*.md') {
                $skillName = ($file -replace '^standards[\\/]', '' -replace '\.md$', '' -replace '[\\/]', '-')
                $skillPath = Join-Path $skillsBasePath $skillName
                if (Test-Path $skillPath) {
                    Print-Status "Removing .claude/skills/$skillName/"
                    if (-not $script:DryRun) {
                        Remove-Item -Path $skillPath -Recurse -Force
                    }
                }
            }
        }
    }

    # Delete agent-os/roles/ if exists (legacy)
    $rolesPath = Join-Path $script:ProjectDir "agent-os\roles"
    if (Test-Path $rolesPath) {
        Print-Status "Removing legacy agent-os/roles/"
        if (-not $script:DryRun) {
            Remove-Item -Path $rolesPath -Recurse -Force
        }
    }

    Write-Host ""
    if ($script:DryRun) {
        Print-Success "Dry run: Cleanup would be complete!"
    }
    else {
        Print-Success "Cleanup complete!"
    }
    Write-Host ""
    Print-Status "Proceeding with update..."
    Write-Host ""
}

# -----------------------------------------------------------------------------
# Main Execution
# -----------------------------------------------------------------------------

function Main {
    param([string[]]$Args)

    # Parse command line arguments
    Parse-Arguments $Args

    # Check if we're trying to update in the base installation directory
    Test-NotBaseInstallation

    # Validate installations
    Test-Installations

    # Load configurations
    Load-Configurations

    # Check for version differences
    $hasVersionDiff = $false
    if ($script:ProjectVersion -ne $script:BaseVersion -or (Test-NeedsMigration $script:ProjectVersion)) {
        $hasVersionDiff = $true
    }

    # Check for config differences
    $hasConfigDiff = $false
    if ($script:ProjectProfile -ne $script:EffectiveProfile -or
        $script:ProjectClaudeCodeCommands -ne $script:EffectiveClaudeCodeCommands -or
        $script:ProjectUseClaudeCodeSubagents -ne $script:EffectiveUseClaudeCodeSubagents -or
        $script:ProjectAgentOsCommands -ne $script:EffectiveAgentOsCommands -or
        $script:ProjectStandardsAsClaudeCodeSkills -ne $script:EffectiveStandardsAsClaudeCodeSkills) {
        $hasConfigDiff = $true
    }

    # Always prompt for confirmation (whether there are differences or not)
    if (Get-UpdateConfirmation $script:ProjectVersion $hasVersionDiff $hasConfigDiff) {
        # User confirmed - show any config validation warnings
        Write-Host ""
        Test-Config $script:EffectiveClaudeCodeCommands $script:EffectiveUseClaudeCodeSubagents $script:EffectiveAgentOsCommands $script:EffectiveStandardsAsClaudeCodeSkills $script:EffectiveProfile $true
        Write-Host ""

        # Perform cleanup and update
        Invoke-UpdateCleanup

        # Set PROJECT_* variables to match EFFECTIVE_* for Invoke-Update to use
        $script:ProjectProfile = $script:EffectiveProfile
        $script:ProjectClaudeCodeCommands = $script:EffectiveClaudeCodeCommands
        $script:ProjectUseClaudeCodeSubagents = $script:EffectiveUseClaudeCodeSubagents
        $script:ProjectAgentOsCommands = $script:EffectiveAgentOsCommands
        $script:ProjectStandardsAsClaudeCodeSkills = $script:EffectiveStandardsAsClaudeCodeSkills

        # Proceed with update
        Invoke-Update
        exit 0
    }
    else {
        Print-Status "Update cancelled by user"
        exit 0
    }
}

# Run main function
Main $args
