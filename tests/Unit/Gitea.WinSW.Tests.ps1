$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.WinSW\Gitea.WinSW.psd1'
Import-Module -Name $modulePath -Force

function Get-TestWinSWHash {
    param([Parameter(Mandatory = $true)][string]$Content)

    $algorithm = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Content)
        return ([System.BitConverter]::ToString($algorithm.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $algorithm.Dispose()
    }
}

function Set-TestWinSWContent {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $encoding)
}

function New-TestWinSWPackage {
    param([Parameter(Mandatory = $true)][string]$Content)

    return @{
        Name = 'winsw'
        Version = '2.12.0'
        ReleaseChannel = 'Stable'
        Platform = 'windows'
        Architecture = 'amd64'
        Source = 'https://downloads.example.test/winsw-x64.exe'
        FileName = 'winsw-x64.exe'
        SHA256 = Get-TestWinSWHash -Content $Content
    }
}

function Write-TestWinSWManifest {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object[]]$Packages
    )

    $manifest = @{
        SchemaVersion = 2
        Packages = @($Packages)
    }
    Set-Content -LiteralPath $Path -Value (ConvertTo-Json -InputObject $manifest -Depth 10) -Encoding UTF8
}

Describe 'Install-GiteaWinSWBinary' {
    It 'stages the exact manifest file after validating its hash' {
        $manifestPath = Join-Path $TestDrive 'winsw.manifest.json'
        $packagePath = Join-Path $TestDrive 'winsw-source.exe'
        $destinationRoot = Join-Path $TestDrive 'WinSW'
        [void](New-Item -ItemType Directory -Path $destinationRoot)
        $content = 'verified WinSW fixture bytes'
        Set-TestWinSWContent -Path $packagePath -Content $content
        Write-TestWinSWManifest -Path $manifestPath -Packages @((New-TestWinSWPackage -Content $content))

        $result = Install-GiteaWinSWBinary -ManifestPath $manifestPath -PackagePath $packagePath `
            -Version '2.12.0' -DestinationRoot $destinationRoot
        $destinationPath = Join-Path (Join-Path $destinationRoot '2.12.0') 'winsw-x64.exe'

        $result.Changed | Should Be $true
        $result.AlreadyPresent | Should Be $false
        $result.Path | Should Be $destinationPath
        [System.IO.File]::ReadAllText($destinationPath) | Should Be $content
        (Get-TestWinSWHash -Content ([System.IO.File]::ReadAllText($destinationPath))) |
            Should Be (Get-TestWinSWHash -Content $content)
    }

    It 'treats a matching existing package as idempotently present' {
        $manifestPath = Join-Path $TestDrive 'idempotent.manifest.json'
        $packagePath = Join-Path $TestDrive 'idempotent-source.exe'
        $destinationRoot = Join-Path $TestDrive 'WinSW-idempotent'
        $versionDirectory = Join-Path $destinationRoot '2.12.0'
        [void](New-Item -ItemType Directory -Path $versionDirectory -Force)
        $content = 'same verified bytes'
        Set-TestWinSWContent -Path $packagePath -Content $content
        Set-TestWinSWContent -Path (Join-Path $versionDirectory 'winsw-x64.exe') -Content $content
        Write-TestWinSWManifest -Path $manifestPath -Packages @((New-TestWinSWPackage -Content $content))

        $result = Install-GiteaWinSWBinary -ManifestPath $manifestPath -PackagePath $packagePath `
            -Version '2.12.0' -DestinationRoot $destinationRoot

        $result.AlreadyPresent | Should Be $true
        $result.Changed | Should Be $false
    }

    It 'stages an explicitly selected pre-release only from a matching approved manifest entry' {
        $manifestPath = Join-Path $TestDrive 'prerelease.manifest.json'
        $packagePath = Join-Path $TestDrive 'prerelease-source.exe'
        $destinationRoot = Join-Path $TestDrive 'WinSW-prerelease'
        [void](New-Item -ItemType Directory -Path $destinationRoot)
        $content = 'approved pre-release fixture bytes'
        $package = New-TestWinSWPackage -Content $content
        $package.Version = '2.13.0-rc.1'
        $package.ReleaseChannel = 'PreRelease'
        $package.Approval = @{
            ApprovedBy = 'test-approver'
            ApprovedAtUtc = '2026-01-02T03:04:05Z'
            PackageVersion = $package.Version
            SHA256 = $package.SHA256
            Rationale = 'Fixture release for unit-test coverage.'
        }
        Set-TestWinSWContent -Path $packagePath -Content $content
        Write-TestWinSWManifest -Path $manifestPath -Packages @($package)

        $result = Install-GiteaWinSWBinary -ManifestPath $manifestPath -PackagePath $packagePath `
            -Version $package.Version -ReleaseChannel PreRelease -DestinationRoot $destinationRoot

        $result.ReleaseChannel | Should Be 'PreRelease'
        $result.Changed | Should Be $true
    }

    It 'does not overwrite a different existing destination file' {
        $manifestPath = Join-Path $TestDrive 'conflict.manifest.json'
        $packagePath = Join-Path $TestDrive 'conflict-source.exe'
        $destinationRoot = Join-Path $TestDrive 'WinSW-conflict'
        $versionDirectory = Join-Path $destinationRoot '2.12.0'
        $destinationPath = Join-Path $versionDirectory 'winsw-x64.exe'
        [void](New-Item -ItemType Directory -Path $versionDirectory -Force)
        Set-TestWinSWContent -Path $packagePath -Content 'approved source bytes'
        Set-TestWinSWContent -Path $destinationPath -Content 'pre-existing unrelated bytes'
        Write-TestWinSWManifest -Path $manifestPath -Packages @((New-TestWinSWPackage -Content 'approved source bytes'))

        $thrown = $false
        try {
            Install-GiteaWinSWBinary -ManifestPath $manifestPath -PackagePath $packagePath `
                -Version '2.12.0' -DestinationRoot $destinationRoot
        }
        catch {
            $thrown = $_.Exception.Message -match 'will not be overwritten'
        }

        $thrown | Should Be $true
        [System.IO.File]::ReadAllText($destinationPath) | Should Be 'pre-existing unrelated bytes'
    }

    It 'does not create the version directory during WhatIf' {
        $manifestPath = Join-Path $TestDrive 'whatif.manifest.json'
        $packagePath = Join-Path $TestDrive 'whatif-source.exe'
        $destinationRoot = Join-Path $TestDrive 'WinSW-whatif'
        [void](New-Item -ItemType Directory -Path $destinationRoot)
        $content = 'whatif fixture bytes'
        Set-TestWinSWContent -Path $packagePath -Content $content
        Write-TestWinSWManifest -Path $manifestPath -Packages @((New-TestWinSWPackage -Content $content))

        $result = Install-GiteaWinSWBinary -ManifestPath $manifestPath -PackagePath $packagePath `
            -Version '2.12.0' -DestinationRoot $destinationRoot -WhatIf

        $result.Planned | Should Be $true
        (Test-Path -LiteralPath (Join-Path $destinationRoot '2.12.0')) | Should Be $false
    }

    It 'rejects a package with the wrong hash before creating a destination' {
        $manifestPath = Join-Path $TestDrive 'bad-hash.manifest.json'
        $packagePath = Join-Path $TestDrive 'bad-hash-source.exe'
        $destinationRoot = Join-Path $TestDrive 'WinSW-bad-hash'
        [void](New-Item -ItemType Directory -Path $destinationRoot)
        Set-TestWinSWContent -Path $packagePath -Content 'actual unapproved bytes'
        Write-TestWinSWManifest -Path $manifestPath -Packages @((New-TestWinSWPackage -Content 'expected approved bytes'))

        $thrown = $false
        try {
            Install-GiteaWinSWBinary -ManifestPath $manifestPath -PackagePath $packagePath `
                -Version '2.12.0' -DestinationRoot $destinationRoot
        }
        catch {
            $thrown = $_.Exception.Message -match 'does not match'
        }

        $thrown | Should Be $true
        (Test-Path -LiteralPath (Join-Path $destinationRoot '2.12.0')) | Should Be $false
    }

    It 'rejects an invalid manifest without exposing its contents' {
        $manifestPath = Join-Path $TestDrive 'invalid.manifest.json'
        $packagePath = Join-Path $TestDrive 'invalid-source.exe'
        $destinationRoot = Join-Path $TestDrive 'WinSW-invalid'
        [void](New-Item -ItemType Directory -Path $destinationRoot)
        $content = 'invalid manifest fixture'
        Set-TestWinSWContent -Path $packagePath -Content $content
        $package = New-TestWinSWPackage -Content $content
        $package.UnexpectedField = 'fixture-marker'
        Write-TestWinSWManifest -Path $manifestPath -Packages @($package)

        $thrownMessage = $null
        try {
            Install-GiteaWinSWBinary -ManifestPath $manifestPath -PackagePath $packagePath `
                -Version '2.12.0' -DestinationRoot $destinationRoot
        }
        catch {
            $thrownMessage = $_.Exception.Message
        }

        $thrownMessage | Should Match 'manifest could not be validated'
        $thrownMessage | Should Not Match 'fixture-marker'
        (Test-Path -LiteralPath (Join-Path $destinationRoot '2.12.0')) | Should Be $false
    }

    It 'rejects unsafe version directory names' {
        $thrown = $false
        try {
            Install-GiteaWinSWBinary -ManifestPath (Join-Path $TestDrive 'unused.json') `
                -PackagePath (Join-Path $TestDrive 'unused.exe') -Version '..\outside' `
                -DestinationRoot (Join-Path $TestDrive 'WinSW-unsafe')
        }
        catch {
            $thrown = $_.Exception.Message -match 'safe directory name'
        }

        $thrown | Should Be $true
    }
}
