
# Package Manager Module
# Depends on: Logger, Detection, Core (for Environment), Config (for Policy)

function Compare-Versions {
    param($v1, $v2)
    try {
        $ver1 = [System.Version]($v1 -replace '^v', '')
        $ver2 = [System.Version]($v2 -replace '^v', '')
        return $ver1.CompareTo($ver2)
    } catch {
        return [string]::Compare($v1, $v2, $true)
    }
}

# Both package managers report "nothing to do because it is already installed" as a failure.
# Treating those as errors made an already-installed app look broken (e.g. PowerToys).
function Test-InstallAlreadySatisfied {
    param(
        [string]$Text,
        [int]$ExitCode = 0
    )

    # Winget returns these when the package is present and no upgrade applies:
    #   0x8A15002B = -1978335189 APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE
    #   0x8A150061 = -1978335135 APPINSTALLER_CLI_ERROR_PACKAGE_ALREADY_INSTALLED
    if ($ExitCode -eq -1978335189 -or $ExitCode -eq -1978335135) { return $true }
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }

    # Text fallback: Winget/Choco wording, plus MSI 1638 bubbling up through a Choco
    # package script ("another version of this product is already installed").
    return ($Text -match 'already installed|no available upgrade found|no newer package versions are available|another version of this product is already installed|already up to date|is the latest version available')
}

