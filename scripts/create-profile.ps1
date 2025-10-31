# =============================================================================
# Agent OS Create Profile Script (PowerShell)
# Creates a new profile for Agent OS
# =============================================================================

$ErrorActionPreference = "Stop"

# Get the directory where this script is located
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BaseDir = Join-Path $env:USERPROFILE "agent-os"
$script:ProfilesDir = Join-Path $script:BaseDir "profiles"

# Source common functions
. (Join-Path $ScriptDir "common-functions.ps1")

# -----------------------------------------------------------------------------
# Default Values
# -----------------------------------------------------------------------------

$script:ProfileName = ""
$script:InheritFrom = ""
$script:CopyFrom = ""
$script:DryRun = $false
$script:Verbose = $false

# -----------------------------------------------------------------------------
# Validation Functions
# -----------------------------------------------------------------------------

function Test-Installation {
    # Check base installation
    Test-BaseInstallation

    if (-not (Test-Path $script:ProfilesDir)) {
        Print-Error "Profiles directory not found at $script:ProfilesDir"
        exit 1
    }
}

# -----------------------------------------------------------------------------
# Profile Functions
# -----------------------------------------------------------------------------

function Get-AvailableProfiles {
    $profiles = @()

    if (Test-Path $script:ProfilesDir) {
        $dirs = Get-ChildItem -Path $script:ProfilesDir -Directory
        foreach ($dir in $dirs) {
            $profiles += $dir.Name
        }
    }

    return $profiles
}

# -----------------------------------------------------------------------------
# Profile Name Input
# -----------------------------------------------------------------------------

function Get-ProfileName {
    $valid = $false

    while (-not $valid) {
        Write-Host ""
        Write-Host ""
        Write-Host ""
        Print-Status "Enter a name for the new profile:"
        Write-Host "Example names: 'rails', 'python', 'react', 'wordpress'"
        Write-Host ""

        $profileInput = Read-Host "Profile name"

        # Normalize the name
        $script:ProfileName = Normalize-Name $profileInput

        if (-not $script:ProfileName) {
            Print-Error "Profile name cannot be empty"
            continue
        }

        # Check if profile already exists
        $profilePath = Join-Path $script:ProfilesDir $script:ProfileName
        if (Test-Path $profilePath) {
            Print-Error "Profile '$script:ProfileName' already exists"
            Write-Host "Please choose a different name"
            continue
        }

        $valid = $true
        Print-Success "Profile name set to: $script:ProfileName"
    }
}

# -----------------------------------------------------------------------------
# Inheritance Selection
# -----------------------------------------------------------------------------

function Select-Inheritance {
    $profiles = Get-AvailableProfiles

    if ($profiles.Count -eq 0) {
        Print-Warning "No existing profiles found to inherit from"
        $script:InheritFrom = ""
        return
    }

    Write-Host ""
    Write-Host ""
    Write-Host ""

    if ($profiles.Count -eq 1) {
        # Only one profile exists
        Print-Status "Should this profile inherit from the '$($profiles[0])' profile?"
        Write-Host ""
        $inheritChoice = Read-Host "Inherit from '$($profiles[0])'? (y/n)"

        if ($inheritChoice -eq "y" -or $inheritChoice -eq "Y") {
            $script:InheritFrom = $profiles[0]
            Print-Success "Profile will inherit from: $script:InheritFrom"
        }
        else {
            $script:InheritFrom = ""
            Print-Status "Profile will not inherit from any profile"
        }
    }
    else {
        # Multiple profiles exist
        Print-Status "Select a profile to inherit from:"
        Write-Host ""
        Write-Host "  1) Don't inherit from any profile"

        $index = 2
        foreach ($profile in $profiles) {
            Write-Host "  $index) $profile"
            $index++
        }

        Write-Host ""
        $selection = Read-Host "Enter selection (1-$($profiles.Count + 1))"

        if ($selection -eq "1") {
            $script:InheritFrom = ""
            Print-Status "Profile will not inherit from any profile"
        }
        elseif ([int]$selection -ge 2 -and [int]$selection -le ($profiles.Count + 1)) {
            $script:InheritFrom = $profiles[[int]$selection - 2]
            Print-Success "Profile will inherit from: $script:InheritFrom"
        }
        else {
            Print-Error "Invalid selection"
            exit 1
        }
    }
}

# -----------------------------------------------------------------------------
# Copy Selection
# -----------------------------------------------------------------------------

