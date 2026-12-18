#Requires -Version 5.1
#Requires -RunAsAdministrator
#Requires -Modules Hyper-V

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [string]$VMName,

    [string]$BaseDirectory = 'D:\Hyper-V\Virtual Hard Disks',

    [string]$ParentOSVHDPath,

    [string]$ParentDataVHDPath,

    [string]$PrivateSwitchName,

    [string]$LocalProjectPath,

    [string]$LocalPackagesPath,

    [string]$GuestAdminUserName = 'Administrator',

    [System.Management.Automation.PSCredential]$GuestCredential,

    [ValidateRange(60, 3600)]
    [int]$GuestReadyTimeoutSeconds = 900,

    [ValidateRange(60, 1800)]
    [int]$GuestShutdownTimeoutSeconds = 300
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-ExistingDirectory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Description
    )

    try {
        $resolvedPath = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
    }
    catch {
        throw "$Description does not exist or cannot be resolved."
    }

    if (-not (Test-Path -LiteralPath $resolvedPath -PathType Container)) {
        throw "$Description must be a directory."
    }

    return $resolvedPath
}

function Resolve-ReadOnlyParentVhd {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Description
    )

    try {
        $resolvedPath = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
        $file = Get-Item -LiteralPath $resolvedPath -Force -ErrorAction Stop
    }
    catch {
        throw "$Description VHDX does not exist or cannot be inspected."
    }

    if ($file.PSIsContainer -or
        ($file.Attributes -band [System.IO.FileAttributes]::ReadOnly) -eq 0) {
        throw "$Description VHDX must be a read-only file."
    }

    try {
        $null = Get-VHD -Path $resolvedPath -ErrorAction Stop
    }
    catch {
        throw "$Description VHDX is not readable by Hyper-V."
    }

    return $resolvedPath
}

function Assert-ParentVhdNotAttached {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$ParentPaths
    )

    $resolvedParents = @(
        foreach ($parentPath in $ParentPaths) {
            [System.IO.Path]::GetFullPath($parentPath)
        }
    )

    foreach ($existingVM in @(Get-VM -ErrorAction Stop)) {
        foreach ($drive in @(Get-VMHardDiskDrive -VMName $existingVM.Name -ErrorAction Stop)) {
            if ([string]::IsNullOrWhiteSpace($drive.Path)) {
                continue
            }

            $attachedPath = [System.IO.Path]::GetFullPath($drive.Path)
            foreach ($parentPath in $resolvedParents) {
                if ([string]::Equals(
                    $attachedPath,
                    $parentPath,
                    [System.StringComparison]::OrdinalIgnoreCase
                )) {
                    throw "A parent VHDX is attached to existing VM '$($existingVM.Name)'. Detach it before creating a disposable child."
                }
            }
        }
    }
}