function Install-Chocolatey {
    Write-Host "[INFO] Checking Chocolatey installation..." -ForegroundColor Cyan

    if (Get-Command choco -ErrorAction SilentlyContinue) {
        Write-Host "[OK] Chocolatey is already installed" -ForegroundColor Green
        choco --version
        return $true
    }

    Write-Host "[INFO] Chocolatey not found. Installing..." -ForegroundColor Cyan

    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
        $webClient = New-Object System.Net.WebClient
        $webClient.Proxy.Credentials = [System.Net.CredentialCache]::DefaultNetworkCredentials
        $installScript = $webClient.DownloadString('https://community.chocolatey.org/install.ps1')
        Invoke-Expression $installScript

        # Assuming Update-SessionEnvironment is available in global scope or via module
        Update-SessionEnvironment

        if (Get-Command choco -ErrorAction SilentlyContinue) {
            Write-Host "[OK] Chocolatey installed successfully" -ForegroundColor Green
            choco --version
            return $true
        } else {
            throw "Chocolatey installation completed but command not found"
        }
    }
    catch {
        Write-Host "[ERROR] Failed to install Chocolatey: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Install-ChocoPackage {
    param(
        [string]$PackageName,
        [string]$Version = $null,
        [array]$Params = @(),
        [bool]$ForceInstall = $false
    )

    Write-Host "[INFO] Installing $PackageName..." -ForegroundColor Cyan

    try {
        $chocoArgs = @('install', $PackageName, '-y', '--no-progress')

        if ($Version) {
            $chocoArgs += "--version=$Version"
            Write-Host "  Version: $Version" -ForegroundColor Cyan
        }

        if ($ForceInstall) {
            $chocoArgs += '--force'
        }

        if ($Params.Count -gt 0) {
            $chocoArgs += $Params
            Write-Host "  Parameters: $($Params -join ' ')" -ForegroundColor Cyan
        }

        $output = & choco @chocoArgs 2>&1
        $exitCode = $LASTEXITCODE

        if ($exitCode -eq 0) {
            Write-Host "[OK] $PackageName installed successfully" -ForegroundColor Green
            return $true
        } elseif ($exitCode -eq 3010) {
            Write-Host "[OK] $PackageName installed successfully (reboot required)" -ForegroundColor Green
            return $true
        } elseif ($exitCode -eq 1641) {
            Write-Host "[OK] $PackageName installed successfully (reboot initiated)" -ForegroundColor Green
            return $true
        } elseif (Test-InstallAlreadySatisfied -Text ($output | Out-String) -ExitCode $exitCode) {
            # Already present (or MSI 1638 "another version of this product is already installed"
            # raised by the package script). The desired end state holds, so do not report failure.
            Write-Host "[OK] $PackageName is already installed - nothing to do (Choco code: $exitCode)" -ForegroundColor Green
            return $true
        } else {
            Write-Host "[ERROR] $PackageName installation failed (exit code: $exitCode)" -ForegroundColor Red
            if ($output) {
                $errLines = $output | Where-Object { $_ -and $_.ToString().Trim() -ne '' } | Select-Object -Last 3
                $errLines | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            }
            return $false
        }
    }
    catch {
        Write-Host "[ERROR] Failed to install ${PackageName}: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Update-ChocoPackage {
    param(
        [string]$PackageName,
        [string]$Version = $null,
        [switch]$AllowReinstall,
        [bool]$InstallIfMissing = $true
    )

    Write-Host "[INFO] Updating $PackageName..." -ForegroundColor Cyan

    try {
        $isChocoInstalled = Test-PackageInstalled -PackageName $PackageName -ChocoOnly

        if (-not $isChocoInstalled) {
            $installedViaOtherMethods = Test-PackageInstalled -PackageName $PackageName

            if ($installedViaOtherMethods) {
                Write-Host "[WARNING] $PackageName is installed via Windows (not Chocolatey)" -ForegroundColor Yellow

                if ($AllowReinstall) {
                    Write-Host "[INFO]   Attempting to install via Chocolatey (will coexist or upgrade)..." -ForegroundColor Cyan
                    $result = Install-ChocoPackage -PackageName $PackageName -Version $Version -ForceInstall $false
                    if ($result) {
                        Write-Host "[OK] $PackageName now managed by Chocolatey" -ForegroundColor Green
                        return $true
                    } else {
                        Write-Host "[ERROR] Failed to takeover package management" -ForegroundColor Red
                        return $false
                    }
                } else {
                    Write-Host "  Use Update mode with -Force flag to reinstall via Chocolatey" -ForegroundColor Gray
                    return $false
                }
            } else {
                if ($InstallIfMissing) {
                    Write-Host "[WARNING] $PackageName is not installed" -ForegroundColor Yellow
                    Write-Host "[INFO]   Installing package instead..." -ForegroundColor Cyan
                    return Install-ChocoPackage -PackageName $PackageName -Version $Version -ForceInstall $false
                } else {
                    Write-Host "[WARNING] $PackageName is not installed. Skipping." -ForegroundColor Yellow
                    return $false
                }
            }
        }

        $chocoArgs = @('upgrade', $PackageName, '-y', '--no-progress')
        if ($Version) { $chocoArgs += "--version=$Version" }

        $output = & choco @chocoArgs 2>&1

        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] $PackageName updated successfully" -ForegroundColor Green
            return $true
        } elseif ($LASTEXITCODE -eq 2) {
            Write-Host "[INFO] $PackageName is already at the latest version" -ForegroundColor Cyan
            return $true
        } elseif ($LASTEXITCODE -eq 3010) {
            Write-Host "[OK] $PackageName updated successfully (reboot required)" -ForegroundColor Green
            return $true
        } else {
            Write-Host "[ERROR] $PackageName update failed (exit code: $LASTEXITCODE)" -ForegroundColor Red
            if ($output) {
                $errLines = $output | Where-Object { $_ -and $_.ToString().Trim() -ne '' } | Select-Object -Last 3
                $errLines | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            }
            return $false
        }
    }
    catch {
        Write-Host "[ERROR] Failed to update ${PackageName}: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Uninstall-ChocoPackage {
    param(
        [string]$PackageName,
        [bool]$ForceUninstall = $false
    )
    Write-Host "[INFO] Uninstalling $PackageName..." -ForegroundColor Cyan
    try {
        if (-not (Test-PackageInstalled -PackageName $PackageName)) {
            Write-Host "[WARNING] $PackageName is not installed, skipping" -ForegroundColor Yellow
            return $false
        }
        $chocoArgs = @('uninstall', $PackageName, '-y', '--no-progress')
        if ($ForceUninstall) { $chocoArgs += '--force' }
        $output = & choco @chocoArgs 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] $PackageName uninstalled successfully" -ForegroundColor Green
            return $true
        } else {
            Write-Host "[WARNING] $PackageName uninstallation encountered issues" -ForegroundColor Yellow
            if ($output) {
                $errLines = $output | Where-Object { $_ -and $_.ToString().Trim() -ne '' } | Select-Object -Last 3
                $errLines | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            }
            return $false
        }
    } catch { return $false }
}

