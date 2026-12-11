# VSBTek Unified App Manager - Modularized
# Combines installation, management, and remote execution capabilities
# Refactored for performance and maintainability

param(
    [Parameter(Mandatory=$false)]
    [string]$ConfigFile = $null,

    [Parameter(Mandatory=$false)]
    [ValidateSet('Install', 'Update', 'Uninstall', 'List', 'Upgrade')]
    [string]$Action = $null,

    [Parameter(Mandatory=$false)]
    [ValidateSet('basic', 'dev', 'community', 'gaming', 'remote')]
    [string]$Preset = $null,

    [Parameter(Mandatory=$false)]
    [ValidateSet('local', 'remote')]
    [string]$Mode = 'local',

    [Parameter(Mandatory=$false)]
    [switch]$Force,

    [Parameter(Mandatory=$false)]
    [switch]$UseWinget,

    [Parameter(Mandatory=$false)]
    [switch]$KeepWindowOpen,

    [Parameter(Mandatory=$false)]
    [switch]$ForceUpdate
)

# Configuration
$GitHubRepo = "https://raw.githubusercontent.com/HenryBui21/VSBTek-Unified-App-Manager/main"
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# Must match $script:VSBTekModuleVersion in scripts/modules/Core.psm1
$RequiredModuleVersion = '2.2.1'

# ============================================================================
# BOOTSTRAP & MODULE LOADING
# ============================================================================

# Determine Root Path to handle 'iex' (remote execution) or local execution
if ($PSScriptRoot) {
    $AppRoot = $PSScriptRoot
} else {
    $AppRoot = Join-Path $env:TEMP "VSBTek-Unified-App-Manager"
    if (-not (Test-Path $AppRoot)) {
        New-Item -ItemType Directory -Force -Path $AppRoot | Out-Null
    }
}

$ModulesPath = Join-Path $AppRoot "scripts\modules"
$ConfigPath  = Join-Path $AppRoot "config"

# Ensure directories exist
if (-not (Test-Path $ModulesPath)) { New-Item -ItemType Directory -Force -Path $ModulesPath | Out-Null }
if (-not (Test-Path $ConfigPath))  { New-Item -ItemType Directory -Force -Path $ConfigPath | Out-Null }

$ModulesList = @("Logger.psm1", "Core.psm1", "Config.psm1", "Detection.psm1", "PackageManager.psm1", "UI.psm1")

function Sync-VSBTekModules {
    Write-Host "Initializing VSBTek App Manager..." -ForegroundColor Cyan
    Write-Host "Downloading required modules to: $AppRoot" -ForegroundColor Gray

    try {
        $WebClient = New-Object System.Net.WebClient
        $WebClient.Proxy.Credentials = [System.Net.CredentialCache]::DefaultNetworkCredentials

        foreach ($mod in $ModulesList) {
            $modLocalPath = Join-Path $ModulesPath $mod
            $url = "$GitHubRepo/scripts/modules/$mod"
            $WebClient.DownloadFile($url, $modLocalPath)
        }
        return $true
    } catch {
        Write-Host "Failed to download required components. Please check your internet connection." -ForegroundColor Red
        Write-Host "Source: $GitHubRepo" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        return $false
    }
}

function Import-VSBTekModules {
    foreach ($mod in $ModulesList) {
        try {
            # Get module name from filename (e.g., Logger.psm1 -> Logger)
            $moduleName = [System.IO.Path]::GetFileNameWithoutExtension($mod)
            # Forcefully remove any cached version of the module from the current session
            Remove-Module $moduleName -ErrorAction SilentlyContinue
            # Import the fresh version
            Import-Module (Join-Path $ModulesPath $mod) -Force -ErrorAction Stop
        } catch {
            Write-Warning "Failed to import module: $mod"
            throw $_
        }
    }
}

# Check if we need to download modules (Self-healing / Remote execution)
$missingModules = $false
foreach ($mod in $ModulesList) {
    if (-not (Test-Path (Join-Path $ModulesPath $mod))) {
        $missingModules = $true
        break
    }
}

if ($missingModules -or $Mode -eq 'remote' -or $ForceUpdate) {
    if (-not (Sync-VSBTekModules)) { exit 1 }
}

Import-VSBTekModules

