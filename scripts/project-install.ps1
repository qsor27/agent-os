# =============================================================================
# Agent OS Project Installation Script
# Installs Agent OS into a project's codebase
# =============================================================================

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
$script:OverwriteStandards = $false
$script:OverwriteCommands = $false
$script:OverwriteAgents = $false
$script:InstalledFiles = @()

# -----------------------------------------------------------------------------
# Help Function
# -----------------------------------------------------------------------------

function Show-Help {
    $scriptName = Split-Path -Leaf $MyInvocation.ScriptName
    Write-Host @"
Usage: $scriptName [OPTIONS]

Install Agent OS into the current project directory.

Options:
    -Profile PROFILE                        Use specified profile (default: from config.yml)
    -ClaudeCodeCommands [BOOL]              Install Claude Code commands (default: from config.yml)
    -UseClaudeCodeSubagents [BOOL]          Use Claude Code subagents (default: from config.yml)
    -AgentOsCommands [BOOL]                 Install agent-os commands (default: from config.yml)
    -StandardsAsClaudeCodeSkills [BOOL]     Use Claude Code Skills for standards (default: from config.yml)
    -ReInstall                              Delete and reinstall Agent OS
    -OverwriteAll                           Overwrite all existing files during update
    -OverwriteStandards                     Overwrite existing standards during update
    -OverwriteCommands                      Overwrite existing commands during update
    -OverwriteAgents                        Overwrite existing agents during update
    -DryRun                                 Show what would be done without doing it
    -Verbose                                Show detailed output
    -Help                                   Show this help message

Note: Flags accept both hyphens and underscores (e.g., -UseClaudeCodeSubagents or -Use_Claude_Code_Subagents)

Examples:
    .\$scriptName
    .\$scriptName -Profile rails
    .\$scriptName -ClaudeCodeCommands true -UseClaudeCodeSubagents true
    .\$scriptName -AgentOsCommands true -DryRun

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
        return @{ Value = $NextValue; ShiftCount = 2 }
    }
    else {
        return @{ Value = "true"; ShiftCount = 1 }
    }
}

function Parse-Arguments {
    param([string[]]$Arguments)

    $i = 0
    while ($i -lt $Arguments.Length) {
        # Normalize flag by replacing underscores with hyphens
        $flag = $Arguments[$i] -replace '_', '-'

        switch -Regex ($flag) {
            '^(-Profile|--profile)$' {
                $script:Profile = $Arguments[$i + 1]
                $i += 2
                break
            }
            '^(-ClaudeCodeCommands|--claude-code-commands)$' {
                $nextVal = if ($i + 1 -lt $Arguments.Length) { $Arguments[$i + 1] } else { "" }
                $result = Parse-BoolFlag $script:ClaudeCodeCommands $nextVal
                $script:ClaudeCodeCommands = $result.Value
                $i += $result.ShiftCount
                break
            }
            '^(-UseClaudeCodeSubagents|--use-claude-code-subagents)$' {
                $nextVal = if ($i + 1 -lt $Arguments.Length) { $Arguments[$i + 1] } else { "" }
                $result = Parse-BoolFlag $script:UseClaudeCodeSubagents $nextVal
                $script:UseClaudeCodeSubagents = $result.Value
                $i += $result.ShiftCount
                break
            }
            '^(-AgentOsCommands|--agent-os-commands)$' {
                $nextVal = if ($i + 1 -lt $Arguments.Length) { $Arguments[$i + 1] } else { "" }
                $result = Parse-BoolFlag $script:AgentOsCommands $nextVal
                $script:AgentOsCommands = $result.Value
                $i += $result.ShiftCount
                break
            }
            '^(-StandardsAsClaudeCodeSkills|--standards-as-claude-code-skills)$' {
                $nextVal = if ($i + 1 -lt $Arguments.Length) { $Arguments[$i + 1] } else { "" }
                $result = Parse-BoolFlag $script:StandardsAsClaudeCodeSkills $nextVal
                $script:StandardsAsClaudeCodeSkills = $result.Value
                $i += $result.ShiftCount
                break
            }
            '^(-ReInstall|--re-install)$' {
                $script:ReInstall = $true
                $i++
                break
            }
            '^(-OverwriteAll|--overwrite-all)$' {
                $script:OverwriteAll = $true
                $i++
                break
            }
            '^(-OverwriteStandards|--overwrite-standards)$' {
                $script:OverwriteStandards = $true
                $i++
                break
            }
            '^(-OverwriteCommands|--overwrite-commands)$' {
                $script:OverwriteCommands = $true
                $i++
                break
            }
            '^(-OverwriteAgents|--overwrite-agents)$' {
                $script:OverwriteAgents = $true
                $i++
                break
            }
            '^(-DryRun|--dry-run)$' {
                $script:DryRun = $true
                $i++
                break
            }
            '^(-Verbose|--verbose)$' {
                $script:Verbose = $true
                $i++
                break
            }
            '^(-Help|-h|--help)$' {
                Show-Help
                break
            }
            default {
                Print-Error "Unknown option: $($Arguments[$i])"
                Show-Help
                break
            }
        }
    }
}