function Set-ChocoPin {
    param([string]$PackageName)
    try {
        Write-Host "  Attempting to pin '$PackageName' with Chocolatey..." -ForegroundColor Gray
        $output = & choco pin add -n $PackageName -y 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] '$PackageName' pinned successfully via Chocolatey." -ForegroundColor Green
            return $true
        } else {
            Write-WarningMsg "Failed to pin '$PackageName' with Chocolatey (Exit code: $LASTEXITCODE)."
            $output | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            return $false
        }
    } catch {
        Write-ErrorMsg "An error occurred while trying to pin '$PackageName' with Chocolatey: $($_.Exception.Message)"
        return $false
    }
}

function Install-Winget {
    # Check if winget command exists and is functional
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        try {
            $ver = & winget --version 2>&1
            if ($LASTEXITCODE -eq 0 -and $ver) { return $true }
        } catch {}

        # If present but broken source catalog, auto-repair
        try {
            Write-Host "  Winget catalog issue detected, resetting sources..." -ForegroundColor Yellow
            & winget source reset --force 2>&1 | Out-Null
            $ver = & winget --version 2>&1
            if ($LASTEXITCODE -eq 0 -and $ver) { return $true }
        } catch {}
    }

    # Check OS compatibility
    $osVersion = [Environment]::OSVersion.Version
    if ($osVersion.Major -lt 10 -or ($osVersion.Major -eq 10 -and $osVersion.Build -lt 17763)) {
        Write-WarningMsg "Winget requires Windows 10 (build 17763) or newer. Your build: $($osVersion.Build)."
        return $false
    }

    # Add-AppxPackage fails under SYSTEM account (e.g. SCCM/Intune SYSTEM context)
    if ([Security.Principal.WindowsIdentity]::GetCurrent().IsSystem) {
        Write-WarningMsg "Winget cannot be installed under SYSTEM context. Falling back to Chocolatey."
        return $false
    }

    # Ensure AppX Deployment Service (AppXSvc) is enabled and running
    try {
        $svc = Get-Service AppXSvc -ErrorAction SilentlyContinue
        if ($svc) {
            if ($svc.StartType -eq 'Disabled') { Set-Service AppXSvc -StartupType Manual -ErrorAction SilentlyContinue }
            if ($svc.Status -ne 'Running') { Start-Service AppXSvc -ErrorAction SilentlyContinue }
        }
    } catch {}

    Write-Host "[INFO] Winget not found or needs setup. Installing dependencies..." -ForegroundColor Cyan
    $tempDir = Join-Path $env:TEMP "winget-install-temp"

    try {
        if (-not (Test-Path $tempDir)) { New-Item -ItemType Directory -Path $tempDir | Out-Null }

        $arch = if ([Environment]::Is64BitOperatingSystem) {
            if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
        } else { 'x86' }

        # 1. Dependency: Microsoft.UI.Xaml.2.8 (fixes 0x80073CF3 on clean/LTSC systems)
        $hasXaml = [bool](Get-AppxPackage -Name "Microsoft.UI.Xaml.2.8*" -ErrorAction SilentlyContinue)
        if (-not $hasXaml) {
            Write-Host "  Installing dependency: Microsoft.UI.Xaml.2.8 ($arch)..." -ForegroundColor Gray
            $xamlUrl = "https://github.com/microsoft/microsoft-ui-xaml/releases/download/v2.8.6/Microsoft.UI.Xaml.2.8.$arch.appx"
            $xamlPath = Join-Path $tempDir "Microsoft.UI.Xaml.2.8.$arch.appx"
            Invoke-WebRequest -Uri $xamlUrl -OutFile $xamlPath -UseBasicParsing -TimeoutSec 120
            Add-AppxPackage -Path $xamlPath -ErrorAction Stop
        }

        # 2. Query latest Winget release from GitHub
        $releaseApiUrl = "https://api.github.com/repos/microsoft/winget-cli/releases/latest"
        Write-Host "  Querying latest Winget release from GitHub..." -ForegroundColor Gray
        $releaseInfo = Invoke-RestMethod -Uri $releaseApiUrl -UseBasicParsing -TimeoutSec 15
        
        $bundleAsset = $releaseInfo.assets | Where-Object { $_.name -like '*.msixbundle' } | Select-Object -First 1
        $depsZipAsset = $releaseInfo.assets | Where-Object { $_.name -like '*Dependencies.zip' } | Select-Object -First 1
        $vclibsAsset = $releaseInfo.assets | Where-Object { $_.name -like "*VCLibs*$arch*.appx" -or $_.name -like '*VCLibs*.appx' } | Select-Object -First 1

        if (-not $bundleAsset) {
            throw "Could not find .msixbundle in latest Winget release assets."
        }

        # 3. Dependencies from official release bundle (VCLibs & WindowsAppRuntime)
        if ($depsZipAsset) {
            Write-Host "  Downloading Winget dependencies bundle..." -ForegroundColor Gray
            $depsZipPath = Join-Path $tempDir "Dependencies.zip"
            $depsExtractPath = Join-Path $tempDir "Dependencies"
            Invoke-WebRequest -Uri $depsZipAsset.browser_download_url -OutFile $depsZipPath -UseBasicParsing -TimeoutSec 180
            # ExtractToDirectory throws if leftover files exist from a previously killed run
            if (Test-Path $depsExtractPath) { Remove-Item -Path $depsExtractPath -Recurse -Force -ErrorAction SilentlyContinue }
            [System.IO.Compression.ZipFile]::ExtractToDirectory($depsZipPath, $depsExtractPath)

            $archDepFiles = Get-ChildItem -Path (Join-Path $depsExtractPath $arch) -Filter "*.appx" -ErrorAction SilentlyContinue
            foreach ($depFile in $archDepFiles) {
                Write-Host "  Installing dependency: $($depFile.Name)..." -ForegroundColor Gray
                Add-AppxPackage -Path $depFile.FullName -ErrorAction SilentlyContinue
            }
        } else {
            # Fallback: standalone VCLibs download if release lacks Dependencies.zip
            $hasVCLibs = [bool](Get-AppxPackage -Name "Microsoft.VCLibs.140.00.UWPDesktop*" -ErrorAction SilentlyContinue)
            if (-not $hasVCLibs) {
                $vclibsPath = Join-Path $tempDir "VCLibs.appx"
                if ($vclibsAsset) {
                    Write-Host "  Downloading dependency: $($vclibsAsset.name)" -ForegroundColor Gray
                    Invoke-WebRequest -Uri $vclibsAsset.browser_download_url -OutFile $vclibsPath -UseBasicParsing -TimeoutSec 120
                } else {
                    $vclibsUrl = "https://aka.ms/Microsoft.VCLibs.$arch.14.00.Desktop.appx"
                    Write-Host "  Downloading dependency: VCLibs ($arch)..." -ForegroundColor Gray
                    Invoke-WebRequest -Uri $vclibsUrl -OutFile $vclibsPath -UseBasicParsing -TimeoutSec 120
                }
                Add-AppxPackage -Path $vclibsPath -ErrorAction Stop
            }
        }

        # 4. Main package: DesktopAppInstaller msixbundle
        $bundlePath = Join-Path $tempDir $bundleAsset.name
        Write-Host "  Downloading Winget bundle: $($bundleAsset.name)..." -ForegroundColor Gray
        Invoke-WebRequest -Uri $bundleAsset.browser_download_url -OutFile $bundlePath -UseBasicParsing -TimeoutSec 180

        Write-Host "  Installing Winget package..." -ForegroundColor Gray
        Add-AppxPackage -Path $bundlePath -ErrorAction Stop

        # Refresh PATH for current session
        $winApps = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps"
        if ((Test-Path $winApps) -and ($env:Path -notlike "*$winApps*")) {
            $env:Path = "$winApps;$env:Path"
        }

        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            $foundWinget = Get-ChildItem -Path "$env:ProgramFiles\WindowsApps" -Filter "winget.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($foundWinget) {
                $env:Path = "$($foundWinget.DirectoryName);$env:Path"
            }
        }

        if (Get-Command winget -ErrorAction SilentlyContinue) {
            $ver = & winget --version 2>&1
            if ($LASTEXITCODE -eq 0 -and $ver) {
                Write-Host "[OK] Winget installed successfully." -ForegroundColor Green
                return $true
            }
            throw "Winget package installed but 'winget --version' failed (exit code: $LASTEXITCODE)."
        }
        throw "Winget installed but command is not available in PATH."
    } catch {
        Write-ErrorMsg "Failed to automatically install Winget: $($_.Exception.Message)"
        Write-WarningMsg "System may lack Microsoft Store framework or AppX support. Falling back to Chocolatey."
        return $false
    } finally {
        if (Test-Path $tempDir) { Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Install-WingetPackage {
    param(
        [string]$PackageName,
        [string]$Version = $null,
        [array]$Params = @(),
        [bool]$ForceInstall = $false
    )
    Write-Host "[INFO] Installing $PackageName via Winget..." -ForegroundColor Cyan
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return $false }
 
    $target = Resolve-WingetId -Name $PackageName
    if (-not $target) {
        Write-Host "[ERROR] Could not resolve Winget ID for '$PackageName'. Cannot install." -ForegroundColor Red
        return $false
    }

    try {
        $wingetArgs = @('install', '--id', $target, '--exact', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity', '--silent')
        if ($target -cmatch '^(9[A-Z0-9]{11}|XP[A-Z0-9]{12})$') { $wingetArgs += @('--source', 'msstore') }
        if ($Version) { $wingetArgs += '--version'; $wingetArgs += $Version }
        if ($ForceInstall) { $wingetArgs += '--force' }
        if ($Params.Count -gt 0) { $wingetArgs += '--override'; $wingetArgs += ($Params -join ' ') }
 
        # Capture all output streams to check for specific errors
        $output = & winget @wingetArgs 2>&1
        $exitCode = $LASTEXITCODE
        $flatOutput = ($output | Out-String)
        
        if ($exitCode -eq 0) {
            Write-Host "[OK] $PackageName installed successfully via Winget" -ForegroundColor Green
            return $true
        } elseif (Test-InstallAlreadySatisfied -Text $flatOutput -ExitCode $exitCode) {
            # Already installed and up to date: Winget answers with
            # "Found an existing package already installed ... No available upgrade found."
            # and exit code 0x8A15002B. Falling through to Choco from here used to fail with
            # MSI 1638 ("another version of this product is already installed").
            Write-Host "[OK] $PackageName is already installed (no upgrade available) - skipped" -ForegroundColor Green
            return $true
        } else {
            # Check for specific certificate or source catalog corruption error
            if ($flatOutput -match '0x8a15005e|0x80190194') {
                Write-Host "[ERROR] Winget install failed for $PackageName (Source/Network error)." -ForegroundColor Red
                Write-Host "  Attempting auto-recovery: resetting Winget source catalog..." -ForegroundColor Yellow
                & winget source reset --force 2>&1 | Out-Null
            } else {
                Write-Host "[ERROR] Winget install failed for $PackageName (Code: $exitCode)" -ForegroundColor Red
            }
            if ($output) {
                $errLines = $output | Where-Object { $_ -and $_.ToString().Trim() -ne '' } | Select-Object -Last 3
                $errLines | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            }
            return $false
        }
    } catch {
        Write-Host "[ERROR] An unexpected script error occurred while trying to install $PackageName via Winget: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Update-WingetPackage {
    param([string]$PackageName, [string]$Version = $null)
    Write-Host "[INFO] Updating $PackageName via Winget..." -ForegroundColor Cyan
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return $false }

    $target = Resolve-WingetId -Name $PackageName
    if (-not $target) {
        Write-Host "[ERROR] Could not resolve Winget ID for '$PackageName'. Cannot update." -ForegroundColor Red
        return $false
    }

    try {
        $wingetArgs = @('upgrade', '--id', $target, '--exact', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity', '--silent')
        if ($target -cmatch '^(9[A-Z0-9]{11}|XP[A-Z0-9]{12})$') { $wingetArgs += @('--source', 'msstore') }
        if ($Version) { $wingetArgs += '--version'; $wingetArgs += $Version }
        
        $output = & winget @wingetArgs 2>&1

        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] $PackageName updated successfully via Winget" -ForegroundColor Green
            return $true
        } else {
            if ($output -join ' ' -match '0x8a15005e') {
                Write-Host "[ERROR] Winget update failed for $PackageName with a certificate error (0x8a15005e)." -ForegroundColor Red
                Write-Host "  This is often caused by a network proxy/firewall or an outdated Winget client." -ForegroundColor Yellow
            } else {
                # Winget upgrade returns a non-zero exit code if no update is available (0x8A15000C)
                if ($LASTEXITCODE -eq -1978316788) {
                    Write-Host "[INFO] $PackageName is already at the latest version available via Winget." -ForegroundColor Cyan
                    return $true
                }
                if ($output -join ' ' -match '0x8a15005e|0x80190194') {
                    Write-Host "[ERROR] Winget update failed for $PackageName (Source/Network error)." -ForegroundColor Red
                    Write-Host "  Attempting auto-recovery: resetting Winget source catalog..." -ForegroundColor Yellow
                    & winget source reset --force 2>&1 | Out-Null
                } else {
                    Write-Host "[ERROR] Winget update failed for $PackageName (Code: $LASTEXITCODE)" -ForegroundColor Red
                }
            }
            if ($output) {
                $errLines = $output | Where-Object { $_ -and $_.ToString().Trim() -ne '' } | Select-Object -Last 3
                $errLines | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            }
            return $false
        }
    } catch {
        Write-Host "[ERROR] An unexpected script error occurred while trying to update $PackageName via Winget: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Uninstall-WingetPackage {
    param([string]$PackageName)
    Write-Host "[INFO] Uninstalling $PackageName via Winget..." -ForegroundColor Cyan
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return $false }

    $target = Resolve-WingetId -Name $PackageName
    if (-not $target) {
        Write-Host "[ERROR] Could not resolve Winget ID for '$PackageName'. Cannot uninstall." -ForegroundColor Red
        return $false
    }

    try {
        $wingetArgs = @('uninstall', '--id', $target, '--exact', '--accept-source-agreements', '--disable-interactivity', '--silent')
        $output = & winget @wingetArgs 2>&1

        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] $PackageName uninstalled successfully via Winget" -ForegroundColor Green
            return $true
        } else {
            if ($output -join ' ' -match '0x8a15005e') {
                Write-Host "[ERROR] Winget uninstall failed for $PackageName with a certificate error (0x8a15005e)." -ForegroundColor Red
            } else {
                Write-Host "[ERROR] Winget uninstall failed for $PackageName (Code: $LASTEXITCODE)" -ForegroundColor Red
            }
            if ($output) {
                $errLines = $output | Where-Object { $_ -and $_.ToString().Trim() -ne '' } | Select-Object -Last 3
                $errLines | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            }
            return $false
        }
    } catch {
        Write-Host "[ERROR] An unexpected script error occurred while trying to uninstall $PackageName via Winget: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Set-WingetPin {
    param([string]$PackageName)
    $target = Resolve-WingetId -Name $PackageName
    if (-not $target) {
        Write-WarningMsg "Could not resolve Winget ID for '$PackageName'. Cannot pin."
        return $false
    }
    try {
        Write-Host "  Attempting to pin '$PackageName' (ID: $target) with Winget..." -ForegroundColor Gray
        $output = & winget pin add --id $target --blocking 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] '$PackageName' pinned successfully via Winget." -ForegroundColor Green
            return $true
        } else {
            Write-WarningMsg "Failed to pin '$PackageName' with Winget (Exit code: $LASTEXITCODE)."
            $output | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            return $false
        }
    } catch {
        Write-ErrorMsg "An error occurred while trying to pin '$PackageName' with Winget: $($_.Exception.Message)"
        return $false
    }
}