# Self-heal: cached modules may predate this script version (stale cache).
# The module version check catches caches that are complete but outdated - e.g.
# the v2.0.x UI.psm1 that crashed with "Attempted to divide by zero" when the
# user picked a single application.
function Test-ModuleCacheOutdated {
    if (-not (Get-Command Get-PackageManagerStatus -ErrorAction SilentlyContinue)) { return $true }
    if (-not (Get-Command Get-VSBTekModuleVersion -ErrorAction SilentlyContinue)) { return $true }
    return ((Get-VSBTekModuleVersion) -ne $RequiredModuleVersion)
}

if (Test-ModuleCacheOutdated) {
    Write-Host "[WARNING] Stale module cache detected. Re-downloading modules..." -ForegroundColor Yellow
    if (-not (Sync-VSBTekModules)) { exit 1 }
    Import-VSBTekModules
    if (Test-ModuleCacheOutdated) {
        Write-Host "[ERROR] Modules are still outdated (required version: $RequiredModuleVersion)." -ForegroundColor Red
        Write-Host "        GitHub may not have the latest module versions yet." -ForegroundColor Red
        exit 1
    }
}

# Initialize Global State
# We pass AppRoot so modules know where to look for configs
Initialize-Detection -RootPath $AppRoot -GitHubRepo $GitHubRepo
Import-PackagePolicy -RootPath $AppRoot
if (Get-Command Disable-ConsoleQuickEdit -ErrorAction SilentlyContinue) {
    Disable-ConsoleQuickEdit
}

# ============================================================================
# AUTO-ELEVATION
# ============================================================================

