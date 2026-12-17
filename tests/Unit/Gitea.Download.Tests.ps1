$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Download\Gitea.Download.psd1'
Import-Module -Name $modulePath -Force

function Get-TestPackageHash {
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

function Set-TestPackageContent {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $encoding)
}

function New-TestPackageMetadata {
    param(
        [Parameter(Mandatory = $true)][string]$Content,
        [string]$DownloadedAtUtc
    )

    $package = @{
        Name = 'gitea'
        Version = '1.24.0'
        Platform = 'windows'
        Architecture = 'amd64'
        Source = 'https://downloads.example.test/gitea.exe'
        FileName = 'gitea.exe'
        SHA256 = Get-TestPackageHash -Content $Content
    }
    if ($PSBoundParameters.ContainsKey('DownloadedAtUtc')) {
        $package.DownloadedAtUtc = $DownloadedAtUtc
    }
    return $package
}

Describe 'Test-GiteaPackageManifest' {
    It 'accepts a pinned package manifest with complete provenance metadata' {
        $manifest = @{
            SchemaVersion = 1
            Packages = @(
                (New-TestPackageMetadata -Content 'package bytes' -DownloadedAtUtc '2026-01-02T03:04:05.0000000Z')
            )
        }

        $result = Test-GiteaPackageManifest -Manifest $manifest

        $result.IsValid | Should Be $true
        $result.Errors.Count | Should Be 0
    }

    It 'rejects latest versions, malformed hashes, credential-bearing URLs, and unsupported signature fields' {
        $latest = @{
            SchemaVersion = 1
            Packages = @(
                (New-TestPackageMetadata -Content 'package bytes' -DownloadedAtUtc '2026-01-02T03:04:05Z')
            )
        }
        $latest.Packages[0].Version = 'latest'
        $latest.Packages[0].SHA256 = 'invalid'
        $latest.Packages[0].Source = 'https://user:password@downloads.example.test/gitea.exe'
        $latest.Packages[0].Signature = 'unverified'

        $result = Test-GiteaPackageManifest -Manifest $latest

        $result.IsValid | Should Be $false
        $result.Errors.Count | Should BeGreaterThan 0
        ($result.Errors -join ' ') | Should Not Match 'password|unverified'
    }

    It 'rejects duplicate package identities and duplicate destination file names' {
        $package = New-TestPackageMetadata -Content 'package bytes' -DownloadedAtUtc '2026-01-02T03:04:05Z'
        $manifest = @{
            SchemaVersion = 1
            Packages = @($package, $package.Clone())
        }

        $result = Test-GiteaPackageManifest -Manifest $manifest

        $result.IsValid | Should Be $false
        $result.Errors.Count | Should BeGreaterThan 0
    }

    It 'reports null package entries as invalid instead of throwing' {
        $manifest = @{
            SchemaVersion = 1
            Packages = @(,$null)
        }

        $result = Test-GiteaPackageManifest -Manifest $manifest

        $result.IsValid | Should Be $false
        $result.Errors.Count | Should BeGreaterThan 0
    }

    It 'reserves the package manifest file name' {
        $package = New-TestPackageMetadata -Content 'package bytes' -DownloadedAtUtc '2026-01-02T03:04:05Z'
        $package.FileName = 'packages.manifest.json'
        $manifest = @{ SchemaVersion = 1; Packages = @($package) }

        (Test-GiteaPackageManifest -Manifest $manifest).IsValid | Should Be $false
    }

    It 'rejects download dates without an explicit UTC timezone' {
        $package = New-TestPackageMetadata -Content 'package bytes' -DownloadedAtUtc '2026-01-02T03:04:05'
        $manifest = @{ SchemaVersion = 1; Packages = @($package) }

        (Test-GiteaPackageManifest -Manifest $manifest).IsValid | Should Be $false
    }
}

Describe 'Test-GiteaPackageFile' {
    It 'compares package bytes with the pinned SHA-256' {
        $path = Join-Path $TestDrive 'package.exe'
        $content = 'verified package fixture'
        Set-TestPackageContent -Path $path -Content $content
        $package = New-TestPackageMetadata -Content $content

        $valid = Test-GiteaPackageFile -Path $path -Package $package
        $package.SHA256 = Get-TestPackageHash -Content 'different bytes'
        $invalid = Test-GiteaPackageFile -Path $path -Package $package

        $valid.IsValid | Should Be $true
        $valid.ActualSHA256 | Should Be (Get-TestPackageHash -Content $content)
        $invalid.IsValid | Should Be $false
    }
}

