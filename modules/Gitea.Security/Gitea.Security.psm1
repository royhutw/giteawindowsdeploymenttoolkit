Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$commonModulePath = Join-Path $PSScriptRoot '..\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $commonModulePath -ErrorAction Stop

function Resolve-GiteaSecurityPath {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or
        $Path -notmatch '^(?:[A-Za-z]:[\\/]|\\\\[^\\/]+[\\/][^\\/]+)') {
        throw 'Private key and repository paths must be absolute.'
    }

    try {
        return [System.IO.Path]::GetFullPath($Path)
    }
    catch {
        throw 'Private key and repository paths must be valid.'
    }
}

function Get-GiteaSecurityPathInfo {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $currentPath = $Path
    $leafAttributes = $null
    $isLeaf = $true
    $hasReparsePoint = $false

    while (-not [string]::IsNullOrEmpty($currentPath)) {
        try {
            $attributes = [System.IO.File]::GetAttributes($currentPath)
        }
        catch [System.IO.FileNotFoundException] {
            throw 'A required security path does not exist.'
        }
        catch [System.IO.DirectoryNotFoundException] {
            throw 'A required security path does not exist.'
        }
        catch {
            throw 'A required security path could not be inspected.'
        }

        if ($isLeaf) {
            $leafAttributes = $attributes
            $isLeaf = $false
        }

        if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            $hasReparsePoint = $true
        }

        try {
            $parent = [System.IO.Directory]::GetParent($currentPath)
        }
        catch {
            throw 'A required security path could not be inspected.'
        }

        if ($null -eq $parent -or
            [string]::Equals(
                $parent.FullName,
                $currentPath,
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
            break
        }

        $currentPath = $parent.FullName
    }

    return [pscustomobject]@{
        Attributes = $leafAttributes
        HasReparsePoint = $hasReparsePoint
    }
}

function Test-GiteaPrivateKeyLocation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$PrivateKeyPath,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$RepositoryRoot
    )

    $resolvedPrivateKeyPath = Resolve-GiteaSecurityPath -Path $PrivateKeyPath
    $resolvedRepositoryRoot = Resolve-GiteaSecurityPath -Path $RepositoryRoot

    $privateKeyInfo = Get-GiteaSecurityPathInfo -Path $resolvedPrivateKeyPath
    $repositoryInfo = Get-GiteaSecurityPathInfo -Path $resolvedRepositoryRoot

    if (($privateKeyInfo.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
        throw 'The private key path must refer to a file.'
    }
    if (($repositoryInfo.Attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
        throw 'The repository root must refer to a directory.'
    }
    if ($privateKeyInfo.HasReparsePoint -or $repositoryInfo.HasReparsePoint) {
        throw 'The private key and repository paths must not traverse reparse points.'
    }

    try {
        $isWithinRepository = Test-GiteaPathWithinRoot `
            -Path $resolvedPrivateKeyPath `
            -Root $resolvedRepositoryRoot
    }
    catch {
        throw 'Private key and repository paths could not be compared.'
    }

    if ($isWithinRepository) {
        throw 'The private key must be outside the repository.'
    }

    return [pscustomobject]@{
        PrivateKeyState = 'Present'
        IsOutsideRepository = $true
        ReparsePointFree = $true
    }
}

Export-ModuleMember -Function @(
    'Test-GiteaPrivateKeyLocation'
)