function Copy-DirectoryContentsToSession {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath,

        [Parameter(Mandatory = $true)]
        [System.Management.Automation.Runspaces.PSSession]$Session
    )

    $items = @(Get-ChildItem -LiteralPath $SourcePath -Force -ErrorAction Stop)
    foreach ($item in $items) {
        Copy-Item -LiteralPath $item.FullName `
            -Destination $DestinationPath `
            -ToSession $Session `
            -Recurse `
            -Force `
            -ErrorAction Stop
    }
}

$identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole(
    [System.Security.Principal.WindowsBuiltInRole]::Administrator
)) {
    throw 'Open Windows PowerShell with Run as administrator.'
}

$resolvedBaseDirectory = Resolve-ExistingDirectory `
    -Path $BaseDirectory `
    -Description 'The VHDX base directory'

if ([string]::IsNullOrWhiteSpace($ParentOSVHDPath)) {
    $ParentOSVHDPath = Join-Path $resolvedBaseDirectory 'ws22seen_c.vhdx'
}
if ([string]::IsNullOrWhiteSpace($ParentDataVHDPath)) {
    $ParentDataVHDPath = Join-Path $resolvedBaseDirectory 'disposablevm_d.vhdx'
}

$resolvedOSParent = Resolve-ReadOnlyParentVhd `
    -Path $ParentOSVHDPath `
    -Description 'The operating system parent'
$resolvedDataParent = Resolve-ReadOnlyParentVhd `
    -Path $ParentDataVHDPath `
    -Description 'The data parent'

if ([string]::Equals(
    $resolvedOSParent,
    $resolvedDataParent,
    [System.StringComparison]::OrdinalIgnoreCase
)) {
    throw 'The operating system and data parent VHDX paths must be different.'
}

Assert-ParentVhdNotAttached -ParentPaths @($resolvedOSParent, $resolvedDataParent)

if ([string]::IsNullOrWhiteSpace($VMName)) {
    $VMName = 'Gitea-Test-{0}-{1}' -f `
        (Get-Date -Format 'yyyyMMdd-HHmmss'), `
        ([guid]::NewGuid().ToString('N').Substring(0, 8))
}
if ($VMName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') {
    throw 'VMName must contain only letters, digits, dot, underscore, or hyphen.'
}
if (@(Get-VM -Name $VMName -ErrorAction SilentlyContinue).Count -gt 0) {
    throw "A VM named '$VMName' already exists. Choose a new name; this script never reuses or overwrites a VM."
}

$tempRoot = Join-Path $resolvedBaseDirectory 'Temp'
$vmDirectory = Join-Path $tempRoot $VMName
$diffOSVHDPath = Join-Path $vmDirectory 'OS-Diff.vhdx'
$diffDataVHDPath = Join-Path $vmDirectory 'Data-Diff.vhdx'
$snapshotName = 'Pre-Install-Baseline'

if (Test-Path -LiteralPath $vmDirectory) {
    throw "The VM working directory already exists: '$vmDirectory'. No files were changed."
}

$resolvedProjectPath = $null
if (-not [string]::IsNullOrWhiteSpace($LocalProjectPath)) {
    $resolvedProjectPath = Resolve-ExistingDirectory `
        -Path $LocalProjectPath `
        -Description 'The local project source'
}

$resolvedPackagesPath = $null
if (-not [string]::IsNullOrWhiteSpace($LocalPackagesPath)) {
    $resolvedPackagesPath = Resolve-ExistingDirectory `
        -Path $LocalPackagesPath `
        -Description 'The local package source'
}

$resolvedSwitchName = $null
if (-not [string]::IsNullOrWhiteSpace($PrivateSwitchName)) {
    $matchingSwitches = @(Get-VMSwitch -Name $PrivateSwitchName -ErrorAction Stop)
    if ($matchingSwitches.Count -ne 1 -or $matchingSwitches[0].SwitchType -ne 'Private') {
        throw 'PrivateSwitchName must resolve to exactly one Hyper-V Private switch. External or Internal switches are rejected.'
    }

    $resolvedSwitchName = $matchingSwitches[0].Name
}

$action = 'Create read-only-parent differencing disks; create a Generation 1 VM with 2 vCPUs and 4 GB static memory; keep networking disconnected unless a Private switch is supplied; stage optional files; shut down and checkpoint.'
$target = "VM '$VMName' under '$vmDirectory'"
if (-not $PSCmdlet.ShouldProcess($target, $action)) {
    return
}

if ($null -eq $GuestCredential) {
    $GuestCredential = Get-Credential `
        -UserName $GuestAdminUserName `
        -Message 'Enter the local administrator credentials configured by the VM unattend setup.'
}
if ($null -eq $GuestCredential -or
    [string]::IsNullOrWhiteSpace($GuestCredential.UserName) -or
    $GuestCredential.Password.Length -eq 0) {
    throw 'A non-empty guest administrator credential is required.'
}

$session = $null
try {
    if (-not (Test-Path -LiteralPath $tempRoot -PathType Container)) {
        [void](New-Item -Path $tempRoot -ItemType Directory -ErrorAction Stop)
    }
    [void](New-Item -Path $vmDirectory -ItemType Directory -ErrorAction Stop)

    [void](New-VHD -Path $diffOSVHDPath `
        -ParentPath $resolvedOSParent `
        -Differencing `
        -ErrorAction Stop)
    [void](New-VHD -Path $diffDataVHDPath `
        -ParentPath $resolvedDataParent `
        -Differencing `
        -ErrorAction Stop)

    $newVMParameters = @{
        Name = $VMName
        MemoryStartupBytes = 4GB
        Generation = 1
        VHDPath = $diffOSVHDPath
        Path = $vmDirectory
        ErrorAction = 'Stop'
    }
    if ($null -ne $resolvedSwitchName) {
        $newVMParameters.SwitchName = $resolvedSwitchName
    }

    [void](New-VM @newVMParameters)
    Set-VM -Name $VMName `
        -ProcessorCount 2 `
        -StaticMemory `
        -AutomaticCheckpointsEnabled $false `
        -CheckpointType ProductionOnly `
        -ErrorAction Stop
    [void](Add-VMHardDiskDrive -VMName $VMName `
        -Path $diffDataVHDPath `
        -ErrorAction Stop)

    if ($null -eq $resolvedSwitchName) {
        Disconnect-VMNetworkAdapter -VMName $VMName -ErrorAction Stop
    }

    Start-VM -Name $VMName -ErrorAction Stop | Out-Null

    $deadline = (Get-Date).AddSeconds($GuestReadyTimeoutSeconds)
    $guestReady = $false
    $lastConnectionErrorType = 'None'
    while ((Get-Date) -lt $deadline) {
        try {
            $null = Invoke-Command -VMName $VMName `
                -Credential $GuestCredential `
                -ScriptBlock { $env:COMPUTERNAME } `
                -ErrorAction Stop
            $guestReady = $true
            break
        }
        catch {
            $lastConnectionErrorType = $_.Exception.GetType().FullName
            Start-Sleep -Seconds 5
        }
    }

    if (-not $guestReady) {
        throw "PowerShell Direct did not become ready within $GuestReadyTimeoutSeconds seconds (last error type: $lastConnectionErrorType). VM '$VMName' remains available for VMConnect troubleshooting; no cleanup or forced shutdown was attempted."
    }

    $session = New-PSSession -VMName $VMName `
        -Credential $GuestCredential `
        -ErrorAction Stop

    $guestInventory = Invoke-Command -Session $session -ScriptBlock {
        param(
            [string]$ProjectDestination,
            [string]$PackagesDestination
        )

        [void](New-Item -Path 'C:\TestWorkspace' -ItemType Directory -Force -ErrorAction Stop)
        if (-not [string]::IsNullOrWhiteSpace($ProjectDestination)) {
            [void](New-Item -Path $ProjectDestination -ItemType Directory -Force -ErrorAction Stop)
        }
        if (-not [string]::IsNullOrWhiteSpace($PackagesDestination)) {
            [void](New-Item -Path $PackagesDestination -ItemType Directory -Force -ErrorAction Stop)
        }

        [pscustomobject]@{
            ComputerName = $env:COMPUTERNAME
            OperatingSystem = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption
            Disks = @(
                Get-Disk -ErrorAction Stop |
                    Select-Object Number, FriendlyName, PartitionStyle, OperationalStatus, IsReadOnly, Size
            )
            Volumes = @(
                Get-Volume -ErrorAction Stop |
                    Select-Object DriveLetter, FileSystemLabel, FileSystem, HealthStatus, Size, SizeRemaining
            )
        }
    } -ArgumentList @(
        $(if ($null -ne $resolvedProjectPath) { 'C:\TestWorkspace\Project' } else { $null }),
        $(if ($null -ne $resolvedPackagesPath) { 'C:\TestWorkspace\Packages' } else { $null })
    ) -ErrorAction Stop

    if ($null -ne $resolvedProjectPath) {
        Copy-DirectoryContentsToSession `
            -SourcePath $resolvedProjectPath `
            -DestinationPath 'C:\TestWorkspace\Project' `
            -Session $session
    }
    if ($null -ne $resolvedPackagesPath) {
        Copy-DirectoryContentsToSession `
            -SourcePath $resolvedPackagesPath `
            -DestinationPath 'C:\TestWorkspace\Packages' `
            -Session $session
    }

    Remove-PSSession -Session $session -ErrorAction Stop
    $session = $null

    Stop-VM -Name $VMName -ErrorAction Stop
    $shutdownDeadline = (Get-Date).AddSeconds($GuestShutdownTimeoutSeconds)
    do {
        Start-Sleep -Seconds 3
        $vmState = (Get-VM -Name $VMName -ErrorAction Stop).State
    } while ($vmState -ne 'Off' -and (Get-Date) -lt $shutdownDeadline)

    if ($vmState -ne 'Off') {
        throw "The guest did not shut down within $GuestShutdownTimeoutSeconds seconds. The VM was not forcibly powered off, and no checkpoint was created."
    }

    Checkpoint-VM -Name $VMName `
        -SnapshotName $snapshotName `
        -ErrorAction Stop

    [pscustomobject]@{
        VMName = $VMName
        Generation = 1
        Memory = '4 GB static'
        ProcessorCount = 2
        Network = if ($null -eq $resolvedSwitchName) { 'Disconnected' } else { "Private switch: $resolvedSwitchName" }
        ParentOSVHD = $resolvedOSParent
        ParentDataVHD = $resolvedDataParent
        DifferencingOSVHD = $diffOSVHDPath
        DifferencingDataVHD = $diffDataVHDPath
        GuestInventory = $guestInventory
        SnapshotName = $snapshotName
        FinalState = 'Off'
    }
}
catch {
    $failureMessage = $_.Exception.Message
    Write-Error (
        "Disposable VM setup did not complete: $failureMessage " +
        "Any VM or differencing disks already created were intentionally left in place for inspection. " +
        "Do not rerun with the same VM name until you inspect them."
    )
}
finally {
    if ($null -ne $session) {
        Remove-PSSession -Session $session -ErrorAction SilentlyContinue
    }
}