# -----------------------------------------------------------------------------
# Configuration Functions
# -----------------------------------------------------------------------------

function Load-Configuration {
    # Load base configuration using common function
    Load-BaseConfig

    # Set effective values (command line overrides base config)
    $script:EffectiveProfile = if ($script:Profile) { $script:Profile } else { $script:BaseProfile }
    $script:EffectiveClaudeCodeCommands = if ($script:ClaudeCodeCommands) { $script:ClaudeCodeCommands } else { $script:BaseClaudeCodeCommands }
    $script:EffectiveUseClaudeCodeSubagents = if ($script:UseClaudeCodeSubagents) { $script:UseClaudeCodeSubagents } else { $script:BaseUseClaudeCodeSubagents }
    $script:EffectiveAgentOsCommands = if ($script:AgentOsCommands) { $script:AgentOsCommands } else { $script:BaseAgentOsCommands }
    $script:EffectiveStandardsAsClaudeCodeSkills = if ($script:StandardsAsClaudeCodeSkills) { $script:StandardsAsClaudeCodeSkills } else { $script:BaseStandardsAsClaudeCodeSkills }
    $script:EffectiveVersion = $script:BaseVersion

    # Validate configuration using common function (may override EffectiveStandardsAsClaudeCodeSkills if dependency not met)
    Test-Config $script:EffectiveClaudeCodeCommands $script:EffectiveUseClaudeCodeSubagents $script:EffectiveAgentOsCommands $script:EffectiveStandardsAsClaudeCodeSkills $script:EffectiveProfile

    Print-Verbose "Configuration loaded:"
    Print-Verbose "  Profile: $script:EffectiveProfile"
    Print-Verbose "  Claude Code commands: $script:EffectiveClaudeCodeCommands"
    Print-Verbose "  Use Claude Code subagents: $script:EffectiveUseClaudeCodeSubagents"
    Print-Verbose "  Agent OS commands: $script:EffectiveAgentOsCommands"
    Print-Verbose "  Standards as Claude Code Skills: $script:EffectiveStandardsAsClaudeCodeSkills"
}

# -----------------------------------------------------------------------------
# Installation Functions
# -----------------------------------------------------------------------------

# Install standards files
function Install-Standards {
    if (-not $script:DryRun) {
        Print-Status "Installing standards"
    }

    $standardsCount = 0

    $files = Get-ProfileFiles $script:EffectiveProfile $script:BaseDir "standards"
    foreach ($file in $files) {
        if ($file -like 'standards/*') {
            $source = Get-ProfileFile $script:EffectiveProfile $file $script:BaseDir
            $dest = Join-Path $script:ProjectDir "agent-os\$file"

            if (Test-Path $source) {
                $installedFile = Copy-FileWithDryRun $source $dest
                if ($installedFile) {
                    $script:InstalledFiles += $installedFile
                    $standardsCount++
                }
            }
        }
    }

    if (-not $script:DryRun) {
        if ($standardsCount -gt 0) {
            Write-Host "$([char]0x2713) Installed $standardsCount standards in agent-os/standards"
        }
    }
}