function Get-PackageManagerStatus {
    param([bool]$WingetEnabled = $false)

    $status = [pscustomobject]@{
        ChocoReady    = $false
        ChocoVersion  = $null
        WingetReady   = $false
        WingetVersion = $null
    }

    Write-Host "[INFO] Checking package manager versions..." -ForegroundColor Cyan

    try {
        if (Get-Command choco -ErrorAction SilentlyContinue) {
            $v = (& choco --version 2>$null | Select-Object -First 1)
            if ($v) {
                $status.ChocoReady = $true
                $status.ChocoVersion = "$v".Trim()
                Write-Host "[OK] Chocolatey $($status.ChocoVersion)" -ForegroundColor Green
            }
        }
    } catch {}
    if (-not $status.ChocoReady) {
        Write-Host "[ERROR] Chocolatey is not available or not responding." -ForegroundColor Red
    }

    if ($WingetEnabled) {
        try {
            if (Get-Command winget -ErrorAction SilentlyContinue) {
                $v = (& winget --version 2>$null | Select-Object -First 1)
                if ($v) {
                    $status.WingetReady = $true
                    $status.WingetVersion = "$v".Trim()
                    Write-Host "[OK] Winget $($status.WingetVersion)" -ForegroundColor Green
                }
            }
        } catch {}
        if (-not $status.WingetReady) {
            Write-Host "[WARNING] Winget is not available or not responding. Falling back to Chocolatey." -ForegroundColor Yellow
        }
    }

    return $status
}

