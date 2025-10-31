# =============================================================================
# Agent OS Base Installation Script
# Installs Agent OS from GitHub repository to $env:USERPROFILE\agent-os
# =============================================================================

param(
    [switch]$Verbose,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

# Repository configuration
$script:RepoUrl = 'https://github.com/qsor27/agent-os'

# Installation paths
$script:BaseDir = Join-Path $env:USERPROFILE 'agent-os'
$script:TempDir = Join-Path $env:TEMP "agent-os-install-$(Get-Random)"
$script:CommonFunctionsTemp = Join-Path $script:TempDir 'common-functions.ps1'

# Global flags
$script:Verbose = $Verbose
$script:DryRun = $false

# -----------------------------------------------------------------------------
# Bootstrap Functions (before common-functions.ps1 is available)
# -----------------------------------------------------------------------------

# Bootstrap colors
$script:Blue = 'Cyan'
$script:Red = 'Red'
$script:Yellow = 'Yellow'
$script:Green = 'Green'

# Bootstrap print functions
function Bootstrap-Print {
    param([string]$Message)
    Write-Host $Message -ForegroundColor $script:Blue
}

function Bootstrap-Error {
    param([string]$Message)
    Write-Host "$([char]0x2717) $Message" -ForegroundColor $script:Red
}

# Download common-functions.ps1 first
function Download-CommonFunctions {
    # First try to use local copy if running from scripts directory
    $scriptDir = $PSScriptRoot
    if (-not $scriptDir) {
        $scriptDir = Split-Path -Parent $MyInvocation.PSCommandPath
    }
    $localCommonFunctions = Join-Path $scriptDir 'common-functions.ps1'

    if (Test-Path $localCommonFunctions) {
        try {
            # Dot-source at script scope
            $script:CommonFunctionsPath = $localCommonFunctions
            return $true
        }
        catch {
            Bootstrap-Error "Failed to find local common-functions.ps1: $_"
        }
    }

    # Fall back to downloading from repository
    $functionsUrl = "$script:RepoUrl/raw/main/scripts/common-functions.ps1"

    try {
        New-Item -ItemType Directory -Path $script:TempDir -Force | Out-Null
        Invoke-WebRequest -Uri $functionsUrl -OutFile $script:CommonFunctionsTemp -UseBasicParsing
        $script:CommonFunctionsPath = $script:CommonFunctionsTemp
        return $true
    }
    catch {
        Bootstrap-Error "Failed to download common-functions.ps1: $_"
        return $false
    }
}

# -----------------------------------------------------------------------------
# Initialize common functions
# -----------------------------------------------------------------------------

Bootstrap-Print 'Initializing...'
if (-not (Download-CommonFunctions)) {
    exit 1
}

# Dot-source the common functions at script scope
. $script:CommonFunctionsPath

# Clean up temp directory on exit
$script:CleanupRegistered = $false
function Register-Cleanup {
    if (-not $script:CleanupRegistered) {
        $script:CleanupRegistered = $true
        Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action {
            if (Test-Path $script:TempDir) {
                Remove-Item -Path $script:TempDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        } | Out-Null
    }
}
Register-Cleanup

# -----------------------------------------------------------------------------
# Version Functions
# -----------------------------------------------------------------------------

function Get-LatestVersion {
    $configUrl = "$script:RepoUrl/raw/windows-powershell-support/config.yml"
    try {
        $response = Invoke-WebRequest -Uri $configUrl -UseBasicParsing
        $content = $response.Content
        if ($content -match 'version:\s*(.+)') {
            return $matches[1].Trim()
        }
    }
    catch {
        Print-Verbose "Could not fetch latest version"
    }
    return ''
}

# -----------------------------------------------------------------------------
# Download Functions
# -----------------------------------------------------------------------------

function Download-File {
    param(
        [string]$RelativePath,
        [string]$DestPath
    )

    $fileUrl = "$script:RepoUrl/raw/windows-powershell-support/$RelativePath"

    try {
        $destDir = Split-Path -Parent $DestPath
        if (-not (Test-Path $destDir)) {
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        }

        Invoke-WebRequest -Uri $fileUrl -OutFile $DestPath -UseBasicParsing
        return $true
    }
    catch {
        return $false
    }
}

# Define exclusion patterns
$script:Exclusions = @(
    'scripts/base-install.sh',
    'scripts/base-install.ps1',
    'old-versions/*',
    '.git*',
    '.github/*'
)

function Should-Exclude {
    param([string]$FilePath)

    foreach ($pattern in $script:Exclusions) {
        # Check exact match
        if ($FilePath -eq $pattern) {
            return $true
        }

        # Check wildcard patterns
        if ($pattern -like '*`**') {
            $prefix = $pattern -replace '\*$', ''
            if ($FilePath -like "$prefix*") {
                return $true
            }
        }
    }

    return $false
}

function Get-AllRepoFiles {
    $branch = 'windows-powershell-support'

    # Extract owner and repo name from URL
    $repoPath = $script:RepoUrl -replace '^https://github.com/', ''

    Print-Verbose "Repository path: $repoPath"

    # Build API URL
    $treeUrl = "https://api.github.com/repos/$repoPath/git/trees/$branch`?recursive=true"

    Print-Verbose "Fetching from: $treeUrl"

    try {
        $response = Invoke-RestMethod -Uri $treeUrl -UseBasicParsing

        if (-not $response.tree) {
            Print-Verbose 'No tree data in response'
            return @()
        }

        $files = @()
        foreach ($item in $response.tree) {
            if ($item.type -eq 'blob') {
                $filePath = $item.path
                if (-not (Should-Exclude $filePath)) {
                    $files += $filePath
                }
            }
        }

        return $files
    }
    catch {
        Print-Verbose "Error fetching repository files: $_"
        return @()
    }
}

function Download-AllFiles {
    param([string]$DestBase)

    Print-Verbose 'Fetching repository file list...'

    $allFiles = Get-AllRepoFiles

    if ($allFiles.Count -eq 0) {
        return 0
    }

    $fileCount = 0
    foreach ($filePath in $allFiles) {
        $destFile = Join-Path $DestBase $filePath

        if (Download-File $filePath $destFile) {
            $fileCount++
            Print-Verbose "  Downloaded: $filePath"
        }
        else {
            Print-Verbose "  Failed to download: $filePath"
        }
    }

    return $fileCount
}

# -----------------------------------------------------------------------------
# Helper Functions
# -----------------------------------------------------------------------------

function Show-Spinner {
    param([scriptblock]$ScriptBlock)

    if ($script:Verbose) {
        & $ScriptBlock
        return
    }

    $spinnerJob = Start-Job -ScriptBlock {
        $spinnerChars = @('', '.', '..', '...')
        $index = 0
        while ($true) {
            $dots = $spinnerChars[$index % $spinnerChars.Count]
            Write-Host "`rInstalling Agent OS files$dots   " -NoNewline -ForegroundColor Cyan
            Start-Sleep -Milliseconds 500
            $index++
        }
    }

    try {
        & $ScriptBlock
    }
    finally {
        Stop-Job -Job $spinnerJob -ErrorAction SilentlyContinue
        Remove-Job -Job $spinnerJob -Force -ErrorAction SilentlyContinue
        Write-Host "`r$(' ' * 80)`r" -NoNewline
    }
}

# -----------------------------------------------------------------------------
# Installation Functions
# -----------------------------------------------------------------------------

function Install-AllFiles {
    if (-not $script:DryRun) {
        if (-not $script:Verbose) {
            Show-Spinner {
                $script:FileCount = Download-AllFiles $script:BaseDir
            }
        }
        else {
            Print-Status 'Installing Agent OS files...'
            $script:FileCount = Download-AllFiles $script:BaseDir
        }

        if ($script:FileCount -gt 0) {
            Write-Host "$([char]0x2713) Installed $($script:FileCount) files to ~/agent-os" -ForegroundColor $script:Green
        }
        else {
            Print-Error 'No files were downloaded'
            return $false
        }
    }

    return $true
}

# -----------------------------------------------------------------------------
# Update Functions
# -----------------------------------------------------------------------------

function Update-Profile {
    Print-Status 'Updating default profile...'

    $profilePath = Join-Path $script:BaseDir 'profiles\default'
    if (Test-Path $profilePath) {
        Remove-Item -Path $profilePath -Recurse -Force
    }

    $allFiles = Get-AllRepoFiles
    $profileFiles = $allFiles | Where-Object { $_ -like 'profiles/default/*' }

    $fileCount = 0
    foreach ($filePath in $profileFiles) {
        $destFile = Join-Path $script:BaseDir $filePath
        if (Download-File $filePath $destFile) {
            $fileCount++
            Print-Verbose "  Downloaded: $filePath"
        }
    }

    Write-Host "$([char]0x2713) Updated default profile ($fileCount files)" -ForegroundColor $script:Green
    Write-Host ''
}

function Update-Scripts {
    Print-Status 'Updating scripts...'

    $scriptsPath = Join-Path $script:BaseDir 'scripts'
    if (Test-Path $scriptsPath) {
        Remove-Item -Path $scriptsPath -Recurse -Force
    }

    $allFiles = Get-AllRepoFiles
    $scriptFiles = $allFiles | Where-Object { $_ -like 'scripts/*' }

    $fileCount = 0
    foreach ($filePath in $scriptFiles) {
        $destFile = Join-Path $script:BaseDir $filePath
        if (Download-File $filePath $destFile) {
            $fileCount++
            Print-Verbose "  Downloaded: $filePath"
        }
    }

    Write-Host "$([char]0x2713) Updated scripts ($fileCount files)" -ForegroundColor $script:Green
    Write-Host ''
}

function Update-Changelog {
    Print-Status 'Updating CHANGELOG.md...'

    $changelogPath = Join-Path $script:BaseDir 'CHANGELOG.md'
    if (Download-File 'CHANGELOG.md' $changelogPath) {
        Write-Host "$([char]0x2713) Updated CHANGELOG.md" -ForegroundColor $script:Green
    }
    Write-Host ''
}

function Update-ConfigVersion {
    param([string]$LatestVersion)

    Print-Status 'Updating version number in config.yml...'

    $configPath = Join-Path $script:BaseDir 'config.yml'
    if ((Test-Path $configPath) -and $LatestVersion) {
        $content = Get-Content $configPath -Raw
        $content = $content -replace '^version:.*$', "version: $LatestVersion"
        Set-Content -Path $configPath -Value $content -NoNewline
        Write-Host "$([char]0x2713) Updated version to $LatestVersion in config.yml" -ForegroundColor $script:Green
    }
    Write-Host ''
}

function Update-Config {
    Print-Status 'Updating config.yml...'

    $configPath = Join-Path $script:BaseDir 'config.yml'
    if (Download-File 'config.yml' $configPath) {
        Print-Verbose '  Downloaded: config.yml'
    }

    Write-Host "$([char]0x2713) Updated config.yml" -ForegroundColor $script:Green
    Write-Host ''
    Print-Success 'Config has been updated!'
}

function Invoke-FullUpdate {
    param([string]$LatestVersion)

    # Create backup first
    New-Backup

    # Update default profile
    Update-Profile

    # Update scripts
    Update-Scripts

    # Update CHANGELOG.md
    Update-Changelog

    # Update version number in config.yml
    Update-ConfigVersion $LatestVersion

    Print-Success 'Full update completed!'
}

# -----------------------------------------------------------------------------
# Overwrite Functions
# -----------------------------------------------------------------------------

function New-Backup {
    $backupPath = "$script:BaseDir.backup"

    if (Test-Path $backupPath) {
        Remove-Item -Path $backupPath -Recurse -Force
    }

    Copy-Item -Path $script:BaseDir -Destination $backupPath -Recurse
    Write-Host "$([char]0x2713) Backed up existing installation to ~/agent-os.backup" -ForegroundColor $script:Green
    Write-Host ''
}

function Show-OverwritePrompt {
    param(
        [string]$CurrentVersion,
        [string]$LatestVersion
    )

    Write-Host ''
    Write-Host "=== $([char]0x26A0)  Existing Installation Detected ===" -ForegroundColor $script:Yellow
    Write-Host ''

    Write-Host 'You already have a base installation of Agent OS'

    if ($CurrentVersion) {
        Write-Host "  Your installed version: $CurrentVersion" -ForegroundColor $script:Yellow
    }
    else {
        Write-Host '  Your installed version: (unknown)'
    }

    if ($LatestVersion) {
        Write-Host "  Latest available version: $LatestVersion" -ForegroundColor $script:Yellow
    }
    else {
        Write-Host '  Latest available version: (unable to determine)'
    }

    Write-Host ''
    Print-Status 'What would you like to do?'
    Write-Host ''

    Write-Host "1$([char]0x29) Full update" -ForegroundColor $script:Yellow
    Write-Host ''
    Write-Host '    Updates $([char]0x26) overwrites:'
    Write-Host '    - ~/agent-os/profiles/default/*'
    Write-Host '    - ~/agent-os/scripts/*'
    Write-Host '    - ~/agent-os/CHANGELOG.md'
    Write-Host ''
    Write-Host '    Updates your version number in ~/agent-os/config.yml but does not change anything else in this file.'
    Write-Host ''
    Write-Host '    Everything else in your ~/agent-os folder will remain intact.'
    Write-Host ''

    Write-Host "2$([char]0x29) Update default profile only" -ForegroundColor $script:Yellow
    Write-Host ''
    Write-Host '    Updates $([char]0x26) overwrites:'
    Write-Host '    - ~/agent-os/profiles/default/*'
    Write-Host ''
    Write-Host '    Everything else in your ~/agent-os folder will remain intact.'
    Write-Host ''

    Write-Host "3$([char]0x29) Update scripts only" -ForegroundColor $script:Yellow
    Write-Host ''
    Write-Host '    Updates $([char]0x26) overwrites:'
    Write-Host '    - ~/agent-os/scripts/*'
    Write-Host ''
    Write-Host '    Everything else in your ~/agent-os folder will remain intact.'
    Write-Host ''

    Write-Host "4$([char]0x29) Update config.yml only" -ForegroundColor $script:Yellow
    Write-Host ''
    Write-Host '    Updates $([char]0x26) overwrites:'
    Write-Host '    - ~/agent-os/config.yml'
    Write-Host ''
    Write-Host '    Everything else in your ~/agent-os folder will remain intact.'
    Write-Host ''

    Write-Host "5$([char]0x29) Delete $([char]0x26) reinstall fresh" -ForegroundColor $script:Yellow
    Write-Host ''
    Write-Host '    - Makes a backup of your current ~/agent-os folder at ~/agent-os.backup'
    Write-Host '    - Deletes your current ~/agent-os folder and all of its contents.'
    Write-Host '    - Installs a fresh ~/agent-os base installation'
    Write-Host ''

    Write-Host "6$([char]0x29) Cancel and abort" -ForegroundColor $script:Yellow
    Write-Host ''

    $choice = Read-Host 'Enter your choice (1-6)'

    switch ($choice) {
        '1' {
            Write-Host ''
            Print-Status 'Performing full update...'
            Invoke-FullUpdate $LatestVersion
        }
        '2' {
            Write-Host ''
            Print-Status 'Updating default profile...'
            New-Backup
            Update-Profile
            Print-Success 'Default profile has been updated!'
        }
        '3' {
            Write-Host ''
            Print-Status 'Updating scripts...'
            New-Backup
            Update-Scripts
            Print-Success 'Scripts have been updated!'
        }
        '4' {
            Write-Host ''
            Print-Status 'Updating config.yml...'
            New-Backup
            Update-Config
        }
        '5' {
            Write-Host ''
            Print-Status "Deleting $([char]0x26) reinstalling fresh..."
            Invoke-OverwriteAll
        }
        '6' {
            Write-Host ''
            Print-Warning 'Installation cancelled'
            exit 0
        }
        default {
            Print-Error 'Invalid choice. Installation cancelled.'
            exit 1
        }
    }
}

function Invoke-OverwriteAll {
    $backupPath = "$script:BaseDir.backup"

    if (Test-Path $backupPath) {
        Remove-Item -Path $backupPath -Recurse -Force
    }

    Move-Item -Path $script:BaseDir -Destination $backupPath
    Write-Host "$([char]0x2713) Backed up existing installation to ~/agent-os.backup" -ForegroundColor $script:Green
    Write-Host ''

    Invoke-FreshInstallation
}

# -----------------------------------------------------------------------------
# Main Installation Functions
# -----------------------------------------------------------------------------

function Invoke-FreshInstallation {
    Write-Host ''
    Print-Status 'Configuration:'
    Write-Host "  Repository: $script:RepoUrl" -ForegroundColor $script:Yellow
    Write-Host "  Target: ~/agent-os" -ForegroundColor $script:Yellow
    Write-Host ''

    # Create base directory
    if (-not (Test-Path $script:BaseDir)) {
        New-Item -ItemType Directory -Path $script:BaseDir -Force | Out-Null
    }
    Write-Host "$([char]0x2713) Created base directory: ~/agent-os" -ForegroundColor $script:Green
    Write-Host ''

    # Install all files from repository
    if (-not (Install-AllFiles)) {
        Print-Error 'Installation failed'
        exit 1
    }

    Write-Host ''
    Print-Success 'Agent OS has been successfully installed!'
    Write-Host ''
    Write-Host 'Next steps:' -ForegroundColor $script:Green
    Write-Host ''
    Write-Host "1$([char]0x29) Customize your profile's standards in ~/agent-os/profiles/default/standards" -ForegroundColor $script:Green
    Write-Host ''
    Write-Host "2$([char]0x29) Navigate to a project directory" -ForegroundColor $script:Green
    Write-Host '   cd path\to\project-directory' -ForegroundColor $script:Yellow
    Write-Host ''
    Write-Host "3$([char]0x29) Install Agent OS in your project by running:" -ForegroundColor $script:Green
    Write-Host "   $([char]0x7E)\agent-os\scripts\project-install.ps1" -ForegroundColor $script:Yellow
    Write-Host ''
    Write-Host 'Visit the docs for guides on how to use Agent OS: https://buildermethods.com/agent-os' -ForegroundColor $script:Green
    Write-Host ''
}

function Test-ExistingInstallation {
    if (Test-Path $script:BaseDir) {
        # Get current version if available
        $configPath = Join-Path $script:BaseDir 'config.yml'
        $currentVersion = ''

        if (Test-Path $configPath) {
            $currentVersion = Get-YamlValue $configPath 'version' ''
        }

        # Get latest version from GitHub
        $latestVersion = Get-LatestVersion

        # Prompt for overwrite choice
        Show-OverwritePrompt $currentVersion $latestVersion
    }
    else {
        # Fresh installation
        Invoke-FreshInstallation
    }
}

# -----------------------------------------------------------------------------
# Main Execution
# -----------------------------------------------------------------------------

function Main {
    # Show help if requested
    if ($Help) {
        Write-Host 'Usage: .\base-install.ps1 [OPTIONS]'
        Write-Host ''
        Write-Host 'Options:'
        Write-Host '  -Verbose    Show verbose output'
        Write-Host '  -Help       Show this help message'
        exit 0
    }

    Print-Section 'Agent OS Base Installation'

    # Check for existing installation or perform fresh install
    Test-ExistingInstallation
}

# Run main function
Main
