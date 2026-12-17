Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$commonModulePath = Join-Path $PSScriptRoot '..\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $commonModulePath -ErrorAction Stop

function Resolve-GiteaDatabasePath {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$PathDescription
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or
        -not [System.Text.RegularExpressions.Regex]::IsMatch(
            $Path,
            '^(?:[A-Za-z]:[\\/]|\\\\[^\\/]+[\\/][^\\/]+)'
        )) {
        throw "$PathDescription must be an absolute path."
    }

    try {
        return [System.IO.Path]::GetFullPath($Path)
    }
    catch {
        throw "$PathDescription is invalid."
    }
}

function Assert-GiteaDatabaseDirectory {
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
        throw "$Description must already exist."
    }
    catch [System.IO.DirectoryNotFoundException] {
        throw "$Description must already exist."
    }
    catch {
        throw "$Description could not be inspected."
    }

    if (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
        throw "$Description must identify a directory."
    }
}

function Test-GiteaSQLiteDatabasePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$DatabaseDirectory,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$DatabaseFilePath
    )

    $resolvedDirectory = Resolve-GiteaDatabasePath -Path $DatabaseDirectory `
        -PathDescription 'The database directory'
    $resolvedFilePath = Resolve-GiteaDatabasePath -Path $DatabaseFilePath `
        -PathDescription 'The SQLite database file path'

    Assert-GiteaDatabaseDirectory -Path $resolvedDirectory -Description 'The database directory'

    if ([string]::Equals(
        $resolvedDirectory.TrimEnd('\', '/'),
        $resolvedFilePath.TrimEnd('\', '/'),
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
        throw 'The SQLite database file path must identify a file inside the database directory.'
    }

    if (-not (Test-GiteaPathWithinRoot -Path $resolvedFilePath -Root $resolvedDirectory)) {
        throw 'The SQLite database file path must be inside the database directory.'
    }

    if ([string]::IsNullOrEmpty([System.IO.Path]::GetFileName($resolvedFilePath))) {
        throw 'The SQLite database file path must identify a file.'
    }

    $fileParent = [System.IO.Path]::GetDirectoryName($resolvedFilePath)
    if ([string]::IsNullOrEmpty($fileParent)) {
        throw 'The SQLite database file parent directory must already exist.'
    }
    Assert-GiteaDatabaseDirectory -Path $fileParent `
        -Description 'The SQLite database file parent directory'

    $targetExists = $true
    try {
        $attributes = [System.IO.File]::GetAttributes($resolvedFilePath)
    }
    catch [System.IO.FileNotFoundException] {
        $targetExists = $false
    }
    catch [System.IO.DirectoryNotFoundException] {
        $targetExists = $false
    }
    catch {
        throw 'The SQLite database target could not be inspected.'
    }

    if ($targetExists -and
        ($attributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
        throw 'A directory exists at the SQLite database file path.'
    }

    return [pscustomobject]@{
        DatabaseDirectory = $resolvedDirectory
        DatabaseFilePath = $resolvedFilePath
        TargetExists = $targetExists
        TargetState = if ($targetExists) { 'ExistingTarget' } else { 'Absent' }
    }
}

Export-ModuleMember -Function @(
    'Test-GiteaSQLiteDatabasePath'
)
