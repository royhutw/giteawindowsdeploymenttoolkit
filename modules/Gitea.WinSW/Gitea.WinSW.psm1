Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$commonModulePath = Join-Path $PSScriptRoot '..\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $commonModulePath -ErrorAction Stop
$downloadModulePath = Join-Path $PSScriptRoot '..\Gitea.Download\Gitea.Download.psd1'
Import-Module -Name $downloadModulePath -ErrorAction Stop

function Resolve-GiteaWinSWPath {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Description
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or
        -not [System.Text.RegularExpressions.Regex]::IsMatch(
            $Path,
            '^(?:[A-Za-z]:[\\/]|\\\\[^\\/]+[\\/][^\\/]+)'
        )) {
        throw "$Description must be an absolute Windows path."
    }

    try {
        return Resolve-GiteaPath -Path $Path
    }
    catch {
        throw "$Description is invalid."
    }
}

function Get-GiteaWinSWPathAttributes {
    param([Parameter(Mandatory = $true)][string]$Path)

    try {
        return [System.IO.File]::GetAttributes($Path)
    }
    catch [System.IO.FileNotFoundException] {
        return $null
    }
    catch [System.IO.DirectoryNotFoundException] {
        return $null
    }
    catch {
        throw 'A WinSW path could not be inspected.'
    }
}

function Assert-GiteaWinSWDirectoryPath {
    param([Parameter(Mandatory = $true)][string]$Path)

    $currentPath = $Path
    while (-not [string]::IsNullOrWhiteSpace($currentPath)) {
        $attributes = Get-GiteaWinSWPathAttributes -Path $currentPath
        if ($null -ne $attributes) {
            if (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
                throw 'A file exists in the WinSW destination path.'
            }
            if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw 'The WinSW destination path contains a reparse point.'
            }
        }

        $parent = [System.IO.Directory]::GetParent($currentPath)
        if ($null -eq $parent -or
            [string]::Equals($parent.FullName, $currentPath, [System.StringComparison]::OrdinalIgnoreCase)) {
            break
        }
        $currentPath = $parent.FullName
    }
}