if (-not (Test-Administrator)) {
    Write-WarningMsg "Requesting Administrator privileges..."
    
    if ($PSScriptRoot) {
        # Local file execution
        $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        if ($ConfigFile) { $arguments += " -ConfigFile `"$ConfigFile`"" }
        if ($Action) { $arguments += " -Action `"$Action`"" }
        if ($Preset) { $arguments += " -Preset `"$Preset`"" }
        if ($Mode) { $arguments += " -Mode `"$Mode`"" }
        if ($Force) { $arguments += " -Force" }
        if ($UseWinget) { $arguments += " -UseWinget" }
        if ($ForceUpdate) { $arguments += " -ForceUpdate" }
        $arguments += " -KeepWindowOpen"
        
        Start-Process PowerShell.exe -ArgumentList $arguments -Verb RunAs
        exit
    } else {
        # Remote/IEX mode elevation
        # We need to download the script to disk to elevate it properly
        $LocalScriptPath = Join-Path $AppRoot "install-apps.ps1"
        try {
            (New-Object System.Net.WebClient).DownloadFile("$GitHubRepo/install-apps.ps1", $LocalScriptPath)
            
            $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$LocalScriptPath`""
            # Default to remote mode behavior
            $arguments += " -Mode remote"
            if ($UseWinget) { $arguments += " -UseWinget" }
            if ($ForceUpdate) { $arguments += " -ForceUpdate" }
            $arguments += " -KeepWindowOpen"
            
            Start-Process PowerShell.exe -ArgumentList $arguments -Verb RunAs
            exit
        } catch {
            Write-WarningMsg "Could not auto-elevate in remote mode. Please run PowerShell as Administrator and try again."
            exit 1
        }
    }
}

# ============================================================================
# MAIN WORKFLOW
# ============================================================================

# Returns a safe Write-Progress percentage. A zero/unknown total used to raise
# "Attempted to divide by zero" and terminate the whole script.
function Get-ProgressPercent {
    param(
        [int]$Index,
        [int]$Total
    )

    if ($Total -le 0) { return 0 }

    $percent = [int](($Index - 1) * 100 / $Total)
    if ($percent -lt 0) { return 0 }
    if ($percent -gt 100) { return 100 }
    return $percent
}

function Invoke-MainWorkflow {
    param(
        [string]$InitialAction = $null,
        [string]$InitialPreset = $null,
        [string]$InitialConfigFile = $null,
        [string]$ExecutionMode = 'local',
        [bool]$ForceFlag = $false
    )

    $selectedAction = $InitialAction
    if (-not $selectedAction) {
        $selectedAction = Show-MainMenu -RootPath $AppRoot -GitHubRepo $GitHubRepo
    }

    Write-Host ""
    Write-ColorOutput "Selected Action: $selectedAction" -Color Yellow

    # Preflight: verify Choco/Winget availability and versions before any operation
    $pmStatus = Get-PackageManagerStatus -WingetEnabled $UseWinget
    if (-not $pmStatus.ChocoReady) {
        Write-ErrorMsg "Chocolatey is required but not responding. Please re-run the script to reinstall it."
        return $true
    }
    if (-not $pmStatus.WingetReady) { $UseWinget = $false }
    Write-Host ""

    if ($selectedAction -eq 'Upgrade') {
        Invoke-UpgradeAll
        return $true
    }

    $applications = $null
    if ($InitialPreset -or $InitialConfigFile) {
        if ($InitialPreset -eq 'custom') {
            $applications = Show-CustomSelectionMenu -Mode $ExecutionMode -RootPath $AppRoot -GitHubRepo $GitHubRepo
        } else {
            $applications = Get-ConfigApplications -Preset $InitialPreset -ConfigFile $InitialConfigFile -Mode $ExecutionMode -RootPath $AppRoot -GitHubRepo $GitHubRepo
        }
    } else {
        $selectedPreset = Show-PresetMenu -RootPath $AppRoot
        if (-not $selectedPreset) {
            # User chose to go back to the main menu from the preset selection
            return 'BACK'
        }

        if ($selectedPreset -eq 'custom') {
            $applications = Show-CustomSelectionMenu -Mode $ExecutionMode -RootPath $AppRoot -GitHubRepo $GitHubRepo
        } else {
            $applications = Get-ConfigApplications -Preset $selectedPreset -Mode $ExecutionMode -RootPath $AppRoot -GitHubRepo $GitHubRepo
        }
    }

    # Normalize the selection to an array. Out-GridView and the preset loaders can
    # return a single object, and Windows PowerShell 5.1 reports $null for .Count
    # on a scalar - which made ($i - 1) * 100 / $total a division by zero.
    $applications = @($applications)

    if ($applications.Count -eq 0) {
        Write-ErrorMsg "No applications found/selected"
        return $true
    }

    # Execute Action
    # Temporarily enable progress bar (global SilentlyContinue suppresses Write-Progress)
    $prevProgressPreference = $ProgressPreference
    $ProgressPreference = 'Continue'
    switch ($selectedAction) {
        'Install' {
            # Optimization: Pre-check status?
            # For now, we stick to sequential install to ensure Winget/Choco stability
            $total = $applications.Count
            $i = 0
            foreach ($app in $applications) {
                $i++
                $appName = if ($app.name) { $app.name } else { $app.Name }
                $appVer = if ($app.version) { $app.version } else { $app.Version }
                $appParams = if ($app.params) { $app.params } else { $app.Params }

                Write-Progress -Activity "Installing applications" -Status "[$i/$total] $appName" -PercentComplete (Get-ProgressPercent -Index $i -Total $total)

                # Skip packages that are already installed. Handing them to the managers anyway
                # made Winget exit with 0x8A15002B ("No available upgrade found") and made Choco
                # package scripts die with MSI 1638 - both then reported as hard failures for a
                # package that was perfectly fine (e.g. PowerToys).
                if (-not $ForceFlag -and -not $appVer -and (Test-PackageInstalled -PackageName $appName)) {
                    Write-Host "[OK] $appName is already installed - skipped (use -Force to reinstall)" -ForegroundColor Green
                    continue
                }

                $preferredSource = Get-PreferredSource -AppName $appName -UseWinget $UseWinget
                $actualSource = $null
                $success = $false
                
                if ($preferredSource -eq 'Winget') {
                    if (Install-WingetPackage -PackageName $appName -Version $appVer -Params $appParams -ForceInstall $ForceFlag) {
                        $success = $true
                        $actualSource = 'Winget'
                    } elseif (Install-ChocoPackage -PackageName $appName -Version $appVer -Params $appParams -ForceInstall $ForceFlag) {
                        $success = $true
                        $actualSource = 'Choco'
                    }
                } else { # Preferred is Choco
                    if (Install-ChocoPackage -PackageName $appName -Version $appVer -Params $appParams -ForceInstall $ForceFlag) {
                        $success = $true
                        $actualSource = 'Choco'
                    } elseif ($UseWinget -and (Install-WingetPackage -PackageName $appName -Version $appVer -Params $appParams -ForceInstall $ForceFlag)) {
                        $success = $true
                        $actualSource = 'Winget'
                    }
                }
                
                # Handle Pinning
                $policy = Get-PackagePolicy
                if ($success -and $policy.pinned -contains $appName.ToLower()) {
                    if ($actualSource -eq 'Winget') {
                        Set-WingetPin -PackageName $appName
                    } elseif ($actualSource -eq 'Choco') {
                        Set-ChocoPin -PackageName $appName
                    }
                }
            }
        }
        'Update' {
            $total = $applications.Count
            $i = 0
            foreach ($app in $applications) {
                $i++
                $appName = if ($app.name) { $app.name } else { $app.Name }
                $appVer = if ($app.version) { $app.version } else { $app.Version }

                Write-Progress -Activity "Updating applications" -Status "[$i/$total] $appName" -PercentComplete (Get-ProgressPercent -Index $i -Total $total)

                # Detect which manager is responsible for the package
                $isChoco = Test-PackageInstalled -PackageName $appName -ChocoOnly
                $isWinget = Test-PackageInstalled -PackageName $appName -WingetOnly

                if ($isChoco) {
                    Update-ChocoPackage -PackageName $appName -Version $appVer
                } elseif ($isWinget) {
                    Update-WingetPackage -PackageName $appName -Version $appVer
                } else {
                    Write-WarningMsg "Could not find '$appName' managed by Choco or Winget. Skipping update."
                }
            }
        }
        'Uninstall' {
            $total = $applications.Count
            $i = 0
            foreach ($app in $applications) {
                $i++
                $appName = if ($app.name) { $app.name } else { $app.Name }

                Write-Progress -Activity "Uninstalling applications" -Status "[$i/$total] $appName" -PercentComplete (Get-ProgressPercent -Index $i -Total $total)

                if (-not (Test-PackageInstalled -PackageName $appName)) {
                    Write-WarningMsg "Package '$appName' is not installed. Skipping uninstall."
                    continue
                }

                # Try uninstalling via Choco first. If it succeeds or finds nothing, try Winget.
                $uninstalled = Uninstall-ChocoPackage -PackageName $appName
                if (-not $uninstalled) {
                    $uninstalled = Uninstall-WingetPackage -PackageName $appName
                }

                if (-not $uninstalled) {
                    Write-ErrorMsg "Could not uninstall '$appName'. It may be a manually installed application."
                }
            }
        }
        'List' {
            # This function uses Parallel Processing internally
            Show-InstalledPackages -Applications $applications
        }
    }
    Write-Progress -Activity "Processing applications" -Completed
    $ProgressPreference = $prevProgressPreference

    return $true
}

# ============================================================================
# ENTRY POINT
# ============================================================================

Write-ColorOutput "VSBTek Unified App Manager (Modularized)" -Color Magenta

if (-not (Install-Chocolatey)) { exit 1 }
Update-SessionEnvironment

# Proactively check for Winget support and attempt installation if the OS is compatible.
$isWingetSupported = $false
$osVersion = [Environment]::OSVersion.Version
if ($osVersion.Major -ge 10 -and $osVersion.Build -ge 17763) { # Winget requires build 17763+
    $isWingetSupported = $true
}

# If the OS supports it, or the user explicitly requested it, try to install/enable.
if ($isWingetSupported -or $UseWinget) {
    if (Install-Winget) {
        $UseWinget = $true
        Write-Host "[OK] Winget is available and enabled for this session." -ForegroundColor Green
    } else {
        # If installation failed, ensure the flag is false for the rest of the session.
        $UseWinget = $false
        Write-WarningMsg "Winget is not available. Winget-related features will be disabled."
    }
}

$continueRunning = $true
if ($Action -or $Preset -or $ConfigFile) {
    Invoke-MainWorkflow -InitialAction $Action -InitialPreset $Preset -InitialConfigFile $ConfigFile -ExecutionMode $Mode -ForceFlag $Force 
    if ($KeepWindowOpen) { $continueRunning = Show-ContinuePrompt } else { $continueRunning = $false }
}

while ($continueRunning) {
    $result = Invoke-MainWorkflow -ExecutionMode $Mode -ForceFlag $Force
    if ($result -eq 'BACK') {
        continue
    }
    if ($result) { $continueRunning = Show-ContinuePrompt } else { $continueRunning = $false }
}