# Install Claude Code commands with delegation (multi-agent files)
function Install-ClaudeCodeCommandsWithDelegation {
    if (-not $script:DryRun) {
        Print-Status "Installing Claude Code commands (with delegation to subagents)..."
    }

    $commandsCount = 0
    $targetDir = Join-Path $script:ProjectDir ".claude\commands\agent-os"

    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null

    $files = Get-ProfileFiles $script:EffectiveProfile $script:BaseDir "commands"
    foreach ($file in $files) {
        # Process multi-agent command files OR orchestrate-tasks special case
        if ($file -like 'commands/*/multi-agent/*' -or $file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
            $source = Get-ProfileFile $script:EffectiveProfile $file $script:BaseDir
            if (Test-Path $source) {
                # Extract command name from path (e.g., commands/create-spec/multi-agent/create-spec.md -> create-spec)
                $cmdName = $file -replace '^commands/', '' -replace '/.*', ''
                $dest = Join-Path $targetDir "$cmdName.md"

                # Compile with workflow and standards injection (includes conditional compilation)
                $compiled = Compile-Command $source $dest $script:BaseDir $script:EffectiveProfile
                if ($script:DryRun) {
                    $script:InstalledFiles += $dest
                }
                $commandsCount++
            }
        }
    }

    if (-not $script:DryRun) {
        if ($commandsCount -gt 0) {
            Write-Host "$([char]0x2713) Installed $commandsCount Claude Code commands (with delegation)"
        }
    }
}

# Install Claude Code commands without delegation (single-agent files with injection)
function Install-ClaudeCodeCommandsWithoutDelegation {
    if (-not $script:DryRun) {
        Print-Status "Installing Claude Code commands (without delegation)..."
    }

    $commandsCount = 0

    $files = Get-ProfileFiles $script:EffectiveProfile $script:BaseDir "commands"
    foreach ($file in $files) {
        # Process single-agent command files OR orchestrate-tasks special case
        if ($file -like 'commands/*/single-agent/*' -or $file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
            $source = Get-ProfileFile $script:EffectiveProfile $file $script:BaseDir
            if (Test-Path $source) {
                # Handle orchestrate-tasks specially (flat destination)
                if ($file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
                    $dest = Join-Path $script:ProjectDir ".claude\commands\agent-os\orchestrate-tasks.md"
                    # Compile without PHASE embedding for orchestrate-tasks
                    $compiled = Compile-Command $source $dest $script:BaseDir $script:EffectiveProfile ""
                    if ($script:DryRun) {
                        $script:InstalledFiles += $dest
                    }
                    $commandsCount++
                }
                else {
                    # Only install non-numbered files (e.g., plan-product.md, not 1-product-concept.md)
                    $filename = Split-Path -Leaf $file
                    if ($filename -notmatch '^\d+-.*\.md$') {
                        # Extract command name (e.g., commands/plan-product/single-agent/plan-product.md -> plan-product.md)
                        $cmdName = ($file -replace '^commands/', '' -replace '/single-agent/.*', '')
                        $dest = Join-Path $script:ProjectDir ".claude\commands\agent-os\$cmdName.md"

                        # Compile with PHASE embedding (mode="embed")
                        $compiled = Compile-Command $source $dest $script:BaseDir $script:EffectiveProfile "embed"
                        if ($script:DryRun) {
                            $script:InstalledFiles += $dest
                        }
                        $commandsCount++
                    }
                }
            }
        }
    }

    if (-not $script:DryRun) {
        if ($commandsCount -gt 0) {
            Write-Host "$([char]0x2713) Installed $commandsCount Claude Code commands (without delegation)"
        }
    }
}

# Install Claude Code static agents
function Install-ClaudeCodeAgents {
    if (-not $script:DryRun) {
        Print-Status "Installing Claude Code agents..."
    }

    $agentsCount = 0
    $targetDir = Join-Path $script:ProjectDir ".claude\agents\agent-os"

    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null

    $files = Get-ProfileFiles $script:EffectiveProfile $script:BaseDir "agents"
    foreach ($file in $files) {
        # Include all agent files (flatten structure - no subfolders in output)
        if ($file -like 'agents/*.md' -and $file -notlike 'agents/templates/*') {
            $source = Get-ProfileFile $script:EffectiveProfile $file $script:BaseDir
            if (Test-Path $source) {
                # Get just the filename (flatten directory structure)
                $filename = Split-Path -Leaf $file
                $dest = Join-Path $targetDir $filename

                # Compile with workflow and standards injection
                $compiled = Compile-Agent $source $dest $script:BaseDir $script:EffectiveProfile "" ""
                if ($script:DryRun) {
                    $script:InstalledFiles += $dest
                }
                $agentsCount++
            }
        }
    }

    if (-not $script:DryRun) {
        if ($agentsCount -gt 0) {
            Write-Host "$([char]0x2713) Installed $agentsCount Claude Code agents"
        }
    }
}