function Get-GiteaWinSWPropertyValue {
    param(
        [Parameter(Mandatory = $true)]
        [object]$Object,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if ($Object -is [System.Collections.IDictionary]) {
        foreach ($key in $Object.Keys) {
            if ([string]::Equals([string]$key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
                return ,$Object[$key]
            }
        }

        return $null
    }

    $property = $Object.PSObject.Properties[$Name]
    if ($null -ne $property) {
        return ,$property.Value
    }

    return $null
}

function Test-GiteaWinSWVersionPathSegment {
    param([Parameter(Mandatory = $true)][string]$Version)

    if ([string]::IsNullOrWhiteSpace($Version) -or $Version.Length -gt 128 -or
        $Version -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]*$' -or
        $Version -match '[.]$' -or $Version -in @('.', '..') -or
        $Version -match '^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)') {
        return $false
    }

    return $true
}

function Get-GiteaWinSWManifestEntry {
    param(
        [Parameter(Mandatory = $true)]
        [object]$Manifest,

        [Parameter(Mandatory = $true)]
        [string]$Version,

        [Parameter(Mandatory = $true)]
        [string]$ReleaseChannel
    )

    $matchingEntries = @(
        foreach ($entry in $Manifest.Packages) {
            if ([string]::Equals(
                [string](Get-GiteaWinSWPropertyValue -Object $entry -Name 'Name'),
                'winsw',
                [System.StringComparison]::OrdinalIgnoreCase
            ) -and
            [string]::Equals(
                [string](Get-GiteaWinSWPropertyValue -Object $entry -Name 'Version'),
                $Version,
                [System.StringComparison]::Ordinal
            ) -and
            [string]::Equals(
                [string](Get-GiteaWinSWPropertyValue -Object $entry -Name 'ReleaseChannel'),
                $ReleaseChannel,
                [System.StringComparison]::OrdinalIgnoreCase
            ) -and
            [string]::Equals(
                [string](Get-GiteaWinSWPropertyValue -Object $entry -Name 'Platform'),
                'windows',
                [System.StringComparison]::OrdinalIgnoreCase
            ) -and
            [string]::Equals(
                [string](Get-GiteaWinSWPropertyValue -Object $entry -Name 'Architecture'),
                'amd64',
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
                $entry
            }
        }
    )

    if ($matchingEntries.Count -ne 1) {
        throw 'The package manifest does not contain exactly one matching Windows amd64 WinSW entry.'
    }

    return $matchingEntries[0]
}

function Install-GiteaWinSWBinary {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ManifestPath,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$PackagePath,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Version,

        [ValidateSet('Stable', 'PreRelease')]
        [string]$ReleaseChannel = 'Stable',

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$DestinationRoot
    )

    if (-not (Test-GiteaWinSWVersionPathSegment -Version $Version)) {
        throw 'WinSW Version is not a safe directory name.'
    }

    $resolvedManifestPath = Resolve-GiteaWinSWPath -Path $ManifestPath `
        -Description 'The package manifest path'
    $resolvedPackagePath = Resolve-GiteaWinSWPath -Path $PackagePath `
        -Description 'The package path'
    $resolvedDestinationRoot = Resolve-GiteaWinSWPath -Path $DestinationRoot `
        -Description 'The WinSW destination root'

    try {
        $manifest = Import-GiteaPackageManifest -Path $resolvedManifestPath
    }
    catch {
        throw 'The WinSW package manifest could not be validated.'
    }

    $packageEntry = Get-GiteaWinSWManifestEntry -Manifest $manifest `
        -Version $Version -ReleaseChannel $ReleaseChannel

    $packageAttributes = Get-GiteaWinSWPathAttributes -Path $resolvedPackagePath
    if ($null -eq $packageAttributes -or
        ($packageAttributes -band [System.IO.FileAttributes]::Directory) -ne 0 -or
        ($packageAttributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'The WinSW package path must identify an existing regular file.'
    }

    try {
        $sourceValidation = Test-GiteaPackageFile -Path $resolvedPackagePath -Package $packageEntry
    }
    catch {
        throw 'The WinSW package file could not be verified.'
    }
    if (-not $sourceValidation.IsValid) {
        throw 'The WinSW package file does not match the selected manifest entry.'
    }

    $versionDirectory = Join-Path $resolvedDestinationRoot $Version
    $fileName = [string](Get-GiteaWinSWPropertyValue -Object $packageEntry -Name 'FileName')
    $destinationPath = Join-Path $versionDirectory $fileName
    Assert-GiteaWinSWDirectoryPath -Path $resolvedDestinationRoot
    Assert-GiteaWinSWDirectoryPath -Path $versionDirectory

    $destinationAttributes = Get-GiteaWinSWPathAttributes -Path $destinationPath
    if ($null -ne $destinationAttributes -and
        ($destinationAttributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
        throw 'A directory exists at the WinSW binary destination path.'
    }
    if ($null -ne $destinationAttributes) {
        if (($destinationAttributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw 'The WinSW binary destination is a reparse point.'
        }
        try {
            $existingValidation = Test-GiteaPackageFile -Path $destinationPath -Package $packageEntry
        }
        catch {
            throw 'The existing WinSW binary could not be verified.'
        }
        if (-not $existingValidation.IsValid) {
            throw 'A different file already exists at the WinSW binary destination; it will not be overwritten.'
        }

        return [pscustomobject]@{
            Name = 'winsw'
            Version = $Version
            ReleaseChannel = $ReleaseChannel
            Path = $destinationPath
            SHA256 = $existingValidation.ActualSHA256
            ManifestPath = $resolvedManifestPath
            AlreadyPresent = $true
            Planned = $false
            Changed = $false
        }
    }

    if (-not $PSCmdlet.ShouldProcess($destinationPath, 'Stage verified WinSW package binary')) {
        return [pscustomobject]@{
            Name = 'winsw'
            Version = $Version
            ReleaseChannel = $ReleaseChannel
            Path = $destinationPath
            SHA256 = [string](Get-GiteaWinSWPropertyValue -Object $packageEntry -Name 'SHA256')
            ManifestPath = $resolvedManifestPath
            AlreadyPresent = $false
            Planned = $true
            Changed = $false
        }
    }

    try {
        [void][System.IO.Directory]::CreateDirectory($versionDirectory)
    }
    catch {
        throw 'The WinSW version directory could not be created.'
    }

    $temporaryPath = Join-Path $versionDirectory ([System.IO.Path]::GetRandomFileName())
    while ([System.IO.File]::Exists($temporaryPath) -or [System.IO.Directory]::Exists($temporaryPath)) {
        $temporaryPath = Join-Path $versionDirectory ([System.IO.Path]::GetRandomFileName())
    }

    try {
        try {
            [System.IO.File]::Copy($resolvedPackagePath, $temporaryPath, $false)
        }
        catch {
            throw 'The WinSW package could not be staged.'
        }

        try {
            $stagedValidation = Test-GiteaPackageFile -Path $temporaryPath -Package $packageEntry
        }
        catch {
            throw 'The staged WinSW package could not be verified.'
        }
        if (-not $stagedValidation.IsValid) {
            throw 'The staged WinSW package does not match the manifest SHA-256.'
        }

        try {
            [System.IO.File]::Move($temporaryPath, $destinationPath)
        }
        catch {
            throw 'The WinSW binary destination changed during staging; no existing file was overwritten.'
        }

        return [pscustomobject]@{
            Name = 'winsw'
            Version = $Version
            ReleaseChannel = $ReleaseChannel
            Path = $destinationPath
            SHA256 = $stagedValidation.ActualSHA256
            ManifestPath = $resolvedManifestPath
            AlreadyPresent = $false
            Planned = $false
            Changed = $true
        }
    }
    finally {
        if ([System.IO.File]::Exists($temporaryPath)) {
            try {
                [System.IO.File]::Delete($temporaryPath)
            }
            catch {
                throw 'The temporary WinSW staging file could not be removed.'
            }
        }
    }
}

Export-ModuleMember -Function @(
    'Install-GiteaWinSWBinary'
)
