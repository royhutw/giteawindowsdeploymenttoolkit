Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$commonModulePath = Join-Path $PSScriptRoot '..\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $commonModulePath -ErrorAction Stop

function Resolve-GiteaBackupPath {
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

function Get-GiteaBackupPathAttributes {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    return [System.IO.File]::GetAttributes($Path)
}

function Get-GiteaBackupTargetState {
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
            $attributes = Get-GiteaBackupPathAttributes -Path $currentPath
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
            throw 'The backup target path could not be inspected.'
        }

        if ($null -ne $attributes) {
            if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw 'The backup target path traverses a reparse point.'
            }

            if ($isTarget) {
                if (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
                    throw 'A file exists at the backup target path.'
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
                    throw 'The backup target contents could not be inspected.'
                }
                finally {
                    if ($null -ne $enumerator) {
                        try {
                            $enumerator.Dispose()
                        }
                        catch {
                            throw 'The backup target contents could not be inspected.'
                        }
                    }
                }

                $isTarget = $false
            }
            elseif (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
                throw 'An ancestor of the backup target path is not a directory.'
            }
        }

        try {
            $parent = [System.IO.Directory]::GetParent($currentPath)
        }
        catch {
            throw 'The backup target path could not be inspected.'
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

function Test-GiteaBackupPathsOverlap {
    param(
        [Parameter(Mandatory = $true)]
        [string]$BackupPath,

        [Parameter(Mandatory = $true)]
        [string]$SourcePath
    )

    return (
        (Test-GiteaPathWithinRoot -Path $BackupPath -Root $SourcePath) -or
        (Test-GiteaPathWithinRoot -Path $SourcePath -Root $BackupPath)
    )
}

function Test-GiteaBackupTargetPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$BackupPath,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$SourcePaths
    )

    if ($null -eq $SourcePaths -or $SourcePaths.Count -eq 0) {
        throw 'At least one source path must be provided.'
    }

    $resolvedBackupPath = Resolve-GiteaBackupPath -Path $BackupPath `
        -Description 'The backup path'
    $resolvedSourcePaths = @(
        foreach ($sourcePath in $SourcePaths) {
            Resolve-GiteaBackupPath -Path $sourcePath `
                -Description 'A backup source path'
        }
    )

    foreach ($resolvedSourcePath in $resolvedSourcePaths) {
        if (Test-GiteaBackupPathsOverlap `
            -BackupPath $resolvedBackupPath `
            -SourcePath $resolvedSourcePath) {
            throw 'The backup target must not overlap any source path.'
        }
    }

    $targetState = Get-GiteaBackupTargetState -Path $resolvedBackupPath

    return [pscustomobject]@{
        BackupPath = $resolvedBackupPath
        TargetState = $targetState
        TargetClear = ($targetState -ne 'NonEmpty')
        SourcePathCount = $resolvedSourcePaths.Count
        ReparsePointFree = $true
    }
}

Export-ModuleMember -Function @(
    'Test-GiteaBackupTargetPaths'
)