function Get-PreferredSource {
    param([string]$AppName, [bool]$UseWinget, [string]$ExplicitSource = $null)
    
    $policy = Get-PackagePolicy
    if ($policy.preferChoco -contains $AppName.ToLower()) { return 'Choco' }
    if ($policy.preferWinget -contains $AppName.ToLower()) { return 'Winget' }

    if ($ExplicitSource) {
        if ($ExplicitSource -match 'winget') { return 'Winget' }
        return 'Choco'
    }

    if (-not $UseWinget) { return 'Choco' }
    
    Write-Host "[INFO] Checking available versions..." -ForegroundColor Cyan
    $wVer = Get-RemoteWingetVersion -Name $AppName
    $cVer = Get-RemoteChocoVersion -Name $AppName

    if ($wVer -and $cVer) {
        if ((Compare-Versions $wVer $cVer) -ge 0) { return 'Winget' } else { return 'Choco' }
    } elseif ($wVer) { return 'Winget' } elseif ($cVer) { return 'Choco' }
    
    return 'Winget'
}

function Invoke-UpgradeAll {
    Write-Host "`n========================================" -ForegroundColor Magenta
    Write-Host "  System-Wide Upgrade (Hybrid)" -ForegroundColor Magenta
    Write-Host "========================================`n" -ForegroundColor Magenta

    # Load package policy to respect pinned packages
    $policy = Get-PackagePolicy
    $pinnedPackages = $policy.pinned

    Write-Host "[INFO] Phase 1/2: Upgrading Chocolatey packages..." -ForegroundColor Cyan
    $chocoArgs = @('upgrade', 'all', '-y', '--no-progress')
    if ($pinnedPackages.Count -gt 0) {
        $chocoPinned = $pinnedPackages -join ','
        $chocoArgs += "--except=$($chocoPinned)"
        Write-Host "  Excluding pinned packages: $chocoPinned" -ForegroundColor Gray
    }
    try {
        $null = & choco @chocoArgs 2>&1
    } catch {}

    Write-Host "`n[INFO] Phase 2/2: Upgrading Winget packages..." -ForegroundColor Cyan
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        $wingetArgs = @('upgrade', '--all', '--include-unknown', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity', '--silent')

        if ($pinnedPackages.Count -gt 0) {
            $excludedIds = @()
            foreach ($pkgName in $pinnedPackages) {
                # Resolve choco name to winget ID. Assumes Resolve-WingetId is available.
                $wingetId = Resolve-WingetId -Name $pkgName
                if ($wingetId) {
                    $wingetArgs += @('--exclude', $wingetId)
                    $excludedIds += $wingetId
                }
            }
            if ($excludedIds.Count -gt 0) {
                Write-Host "  Excluding pinned packages (Winget IDs): $($excludedIds -join ', ')" -ForegroundColor Gray
            }
        }

        Start-Process -FilePath "winget" -ArgumentList $wingetArgs -Wait -NoNewWindow
    }
}

Export-ModuleMember -Function Compare-Versions, Install-Chocolatey, Install-ChocoPackage, Update-ChocoPackage, Uninstall-ChocoPackage, Set-ChocoPin, Install-Winget, Install-WingetPackage, Update-WingetPackage, Uninstall-WingetPackage, Set-WingetPin, Get-PackageManagerStatus, Get-PreferredSource, Invoke-UpgradeAll
