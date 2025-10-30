# Agent OS Base Installation Script (PowerShell)
# Installs Agent OS from GitHub repository to ~\agent-os

# Set error action preference
$ErrorActionPreference = "Stop"

# Repository configuration
$RepoUrl = "https://github.com/qsor27/agent-os"

# Installation paths
$BaseDir = Join-Path $env:USERPROFILE "agent-os"
$TempDir = New-Item -ItemType Directory -Path (Join-Path $env:TEMP "agent-os-install-$(Get-Random)") -Force
$CommonFunctionsTemp = Join-Path $TempDir "common-functions.ps1"

# -----------------------------------------------------------------------------
# Bootstrap Functions (before common-functions.ps1 is available)
# -----------------------------------------------------------------------------

function Bootstrap-Print {
    param([string]$Message)
    Write-Host $Message -ForegroundColor Cyan
}

function Bootstrap-Error {
    param([string]$Message)
    Write-Host "✗ $Message" -ForegroundColor Red
}

# Download common-functions.ps1 first
function Download-CommonFunctions {
    $functionsUrl = "$RepoUrl/raw/main/scripts/common-functions.ps1"
    
    try {
        Invoke-WebRequest -Uri $functionsUrl -OutFile $CommonFunctionsTemp -UseBasicParsing
        # Dot-source the common functions
        . $CommonFunctionsTemp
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

Bootstrap-Print "Initializing..."
if (-not (Download-CommonFunctions)) {
    exit 1
}

# Clean up temp directory on exit
$CleanupScript = {
    if (Test-Path $TempDir) {
        Remove-Item -Path $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action $CleanupScript | Out-Null

# Also clean up on script exit
trap {
    & $CleanupScript
}

# -----------------------------------------------------------------------------
# Version Functions
# -----------------------------------------------------------------------------

function Get-LatestVersion {
    $configUrl = "$RepoUrl/raw/main/config.yml"
    try {
        $content = (Invoke-WebRequest -Uri $configUrl -UseBasicParsing).Content
        if ($content -match 'version:\s*(.+)') {
            return $matches[1].Trim()
        }
    }
    catch {
        Print-Verbose "Could not retrieve latest version: $_"
    }
    return ""
}

# -----------------------------------------------------------------------------
# Download Functions
# -----------------------------------------------------------------------------

function Download-File {
    param(
        [string]$RelativePath,
        [string]$DestPath
    )
    
    $fileUrl = "$RepoUrl/raw/main/$RelativePath"
    
    $destDir = Split-Path -Parent $DestPath
    if (-not (Test-Path $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    
    try {
        Invoke-WebRequest -Uri $fileUrl -OutFile $DestPath -UseBasicParsing
        return $true
    }
    catch {
        return $false
    }
}

# Define exclusion patterns
$Exclusions = @(
    "scripts/base-install.sh",
    "scripts/base-install.ps1",
    "old-versions/*",
    ".git*",
    ".github/*"
)

function Test-ShouldExclude {
    param([string]$FilePath)
    
    foreach ($pattern in $Exclusions) {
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
    $branch = "main"
    
    # Extract owner and repo name from URL
    $repoPath = $RepoUrl -replace '^https://github.com/', ''
    
    Print-Verbose "Repository path: $repoPath"
    
    # Build API URL
    $treeUrl = "https://api.github.com/repos/$repoPath/git/trees/$branch`?recursive=true"
    
    Print-Verbose "Fetching from: $treeUrl"
    
    try {
        $response = Invoke-RestMethod -Uri $treeUrl -UseBasicParsing
        
        if (-not $response.tree) {
            Print-Verbose "No tree data in response"
            return @()
        }
        
        $files = @()
        foreach ($item in $response.tree) {
            if ($item.type -eq "blob") {
                $filePath = $item.path
                if (-not (Test-ShouldExclude $filePath)) {
                    $files += $filePath
                }
            }
        }
        
        return $files
    }
    catch {
        Print-Verbose "Error fetching repository files: $_"
        
        # Check if we have a message property
        if ($_.Exception.Response) {
            try {
                $reader = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
                $responseBody = $reader.ReadToEnd()
                $errorObj = $responseBody | ConvertFrom-Json
                if ($errorObj.message) {
                    Print-Verbose "GitHub API error: $($errorObj.message)"
                }
            }
            catch {
                # Ignore parsing errors
            }
        }
        
        return @()
    }
}

function Download-AllFiles {
    param([string]$DestBase)
    
    Print-Verbose "Fetching repository file list..."
    
    $allFiles = Get-AllRepoFiles
    
    if ($allFiles.Count -eq 0) {
        return 0
    }
    
    $fileCount = 0
    foreach ($filePath in $allFiles) {
        if ($filePath) {
            $destFile = Join-Path $DestBase $filePath
            
            if (Download-File $filePath $destFile) {
                $fileCount++
                Print-Verbose "  Downloaded: $filePath"
            }
            else {
                Print-Verbose "  Failed to download: $filePath"
            }
        }
    }
    
    return $fileCount
}

# -----------------------------------------------------------------------------
# Helper Functions
# -----------------------------------------------------------------------------

function Show-Spinner {
    $spinChars = @('|', '/', '-', '\')
    $i = 0
    while ($true) {
        $char = $spinChars[$i % 4]
        Write-Host "`rInstalling Agent OS files $char   " -NoNewline -ForegroundColor Cyan
        Start-Sleep -Milliseconds 200
        $i++
    }
}

# -----------------------------------------------------------------------------
# Installation Functions
# -----------------------------------------------------------------------------

function Install-AllFiles {
    $spinnerJob = $null
    
    if (-not $script:DryRun) {
        if (-not $script:Verbose) {
            # Start spinner in background job
            $spinnerJob = Start-Job -ScriptBlock { 
                param($colors)
                $spinChars = @('|', '/', '-', '\')
                $i = 0
                while ($true) {
                    $char = $spinChars[$i % 4]
                    Write-Host "`rInstalling Agent OS files $char   " -NoNewline -ForegroundColor Cyan
                    Start-Sleep -Milliseconds 200
                    $i++
                }
            } -ArgumentList $script:Colors
        }
        else {
            Print-Status "Installing Agent OS files..."
        }
    }
    
    # Download all files
    $fileCount = Download-AllFiles $BaseDir
    
    # Stop spinner if running
    if ($spinnerJob) {
        Stop-Job -Job $spinnerJob
        Remove-Job -Job $spinnerJob
        Write-Host "`r" -NoNewline  # Clear the line
    }
    
    if (-not $script:DryRun) {
        if ($fileCount -gt 0) {
            Write-Host "✓ Installed $fileCount files to ~\agent-os"
        }
        else {
            Print-Error "No files were downloaded"
            return $false
        }
    }
    
    return $true
}

# -----------------------------------------------------------------------------
# Overwrite Functions
# -----------------------------------------------------------------------------

function Show-OverwritePrompt {
    param(
        [string]$CurrentVersion,
        [string]$LatestVersion
    )
    
    Write-Host ""
    Write-Host "=== ⚠️  Existing Installation Detected ===" -ForegroundColor Yellow
    Write-Host ""
    
    Write-Host "You already have a base installation of Agent OS"
    
    if ($CurrentVersion) {
        Write-Host "  Your installed version: " -NoNewline
        Write-Host $CurrentVersion -ForegroundColor Yellow
    }
    else {
        Write-Host "  Your installed version: (unknown)"
    }
    
    if ($LatestVersion) {
        Write-Host "  Latest available version: " -NoNewline
        Write-Host $LatestVersion -ForegroundColor Yellow
    }
    else {
        Write-Host "  Latest available version: (unable to determine)"
    }
    
    Write-Host ""
    Print-Status "What would you like to do?"
    Write-Host ""
    
    Write-Host "1) Full update" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "    Updates & overwrites:"
    Write-Host "    - ~\agent-os\profiles\default\*"
    Write-Host "    - ~\agent-os\scripts\*"
    Write-Host "    - ~\agent-os\CHANGELOG.md"
    Write-Host ""
    Write-Host "    Updates your version number in ~\agent-os\config.yml but doesn't change anything else in this file."
    Write-Host ""
    Write-Host "    Everything else in your ~\agent-os folder will remain intact."
    Write-Host ""
    
    Write-Host "2) Update default profile only" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "    Updates & overwrites:"
    Write-Host "    - ~\agent-os\profiles\default\*"
    Write-Host ""
    Write-Host "    Everything else in your ~\agent-os folder will remain intact."
    Write-Host ""
    
    Write-Host "3) Update scripts only" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "    Updates & overwrites:"
    Write-Host "    - ~\agent-os\scripts\*"
    Write-Host ""
    Write-Host "    Everything else in your ~\agent-os folder will remain intact."
    Write-Host ""
    
    Write-Host "4) Update config.yml only" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "    Updates & overwrites:"
    Write-Host "    - ~\agent-os\config.yml"
    Write-Host ""
    Write-Host "    Everything else in your ~\agent-os folder will remain intact."
    Write-Host ""
    
    Write-Host "5) Delete & reinstall fresh" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "    - Makes a backup of your current ~\agent-os folder at ~\agent-os.backup"
    Write-Host "    - Deletes your current ~\agent-os folder and all of its contents."
    Write-Host "    - Installs a fresh ~\agent-os base installation"
    Write-Host ""
    
    Write-Host "6) Cancel and abort" -ForegroundColor Yellow
    Write-Host ""
    
    $choice = Read-Host "Enter your choice (1-6)"
    
    switch ($choice) {
        "1" {
            Write-Host ""
            Print-Status "Performing full update..."
            Invoke-FullUpdate $LatestVersion
        }
        "2" {
            Write-Host ""
            Print-Status "Updating default profile..."
            New-Backup
            Update-Profile
        }
        "3" {
            Write-Host ""
            Print-Status "Updating scripts..."
            New-Backup
            Update-Scripts
        }
        "4" {
            Write-Host ""
            Print-Status "Updating config.yml..."
            New-Backup
            Update-Config
        }
        "5" {
            Write-Host ""
            Print-Status "Deleting & reinstalling fresh..."
            Invoke-OverwriteAll
        }
        "6" {
            Write-Host ""
            Print-Warning "Installation cancelled"
            exit 0
        }
        default {
            Print-Error "Invalid choice. Installation cancelled."
            exit 1
        }
    }
}

function New-Backup {
    $backupPath = "$BaseDir.backup"
    if (Test-Path $backupPath) {
        Remove-Item -Path $backupPath -Recurse -Force
    }
    Copy-Item -Path $BaseDir -Destination $backupPath -Recurse -Force
    Write-Host "✓ Backed up existing installation to ~\agent-os.backup"
    Write-Host ""
}

function Invoke-FullUpdate {
    param([string]$LatestVersion)
    
    # Create backup first
    New-Backup
    
    # Update default profile
    Print-Status "Updating default profile..."
    $profilePath = Join-Path $BaseDir "profiles\default"
    if (Test-Path $profilePath) {
        Remove-Item -Path $profilePath -Recurse -Force
    }
    
    $fileCount = 0
    $allFiles = Get-AllRepoFiles | Where-Object { $_ -like "profiles/default/*" }
    foreach ($filePath in $allFiles) {
        if ($filePath) {
            $destFile = Join-Path $BaseDir $filePath
            $destDir = Split-Path -Parent $destFile
            if (-not (Test-Path $destDir)) {
                New-Item -ItemType Directory -Path $destDir -Force | Out-Null
            }
            if (Download-File $filePath $destFile) {
                $fileCount++
                Print-Verbose "  Downloaded: $filePath"
            }
        }
    }
    Write-Host "✓ Updated default profile ($fileCount files)"
    Write-Host ""
    
    # Update scripts
    Print-Status "Updating scripts..."
    $scriptsPath = Join-Path $BaseDir "scripts"
    if (Test-Path $scriptsPath) {
        Remove-Item -Path $scriptsPath -Recurse -Force
    }
    
    $fileCount = 0
    $allFiles = Get-AllRepoFiles | Where-Object { $_ -like "scripts/*" }
    foreach ($filePath in $allFiles) {
        if ($filePath) {
            $destFile = Join-Path $BaseDir $filePath
            $destDir = Split-Path -Parent $destFile
            if (-not (Test-Path $destDir)) {
                New-Item -ItemType Directory -Path $destDir -Force | Out-Null
            }
            if (Download-File $filePath $destFile) {
                $fileCount++
                Print-Verbose "  Downloaded: $filePath"
            }
        }
    }
    Write-Host "✓ Updated scripts ($fileCount files)"
    Write-Host ""
    
    # Update CHANGELOG.md
    Print-Status "Updating CHANGELOG.md..."
    $changelogPath = Join-Path $BaseDir "CHANGELOG.md"
    if (Download-File "CHANGELOG.md" $changelogPath) {
        Write-Host "✓ Updated CHANGELOG.md"
    }
    Write-Host ""
    
    # Update version number in config.yml
    Print-Status "Updating version number in config.yml..."
    $configPath = Join-Path $BaseDir "config.yml"
    if ((Test-Path $configPath) -and $LatestVersion) {
        $configContent = Get-Content $configPath -Raw
        $configContent = $configContent -replace 'version:.*', "version: $LatestVersion"
        Set-Content -Path $configPath -Value $configContent -NoNewline
        Write-Host "✓ Updated version to $LatestVersion in config.yml"
    }
    Write-Host ""
    
    Print-Success "Full update completed!"
}

function Invoke-OverwriteAll {
    # Backup existing installation
    $backupPath = "$BaseDir.backup"
    if (Test-Path $backupPath) {
        Remove-Item -Path $backupPath -Recurse -Force
    }
    Move-Item -Path $BaseDir -Destination $backupPath -Force
    Write-Host "✓ Backed up existing installation to ~\agent-os.backup"
    Write-Host ""
    
    # Perform fresh installation
    Invoke-FreshInstallation
}

function Update-Profile {
    # Remove existing default profile
    $profilePath = Join-Path $BaseDir "profiles\default"
    if (Test-Path $profilePath) {
        Remove-Item -Path $profilePath -Recurse -Force
    }
    
    # Download only profile files
    $fileCount = 0
    $allFiles = Get-AllRepoFiles | Where-Object { $_ -like "profiles/default/*" }
    
    foreach ($filePath in $allFiles) {
        if ($filePath) {
            $destFile = Join-Path $BaseDir $filePath
            $destDir = Split-Path -Parent $destFile
            if (-not (Test-Path $destDir)) {
                New-Item -ItemType Directory -Path $destDir -Force | Out-Null
            }
            
            if (Download-File $filePath $destFile) {
                $fileCount++
                Print-Verbose "  Downloaded: $filePath"
            }
        }
    }
    
    Write-Host "✓ Updated default profile ($fileCount files)"
    Write-Host ""
    Print-Success "Default profile has been updated!"
}

function Update-Scripts {
    # Remove existing scripts
    $scriptsPath = Join-Path $BaseDir "scripts"
    if (Test-Path $scriptsPath) {
        Remove-Item -Path $scriptsPath -Recurse -Force
    }
    
    # Download only script files
    $fileCount = 0
    $allFiles = Get-AllRepoFiles | Where-Object { $_ -like "scripts/*" }
    
    foreach ($filePath in $allFiles) {
        if ($filePath) {
            $destFile = Join-Path $BaseDir $filePath
            $destDir = Split-Path -Parent $destFile
            if (-not (Test-Path $destDir)) {
                New-Item -ItemType Directory -Path $destDir -Force | Out-Null
            }
            
            if (Download-File $filePath $destFile) {
                $fileCount++
                Print-Verbose "  Downloaded: $filePath"
            }
        }
    }
    
    Write-Host "✓ Updated scripts ($fileCount files)"
    Write-Host ""
    Print-Success "Scripts have been updated!"
}

function Update-Config {
    # Download new config.yml
    $configPath = Join-Path $BaseDir "config.yml"
    if (Download-File "config.yml" $configPath) {
        Print-Verbose "  Downloaded: config.yml"
    }
    
    Write-Host "✓ Updated config.yml"
    Write-Host ""
    Print-Success "Config has been updated!"
}

# -----------------------------------------------------------------------------
# Main Installation Functions
# -----------------------------------------------------------------------------

function Invoke-FreshInstallation {
    Write-Host ""
    Print-Status "Configuration:"
    Write-Host "  Repository: " -NoNewline
    Write-Host $RepoUrl -ForegroundColor Yellow
    Write-Host "  Target: " -NoNewline
    Write-Host "~\agent-os" -ForegroundColor Yellow
    Write-Host ""
    
    # Create base directory
    Ensure-Dir $BaseDir
    Write-Host "✓ Created base directory: ~\agent-os"
    Write-Host ""
    
    # Install all files from repository
    if (-not (Install-AllFiles)) {
        Print-Error "Installation failed"
        exit 1
    }
    
    Write-Host ""
    Print-Success "Agent OS has been successfully installed!"
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Green
    Write-Host ""
    Write-Host "1) Customize your profile's standards in ~\agent-os\profiles\default\standards" -ForegroundColor Green
    Write-Host ""
    Write-Host "2) Navigate to a project directory" -ForegroundColor Green
    Write-Host "   " -NoNewline
    Write-Host "cd path\to\project-directory" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "3) Install Agent OS in your project by running:" -ForegroundColor Green
    Write-Host "   " -NoNewline
    Write-Host "& `"$env:USERPROFILE\agent-os\scripts\project-install.ps1`"" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Visit the docs for guides on how to use Agent OS: https://buildermethods.com/agent-os" -ForegroundColor Green
    Write-Host ""
}

function Test-ExistingInstallation {
    if (Test-Path $BaseDir) {
        # Get current version if available
        $currentVersion = ""
        $configPath = Join-Path $BaseDir "config.yml"
        if (Test-Path $configPath) {
            $currentVersion = Get-YamlValue $configPath "version" ""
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
# Global Variables
# -----------------------------------------------------------------------------

$script:Verbose = $false
$script:DryRun = $false

# -----------------------------------------------------------------------------
# Main Execution
# -----------------------------------------------------------------------------

function Main {
    param([string[]]$Args)
    
    Print-Section "Agent OS Base Installation"
    
    # Parse command line arguments
    for ($i = 0; $i -lt $Args.Count; $i++) {
        switch ($Args[$i]) {
            { $_ -in @("-v", "--verbose") } {
                $script:Verbose = $true
            }
            { $_ -in @("-h", "--help") } {
                Write-Host "Usage: .\base-install.ps1 [OPTIONS]"
                Write-Host ""
                Write-Host "Options:"
                Write-Host "  -v, --verbose    Show verbose output"
                Write-Host "  -h, --help       Show this help message"
                exit 0
            }
            default {
                Print-Error "Unknown option: $($Args[$i])"
                Write-Host "Use -h or --help for usage information"
                exit 1
            }
        }
    }
    
    # Check for existing installation or perform fresh install
    Test-ExistingInstallation
}

# Run main function
try {
    Main $args
}
finally {
    # Cleanup
    & $CleanupScript
}
