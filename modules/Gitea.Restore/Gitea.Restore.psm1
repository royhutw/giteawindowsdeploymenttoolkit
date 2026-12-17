Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$commonModulePath = Join-Path $PSScriptRoot '..\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $commonModulePath -ErrorAction Stop

function Resolve-GiteaRestorePath {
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

function Get-GiteaRestorePathAttributes {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    return [System.IO.File]::GetAttributes($Path)
}

function Get-GiteaRestoreTargetState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $currentPath = $Path
    $isTarget = $true
    $targetState = 'Absent'

    while (-not [string]::IsNullOrEmpty($currentPath)) {
        $attributes = $null
        try {
            $attributes = Get-GiteaRestorePathAttributes -Path $currentPath
        }
        catch [System.IO.FileNotFoundException] {
            if ($isTarget) {
                $isTarget = $false
            }
        }
        catch [System.IO.DirectoryNotFoundException] {
            if ($isTarget) {
                $isTarget = $false
            }
        }
        catch {
            throw 'A restore target path could not be inspected.'
        }

        if ($null -ne $attributes) {
            if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw 'A restore target path traverses a reparse point.'
            }

            if ($isTarget) {
                if (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
                    throw 'A file exists at a restore target path.'
                }

                $enumerator = $null
                try {
                    $enumerator = [System.IO.Directory]::EnumerateFileSystemEntries(
                        $Path
                    ).GetEnumerator()
                    if ($enumerator.MoveNext()) {
                        $targetState = 'NonEmpty'
                    }
                    else {
                        $targetState = 'Empty'
                    }
                }
                catch {
                    throw 'A restore target directory could not be inspected.'
                }
                finally {
                    if ($null -ne $enumerator) {
                        try {
                            $enumerator.Dispose()
                        }
                        catch {
                            throw 'A restore target directory could not be inspected.'
                        }
                    }
                }

                $isTarget = $false
            }
            elseif (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
                throw 'An ancestor of a restore target path is not a directory.'
            }
        }

        try {
            $parent = [System.IO.Directory]::GetParent($currentPath)
        }
        catch {
            throw 'A restore target path could not be inspected.'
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

    return $targetState
}

function Test-GiteaRestorePathsOverlap {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FirstPath,

        [Parameter(Mandatory = $true)]
        [string]$SecondPath
    )

    return (
        (Test-GiteaPathWithinRoot -Path $FirstPath -Root $SecondPath) -or
        (Test-GiteaPathWithinRoot -Path $SecondPath -Root $FirstPath)
    )
}

function Test-GiteaRestoreTargetPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$TargetPaths,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$ProtectedPaths
    )

    if ($null -eq $TargetPaths -or $TargetPaths.Count -eq 0) {
        throw 'At least one restore target path must be provided.'
    }
    if ($null -eq $ProtectedPaths -or $ProtectedPaths.Count -eq 0) {
        throw 'At least one protected path must be provided.'
    }

    $resolvedTargetPaths = @(
        foreach ($targetPath in $TargetPaths) {
            Resolve-GiteaRestorePath -Path $targetPath `
                -Description 'A restore target path'
        }
    )
    $resolvedProtectedPaths = @(
        foreach ($protectedPath in $ProtectedPaths) {
            Resolve-GiteaRestorePath -Path $protectedPath `
                -Description 'A protected path'
        }
    )

    for ($targetIndex = 0; $targetIndex -lt $resolvedTargetPaths.Count; $targetIndex++) {
        for ($otherIndex = $targetIndex + 1; $otherIndex -lt $resolvedTargetPaths.Count; $otherIndex++) {
            if (Test-GiteaRestorePathsOverlap `
                -FirstPath $resolvedTargetPaths[$targetIndex] `
                -SecondPath $resolvedTargetPaths[$otherIndex]) {
                throw 'Restore target paths must not overlap each other.'
            }
        }

        foreach ($protectedPath in $resolvedProtectedPaths) {
            if (Test-GiteaRestorePathsOverlap `
                -FirstPath $resolvedTargetPaths[$targetIndex] `
                -SecondPath $protectedPath) {
                throw 'A restore target path must not overlap a protected path.'
            }
        }
    }

    $targetResults = @(
        foreach ($resolvedTargetPath in $resolvedTargetPaths) {
            $targetState = Get-GiteaRestoreTargetState -Path $resolvedTargetPath
            [pscustomobject]@{
                Path = $resolvedTargetPath
                State = $targetState
                Clear = ($targetState -ne 'NonEmpty')
            }
        }
    )

    return [pscustomobject]@{
        Targets = [object[]]$targetResults
        TargetCount = $targetResults.Count
        ProtectedPathCount = $resolvedProtectedPaths.Count
        TargetsClear = (@($targetResults | Where-Object { -not $_.Clear }).Count -eq 0)
        ReparsePointFree = $true
    }
}

Export-ModuleMember -Function @(
    'Test-GiteaRestoreTargetPaths'
)
