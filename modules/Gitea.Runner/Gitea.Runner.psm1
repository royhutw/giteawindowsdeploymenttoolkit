Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$commonModulePath = Join-Path $PSScriptRoot '..\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $commonModulePath -ErrorAction Stop

function Resolve-GiteaRunnerPath {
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

function Get-GiteaRunnerPathAttributes {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    return [System.IO.File]::GetAttributes($Path)
}

function Get-GiteaRunnerDirectoryState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Description
    )

    $currentPath = $Path
    $isTarget = $true
    $targetState = 'Absent'

    while (-not [string]::IsNullOrEmpty($currentPath)) {
        $attributes = $null
        try {
            $attributes = Get-GiteaRunnerPathAttributes -Path $currentPath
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
            throw "$Description path could not be inspected."
        }

        if ($null -ne $attributes) {
            if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "$Description path traverses a reparse point."
            }

            if ($isTarget) {
                if (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
                    throw "A file exists at the $Description path."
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

                $isTarget = $false
            }
            elseif (($attributes -band [System.IO.FileAttributes]::Directory) -eq 0) {
                throw "An ancestor of the $Description path is not a directory."
            }
        }

        try {
            $parent = [System.IO.Directory]::GetParent($currentPath)
        }
        catch {
            throw "$Description path could not be inspected."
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

function Test-GiteaRunnerPathsOverlap {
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

function Test-GiteaRunnerTargetPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$RunnerPath,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$WorkDirectory,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$DataPath,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$DatabasePath
    )

    $resolvedRunnerPath = Resolve-GiteaRunnerPath -Path $RunnerPath `
        -Description 'The runner path'
    $resolvedWorkDirectory = Resolve-GiteaRunnerPath -Path $WorkDirectory `
        -Description 'The runner work directory'
    $resolvedDataPath = Resolve-GiteaRunnerPath -Path $DataPath `
        -Description 'The data path'
    $resolvedDatabasePath = Resolve-GiteaRunnerPath -Path $DatabasePath `
        -Description 'The database path'

    if (-not (Test-GiteaPathWithinRoot -Path $resolvedWorkDirectory -Root $resolvedRunnerPath)) {
        throw 'The runner work directory must be under the runner path.'
    }

    foreach ($protectedPath in @($resolvedDataPath, $resolvedDatabasePath)) {
        if ((Test-GiteaRunnerPathsOverlap -FirstPath $resolvedRunnerPath -SecondPath $protectedPath) -or
            (Test-GiteaRunnerPathsOverlap -FirstPath $resolvedWorkDirectory -SecondPath $protectedPath)) {
            throw 'The runner path and work directory must not overlap data or database paths.'
        }
    }

    $runnerPathState = Get-GiteaRunnerDirectoryState -Path $resolvedRunnerPath `
        -Description 'runner directory'
    $workDirectoryState = Get-GiteaRunnerDirectoryState -Path $resolvedWorkDirectory `
        -Description 'runner work directory'

    return [pscustomobject]@{
        RunnerPath = $resolvedRunnerPath
        RunnerPathState = $runnerPathState
        WorkDirectory = $resolvedWorkDirectory
        WorkDirectoryState = $workDirectoryState
        PathsClear = (
            $runnerPathState -ne 'NonEmpty' -and
            $workDirectoryState -ne 'NonEmpty'
        )
        ReparsePointFree = $true
    }
}

Export-ModuleMember -Function @(
    'Test-GiteaRunnerTargetPaths'
)