Describe 'Get-GiteaPackage' {
    It 'copies and verifies offline packages and records a manifest idempotently' {
        $offlineDirectory = Join-Path $TestDrive 'offline'
        $destinationDirectory = Join-Path $TestDrive 'packages'
        [void](New-Item -ItemType Directory -Path $offlineDirectory)
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $content = 'offline package bytes'
        Set-TestPackageContent -Path (Join-Path $offlineDirectory 'gitea.exe') -Content $content
        $package = New-TestPackageMetadata -Content $content -DownloadedAtUtc '2026-01-02T03:04:05Z'

        $first = Get-GiteaPackage -Mode Offline -Package $package `
            -OfflinePackageDirectory $offlineDirectory -DestinationDirectory $destinationDirectory
        $second = Get-GiteaPackage -Mode Offline -Package $package `
            -OfflinePackageDirectory $offlineDirectory -DestinationDirectory $destinationDirectory
        $manifest = Get-Content -LiteralPath $first.ManifestPath -Raw | ConvertFrom-Json
        $downloadedAt = $manifest.Packages[0].DownloadedAtUtc
        if ($downloadedAt -is [DateTime]) {
            $downloadedAtUtc = $downloadedAt.ToUniversalTime().ToString('o')
        }
        else {
            $downloadedAtUtc = [DateTimeOffset]::Parse([string]$downloadedAt).UtcDateTime.ToString('o')
        }

        $first.Changed | Should Be $true
        $second.AlreadyPresent | Should Be $true
        $second.Changed | Should Be $false
        (Test-GiteaPackageManifest -Manifest $manifest).IsValid | Should Be $true
        $downloadedAtUtc |
            Should Be ([DateTimeOffset]::Parse('2026-01-02T03:04:05Z').UtcDateTime.ToString('o'))
    }

    It 'does not leave a destination package or manifest when the offline hash is wrong' {
        $offlineDirectory = Join-Path $TestDrive 'bad-offline'
        $destinationDirectory = Join-Path $TestDrive 'bad-packages'
        [void](New-Item -ItemType Directory -Path $offlineDirectory)
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        Set-TestPackageContent -Path (Join-Path $offlineDirectory 'gitea.exe') -Content 'untrusted bytes'
        $package = New-TestPackageMetadata -Content 'expected bytes' -DownloadedAtUtc '2026-01-02T03:04:05Z'

        $thrown = $false
        try {
            Get-GiteaPackage -Mode Offline -Package $package `
                -OfflinePackageDirectory $offlineDirectory -DestinationDirectory $destinationDirectory
        }
        catch {
            $thrown = $_.Exception.Message -match 'SHA-256'
        }

        $thrown | Should Be $true
        (Test-Path -LiteralPath (Join-Path $destinationDirectory 'gitea.exe')) | Should Be $false
        (Test-Path -LiteralPath (Join-Path $destinationDirectory 'packages.manifest.json')) | Should Be $false
        (Get-Content -LiteralPath (Join-Path $offlineDirectory 'gitea.exe') -Raw) | Should Be 'untrusted bytes'
    }

    It 'preserves a conflicting existing destination file' {
        $offlineDirectory = Join-Path $TestDrive 'conflict-offline'
        $destinationDirectory = Join-Path $TestDrive 'conflict-packages'
        [void](New-Item -ItemType Directory -Path $offlineDirectory)
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        Set-TestPackageContent -Path (Join-Path $offlineDirectory 'gitea.exe') -Content 'approved bytes'
        Set-TestPackageContent -Path (Join-Path $destinationDirectory 'gitea.exe') -Content 'preserve me'
        $package = New-TestPackageMetadata -Content 'approved bytes' -DownloadedAtUtc '2026-01-02T03:04:05Z'

        $thrown = $false
        try {
            Get-GiteaPackage -Mode Offline -Package $package `
                -OfflinePackageDirectory $offlineDirectory -DestinationDirectory $destinationDirectory
        }
        catch {
            $thrown = $_.Exception.Message -match 'will not be overwritten'
        }

        $thrown | Should Be $true
        (Get-Content -LiteralPath (Join-Path $destinationDirectory 'gitea.exe') -Raw) | Should Be 'preserve me'
        (Test-Path -LiteralPath (Join-Path $destinationDirectory 'packages.manifest.json')) | Should Be $false
    }

    It 'does not download or write files during WhatIf' {
        $destinationDirectory = Join-Path $TestDrive 'whatif-packages'
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $package = New-TestPackageMetadata -Content 'online package bytes'

        Mock Invoke-WebRequest -ModuleName Gitea.Download {
            throw 'The online download must not run during WhatIf.'
        }
        $result = Get-GiteaPackage -Mode Online -Package $package `
            -DestinationDirectory $destinationDirectory -WhatIf

        $result.Planned | Should Be $true
        (Test-Path -LiteralPath (Join-Path $destinationDirectory 'gitea.exe')) | Should Be $false
        (Test-Path -LiteralPath (Join-Path $destinationDirectory 'packages.manifest.json')) | Should Be $false
        Assert-MockCalled Invoke-WebRequest -Times 0 -ModuleName Gitea.Download
    }

    It 'downloads online to a staging file before verifying and moving it' {
        $destinationDirectory = Join-Path $TestDrive 'online-packages'
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $content = 'online package bytes'
        $package = New-TestPackageMetadata -Content $content

        Mock Invoke-WebRequest -ModuleName Gitea.Download {
            param($Uri, $OutFile, $UseBasicParsing, $ErrorAction)
            $encoding = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($OutFile, 'online package bytes', $encoding)
        }

        $result = Get-GiteaPackage -Mode Online -Package $package -DestinationDirectory $destinationDirectory

        $result.Changed | Should Be $true
        (Test-GiteaPackageFile -Path $result.Path -Package $package).IsValid | Should Be $true
        (Test-Path -LiteralPath $result.ManifestPath) | Should Be $true
        Assert-MockCalled Invoke-WebRequest -Times 1 -ModuleName Gitea.Download
    }

    It 'cleans up a partial staging file when online retrieval fails' {
        $destinationDirectory = Join-Path $TestDrive 'failed-online-packages'
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $package = New-TestPackageMetadata -Content 'expected online bytes'

        Mock Invoke-WebRequest -ModuleName Gitea.Download {
            param($Uri, $OutFile)
            [System.IO.File]::WriteAllText($OutFile, 'partial')
            throw 'request failed'
        }

        $thrown = $false
        try {
            Get-GiteaPackage -Mode Online -Package $package -DestinationDirectory $destinationDirectory
        }
        catch {
            $thrown = $_.Exception.Message -eq 'Online package retrieval failed.'
        }

        $thrown | Should Be $true
        (Get-ChildItem -LiteralPath $destinationDirectory -File).Count | Should Be 0
        Assert-MockCalled Invoke-WebRequest -Times 1 -ModuleName Gitea.Download
    }
}

Remove-Module Gitea.Download