# Install agent-os commands (single-agent files with injection)
function Install-AgentOsCommands {
    if (-not $script:DryRun) {
        Print-Status "Installing agent-os commands..."
    }

    $commandsCount = 0

    $files = Get-ProfileFiles $script:EffectiveProfile $script:BaseDir "commands"
    foreach ($file in $files) {
        # Process single-agent command files OR orchestrate-tasks special case
        if ($file -like 'commands/*/single-agent/*' -or $file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
            $source = Get-ProfileFile $script:EffectiveProfile $file $script:BaseDir
            if (Test-Path $source) {
                # Handle orchestrate-tasks specially (preserve folder structure)
                if ($file -eq 'commands/orchestrate-tasks/orchestrate-tasks.md') {
                    $dest = Join-Path $script:ProjectDir "agent-os\commands\orchestrate-tasks\orchestrate-tasks.md"
                }
                else {
                    # Extract command name and preserve numbering
                    $cmdPath = $file -replace '^commands/', '' -replace '/single-agent/', '/'
                    $dest = Join-Path $script:ProjectDir "agent-os\commands\$cmdPath"
                }

                # Compile with workflow and standards injection and PHASE embedding
                $compiled = Compile-Command $source $dest $script:BaseDir $script:EffectiveProfile "embed"
                if ($script:DryRun) {
                    $script:InstalledFiles += $dest
                }
                $commandsCount++
            }
        }
    }

    if (-not $script:DryRun) {
        if ($commandsCount -gt 0) {
            Write-Host "$([char]0x2713) Installed $commandsCount agent-os commands"
        }
    }
}

# Create agent-os folder structure
function Create-AgentOsFolder {
    if (-not $script:DryRun) {
        Print-Status "Installing agent-os folder"
    }

    # Create the main agent-os folder
    Ensure-Dir (Join-Path $script:ProjectDir "agent-os")

    # Create the configuration file
    $configFile = Write-ProjectConfig $script:EffectiveVersion $script:EffectiveProfile `
        $script:EffectiveClaudeCodeCommands $script:EffectiveUseClaudeCodeSubagents `
        $script:EffectiveAgentOsCommands $script:EffectiveStandardsAsClaudeCodeSkills
    if ($script:DryRun -and $configFile) {
        $script:InstalledFiles += $configFile
    }

    if (-not $script:DryRun) {
        Write-Host "$([char]0x2713) Created agent-os folder"
        Write-Host "$([char]0x2713) Created agent-os project configuration"
    }
}