function Select-CopySource {
    # Only ask about copying if not inheriting
    if ($script:InheritFrom) {
        $script:CopyFrom = ""
        return
    }

    $profiles = Get-AvailableProfiles

    if ($profiles.Count -eq 0) {
        Print-Warning "No existing profiles found to copy from"
        $script:CopyFrom = ""
        return
    }

    Write-Host ""
    Write-Host ""
    Write-Host ""

    if ($profiles.Count -eq 1) {
        # Only one profile exists
        Print-Status "Do you want to copy the contents from the '$($profiles[0])' profile?"
        Write-Host ""
        $copyChoice = Read-Host "Copy from '$($profiles[0])'? (y/n)"

        if ($copyChoice -eq "y" -or $copyChoice -eq "Y") {
            $script:CopyFrom = $profiles[0]
            Print-Success "Will copy contents from: $script:CopyFrom"
        }
        else {
            $script:CopyFrom = ""
            Print-Status "Will create empty profile structure"
        }
    }
    else {
        # Multiple profiles exist
        Print-Status "Select a profile to copy from:"
        Write-Host ""
        Write-Host "  1) Don't copy from any profile"

        $index = 2
        foreach ($profile in $profiles) {
            Write-Host "  $index) $profile"
            $index++
        }

        Write-Host ""
        $selection = Read-Host "Enter selection (1-$($profiles.Count + 1))"

        if ($selection -eq "1") {
            $script:CopyFrom = ""
            Print-Status "Will create empty profile structure"
        }
        elseif ([int]$selection -ge 2 -and [int]$selection -le ($profiles.Count + 1)) {
            $script:CopyFrom = $profiles[[int]$selection - 2]
            Print-Success "Will copy contents from: $script:CopyFrom"
        }
        else {
            Print-Error "Invalid selection"
            exit 1
        }
    }
}

# -----------------------------------------------------------------------------
# Profile Creation
# -----------------------------------------------------------------------------

function New-ProfileStructure {
    $profilePath = Join-Path $script:ProfilesDir $script:ProfileName

    Print-Status "Creating profile structure..."

    if ($script:CopyFrom) {
        # Copy from existing profile
        Print-Status "Copying from profile: $script:CopyFrom"
        $sourcePath = Join-Path $script:ProfilesDir $script:CopyFrom
        Copy-Item -Path $sourcePath -Destination $profilePath -Recurse -Force

        # Update profile-config.yml
        $configContent = @"
inherits_from: false

# Profile configuration for $script:ProfileName
# Copied from: $script:CopyFrom
"@
        Set-Content -Path (Join-Path $profilePath "profile-config.yml") -Value $configContent

        Print-Success "Profile copied and configured"
    }
    else {
        # Create new structure
        New-Item -ItemType Directory -Path $profilePath -Force | Out-Null

        # Create standard directories
        New-Item -ItemType Directory -Path (Join-Path $profilePath "standards") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $profilePath "workflows\implementation") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $profilePath "workflows\planning") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $profilePath "workflows\specification") -Force | Out-Null

        # Create profile-config.yml
        if ($script:InheritFrom) {
            $configContent = @"
inherits_from: $script:InheritFrom

# Uncomment and modify to exclude specific inherited files:
# exclude_inherited_files:
#   - standards/backend/api/*
#   - standards/backend/database/migrations.md
#   - workflows/implementation/specific-workflow.md
"@
        }
        else {
            $configContent = @"
inherits_from: false

# Profile configuration for $script:ProfileName
"@
        }

        Set-Content -Path (Join-Path $profilePath "profile-config.yml") -Value $configContent

        Print-Success "Profile structure created"
    }
}

# -----------------------------------------------------------------------------
# Main Execution
# -----------------------------------------------------------------------------

function Main {
    Clear-Host
    Write-Host ""
    Print-Color $script:Colors.Blue "=== Agent OS - Create Profile Utility ==="
    Write-Host ""

    # Validate installation
    Test-Installation

    # Get profile name
    Get-ProfileName

    # Select inheritance
    Select-Inheritance

    # Select copy source (if not inheriting)
    Select-CopySource

    # Create the profile
    New-ProfileStructure

    # Success message
    Write-Host ""
    Print-Color $script:Colors.Green "========================================"
    Write-Host ""
    Print-Success "Profile '$script:ProfileName' has been successfully created!"
    Write-Host ""
    Print-Status "Location: $(Join-Path $script:ProfilesDir $script:ProfileName)"

    if ($script:InheritFrom) {
        Write-Host ""
        Print-Status "This profile inherits from: $script:InheritFrom"
    }
    elseif ($script:CopyFrom) {
        Write-Host ""
        Print-Status "This profile was copied from: $script:CopyFrom"
    }

    Write-Host ""
    Print-Status "Next steps:"
    Write-Host "  1. Customize standards, workflows, and configurations in your profile"
    Write-Host "  2. Install Agent OS in a project using this profile with: & `"$env:USERPROFILE\agent-os\scripts\project-install.ps1`" -Profile $script:ProfileName"
    Write-Host ""
    Print-Color $script:Colors.Green "Visit the docs on customizing your profile: https://buildermethods.com/agent-os/profiles"
    Write-Host ""
    Print-Color $script:Colors.Green "========================================"
    Write-Host ""
}

# Run main function
Main
