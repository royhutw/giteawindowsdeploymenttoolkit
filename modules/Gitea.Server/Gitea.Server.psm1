Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$commonModulePath = Join-Path $PSScriptRoot '..\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $commonModulePath -ErrorAction Stop

function Resolve-GiteaServerPath {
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
        throw "$Description must be an absolute path."
    }

    try {
        return [System.IO.Path]::GetFullPath($Path)
    }
    catch {
        throw "$Description is invalid."
    }
}

function Get-GiteaServerDirectoryState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Description
    )

    try {
        $attributes = [System.IO.File]::GetAttributes($Path)
    }
    catch [System.IO.FileNotFoundException] {
        return 'Absent'
    }
    catch [System.IO.DirectoryNotFoundException] {
        return 'Absent'
    }
    catch {
        throw "$Description could not be inspected."
    }

    if (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
        throw "A file exists at the $Description path."
    }
    if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "The $Description path is a reparse point."
    }

    $enumerator = $null
    try {
        $enumerator = [System.IO.Directory]::EnumerateFileSystemEntries($Path).GetEnumerator()
        if ($enumerator.MoveNext()) {
            return 'NonEmpty'
        }

        return 'Empty'
    }
    catch {
        throw "$Description contents could not be inspected."
    }
    finally {
        if ($null -ne $enumerator) {
            try {
                $enumerator.Dispose()
            }
            catch {
                throw "$Description contents could not be inspected."
            }
        }
    }
}

function Get-GiteaServerListeningTcpPorts {
    try {
        $properties = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties()
        $listeners = @($properties.GetActiveTcpListeners())
        return [int[]]@($listeners | ForEach-Object { $_.Port })
    }
    catch {
        throw 'Local TCP listeners could not be inspected.'
    }
}

function Test-GiteaServerTargetPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$ServerPath,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$DataPath
    )

    $resolvedServerPath = Resolve-GiteaServerPath -Path $ServerPath `
        -Description 'The server path'
    $resolvedDataPath = Resolve-GiteaServerPath -Path $DataPath `
        -Description 'The data path'

    if ((Test-GiteaPathWithinRoot -Path $resolvedServerPath -Root $resolvedDataPath) -or
        (Test-GiteaPathWithinRoot -Path $resolvedDataPath -Root $resolvedServerPath)) {
        throw 'The server and data paths must not overlap.'
    }

    $serverPathState = Get-GiteaServerDirectoryState -Path $resolvedServerPath `
        -Description 'server directory'
    $dataPathState = Get-GiteaServerDirectoryState -Path $resolvedDataPath `
        -Description 'data directory'

    return [pscustomobject]@{
        ServerPath = $resolvedServerPath
        ServerPathState = $serverPathState
        DataPath = $resolvedDataPath
        DataPathState = $dataPathState
        PathsClear = ($serverPathState -ne 'NonEmpty' -and $dataPathState -ne 'NonEmpty')
    }
}

function Test-GiteaServerTcpPort {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 65535)]
        [int]$Port
    )

    try {
        $listeningPorts = @(Get-GiteaServerListeningTcpPorts)
    }
    catch {
        throw 'Local TCP listeners could not be inspected.'
    }
    $conflictCount = @($listeningPorts | Where-Object { $_ -eq $Port }).Count

    return [pscustomobject]@{
        Port = $Port
        IsAvailable = ($conflictCount -eq 0)
        ConflictingListenerCount = $conflictCount
    }
}

Export-ModuleMember -Function @(
    'Test-GiteaServerTargetPaths'
    'Test-GiteaServerTcpPort'
)