# Perform fresh installation
function Invoke-Installation {
    # Show dry run warning at the top if applicable
    if ($script:DryRun) {
        Print-Warning "DRY RUN - No files will be actually created"
        Write-Host ""
    }

    # Display configuration at the top
    Write-Host ""
    Print-Status "Configuration:"
    Write-Host "  Profile: " -NoNewline
    Print-Color $script:Colors.Yellow $script:EffectiveProfile
    Write-Host "  Claude Code commands: " -NoNewline
    Print-Color $script:Colors.Yellow $script:EffectiveClaudeCodeCommands
    Write-Host "  Use Claude Code subagents: " -NoNewline
    Print-Color $script:Colors.Yellow $script:EffectiveUseClaudeCodeSubagents
    Write-Host "  Standards as Claude Code Skills: " -NoNewline
    Print-Color $script:Colors.Yellow $script:EffectiveStandardsAsClaudeCodeSkills
    Write-Host "  Agent OS commands: " -NoNewline
    Print-Color $script:Colors.Yellow $script:EffectiveAgentOsCommands
    Write-Host ""

    # In dry run mode, just collect files silently
    if ($script:DryRun) {
        # Collect files without output
        Create-AgentOsFolder
        Install-Standards

        # Install Claude Code files if enabled
        if ($script:EffectiveClaudeCodeCommands -eq "true") {
            if ($script:EffectiveUseClaudeCodeSubagents -eq "true") {
                Install-ClaudeCodeCommandsWithDelegation
                Install-ClaudeCodeAgents
            }
            else {
                Install-ClaudeCodeCommandsWithoutDelegation
            }
            Install-ClaudeCodeSkills
            Install-ImproveSkillsCommand
        }

        # Install agent-os commands if enabled
        if ($script:EffectiveAgentOsCommands -eq "true") {
            Install-AgentOsCommands
        }

        Write-Host ""
        Print-Status "The following files would be created:"
        foreach ($file in $script:InstalledFiles) {
            # Make paths relative to project root
            $relativePath = $file -replace [regex]::Escape($script:ProjectDir + '\'), ''
            Write-Host "  - $relativePath"
        }
    }
    else {
        # Normal installation with output
        Create-AgentOsFolder
        Write-Host ""

        Install-Standards
        Write-Host ""

        # Install Claude Code files if enabled
        if ($script:EffectiveClaudeCodeCommands -eq "true") {
            if ($script:EffectiveUseClaudeCodeSubagents -eq "true") {
                Install-ClaudeCodeCommandsWithDelegation
                Write-Host ""
                Install-ClaudeCodeAgents
                Write-Host ""
            }
            else {
                Install-ClaudeCodeCommandsWithoutDelegation
                Write-Host ""
            }
            Install-ClaudeCodeSkills
            Install-ImproveSkillsCommand
            Write-Host ""
        }

        # Install agent-os commands if enabled
        if ($script:EffectiveAgentOsCommands -eq "true") {
            Install-AgentOsCommands
            Write-Host ""
        }
    }

    if ($script:DryRun) {
        Write-Host ""
        $response = Read-Host "Proceed with actual installation? (y/n)"
        if ($response -match '^[Yy]$') {
            $script:DryRun = $false
            $script:InstalledFiles = @()
            Invoke-Installation
        }
    }
    else {
        Print-Success "Agent OS has been successfully installed in your project!"
        Write-Host ""
        Print-Color $script:Colors.Green "Visit the docs for guides on how to use Agent OS: https://buildermethods.com/agent-os"
        Write-Host ""
    }
}

# Handle re-installation
function Invoke-Reinstallation {
    Print-Section "Re-installation"

    Print-Warning "This will DELETE your current agent-os/ folder and reinstall from scratch."
    Write-Host ""

    # Check for Claude Code files
    $agentsPath = Join-Path $script:ProjectDir ".claude\agents\agent-os"
    $commandsPath = Join-Path $script:ProjectDir ".claude\commands\agent-os"

    if ((Test-Path $agentsPath) -or (Test-Path $commandsPath)) {
        Print-Warning "This will also DELETE:"
        if (Test-Path $agentsPath) {
            Write-Host "  - .claude/agents/agent-os/"
        }
        if (Test-Path $commandsPath) {
            Write-Host "  - .claude/commands/agent-os/"
        }
        Write-Host ""
    }

    $response = Read-Host "Are you sure you want to proceed? (y/n)"
    if ($response -notmatch '^[Yy]$') {
        Print-Status "Re-installation cancelled"
        exit 0
    }

    if (-not $script:DryRun) {
        Print-Status "Removing existing installation..."

        $agentOsPath = Join-Path $script:ProjectDir "agent-os"
        if (Test-Path $agentOsPath) {
            Remove-Item $agentOsPath -Recurse -Force
        }
        if (Test-Path $agentsPath) {
            Remove-Item $agentsPath -Recurse -Force
        }
        if (Test-Path $commandsPath) {
            Remove-Item $commandsPath -Recurse -Force
        }

        Write-Host "$([char]0x2713) Existing installation removed"
        Write-Host ""
    }

    Invoke-Installation
}

# -----------------------------------------------------------------------------
# Main Execution
# -----------------------------------------------------------------------------

function Main {
    param([string[]]$Arguments)

    Print-Section "Agent OS Project Installation"

    # Parse command line arguments
    Parse-Arguments $Arguments

    # Check if we're trying to install in the base installation directory
    Test-NotBaseInstallation

    # Validate base installation using common function
    Test-BaseInstallation

    # Load configuration
    Load-Configuration

    # Check if Agent OS is already installed
    if (Test-AgentOsInstalled $script:ProjectDir) {
        if ($script:ReInstall) {
            Invoke-Reinstallation
        }
        else {
            # Delegate to update script
            Print-Status "Agent OS is already installed. Running update..."
            $updateScript = Join-Path $script:BaseDir "scripts\project-update.ps1"
            & $updateScript @Arguments
            exit
        }
    }
    else {
        # Fresh installation
        Invoke-Installation
    }
}

# Run main function
Main $args
