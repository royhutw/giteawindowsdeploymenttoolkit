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
        [string]$ReleaseChannel = 'Stable'
    )

    return @{
        Name = 'gitea'
        Version = '1.24.0'
        ReleaseChannel = $ReleaseChannel
        Platform = 'windows'
        Architecture = 'amd64'
        Source = 'https://downloads.example.test/gitea.exe'
        FileName = 'gitea.exe'
        SHA256 = Get-TestPackageHash -Content $Content
    }
}

function Write-TestPackageManifest {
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

Describe 'Test-GiteaPackageManifest' {
    It 'accepts a pinned package manifest with complete package metadata' {
        $manifest = @{
            SchemaVersion = 2
            Packages = @((New-TestPackageMetadata -Content 'package bytes'))
        }

        $result = Test-GiteaPackageManifest -Manifest $manifest

        $result.IsValid | Should Be $true
        $result.Errors.Count | Should Be 0
    }

    It 'rejects latest versions, malformed hashes, credential-bearing URLs, and unsupported signature fields' {
        $latest = @{
            SchemaVersion = 2
            Packages = @((New-TestPackageMetadata -Content 'package bytes'))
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
        $package = New-TestPackageMetadata -Content 'package bytes'
        $manifest = @{
            SchemaVersion = 2
            Packages = @($package, $package.Clone())
        }

        $result = Test-GiteaPackageManifest -Manifest $manifest

        $result.IsValid | Should Be $false
        $result.Errors.Count | Should BeGreaterThan 0
    }

    It 'reports null package entries as invalid instead of throwing' {
        $manifest = @{
            SchemaVersion = 2
            Packages = @(,$null)
        }

        $result = Test-GiteaPackageManifest -Manifest $manifest

        $result.IsValid | Should Be $false
        $result.Errors.Count | Should BeGreaterThan 0
    }

    It 'reserves the package manifest file name' {
        $package = New-TestPackageMetadata -Content 'package bytes'
        $package.FileName = 'packages.manifest.json'
        $manifest = @{ SchemaVersion = 2; Packages = @($package) }

        (Test-GiteaPackageManifest -Manifest $manifest).IsValid | Should Be $false
    }

    It 'requires a complete approval record for pre-release packages and binds it to version and hash' {
        $package = New-TestPackageMetadata -Content 'prerelease bytes' -ReleaseChannel 'PreRelease'
        $manifest = @{ SchemaVersion = 2; Packages = @($package) }
        $missingApproval = Test-GiteaPackageManifest -Manifest $manifest
        $package.Approval = @{
            ApprovedBy = 'release-maintainer'
            ApprovedAtUtc = '2026-01-02T03:04:05Z'
            PackageVersion = '1.24.0'
            SHA256 = $package.SHA256
            Rationale = 'Required integration behavior was verified.'
        }
        $validApproval = Test-GiteaPackageManifest -Manifest $manifest
        $package.Approval.SHA256 = ('0' * 64)
        $mismatchedApproval = Test-GiteaPackageManifest -Manifest $manifest

        $missingApproval.IsValid | Should Be $false
        $validApproval.IsValid | Should Be $true
        $mismatchedApproval.IsValid | Should Be $false
    }

    It 'rejects approval records with a mismatched version, non-UTC time, or empty rationale' {
        $package = New-TestPackageMetadata -Content 'prerelease bytes' -ReleaseChannel 'PreRelease'
        $package.Approval = @{
            ApprovedBy = 'release-maintainer'
            ApprovedAtUtc = '2026-01-02T03:04:05'
            PackageVersion = '1.24.1'
            SHA256 = $package.SHA256
            Rationale = ' '
        }
        $manifest = @{ SchemaVersion = 2; Packages = @($package) }

        $result = Test-GiteaPackageManifest -Manifest $manifest

        $result.IsValid | Should Be $false
        ($result.Errors -join ' ') | Should Match 'ApprovedAtUtc|PackageVersion|Rationale'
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
    It 'copies and verifies offline packages from the authoritative manifest without rewriting it' {
        $offlineDirectory = Join-Path $TestDrive 'offline'
        $destinationDirectory = Join-Path $TestDrive 'packages'
        $manifestPath = Join-Path $TestDrive 'packages.manifest.json'
        [void](New-Item -ItemType Directory -Path $offlineDirectory)
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $content = 'offline package bytes'
        Set-TestPackageContent -Path (Join-Path $offlineDirectory 'gitea.exe') -Content $content
        $package = New-TestPackageMetadata -Content $content
        Write-TestPackageManifest -Path $manifestPath -Packages @($package)
        $manifestBefore = Get-Content -LiteralPath $manifestPath -Raw

        $first = Get-GiteaPackage -Mode Offline -ManifestPath $manifestPath -Name 'gitea' -Version '1.24.0' `
            -OfflinePackageDirectory $offlineDirectory -DestinationDirectory $destinationDirectory
        $second = Get-GiteaPackage -Mode Offline -ManifestPath $manifestPath -Name 'gitea' -Version '1.24.0' `
            -OfflinePackageDirectory $offlineDirectory -DestinationDirectory $destinationDirectory
        $manifestAfter = Get-Content -LiteralPath $manifestPath -Raw

        $first.Changed | Should Be $true
        $second.AlreadyPresent | Should Be $true
        $second.Changed | Should Be $false
        $first.ManifestPath | Should Be $manifestPath
        $manifestAfter | Should Be $manifestBefore
        (Test-Path -LiteralPath (Join-Path $destinationDirectory 'packages.manifest.json')) | Should Be $false
    }

    It 'does not leave a destination package or manifest when the offline hash is wrong' {
        $offlineDirectory = Join-Path $TestDrive 'bad-offline'
        $destinationDirectory = Join-Path $TestDrive 'bad-packages'
        $manifestPath = Join-Path $TestDrive 'bad-packages.manifest.json'
        [void](New-Item -ItemType Directory -Path $offlineDirectory)
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        Set-TestPackageContent -Path (Join-Path $offlineDirectory 'gitea.exe') -Content 'untrusted bytes'
        $package = New-TestPackageMetadata -Content 'expected bytes'
        Write-TestPackageManifest -Path $manifestPath -Packages @($package)

        $thrown = $false
        try {
            Get-GiteaPackage -Mode Offline -ManifestPath $manifestPath -Name 'gitea' -Version '1.24.0' `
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
        $manifestPath = Join-Path $TestDrive 'conflict-packages.manifest.json'
        [void](New-Item -ItemType Directory -Path $offlineDirectory)
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        Set-TestPackageContent -Path (Join-Path $offlineDirectory 'gitea.exe') -Content 'approved bytes'
        Set-TestPackageContent -Path (Join-Path $destinationDirectory 'gitea.exe') -Content 'preserve me'
        $package = New-TestPackageMetadata -Content 'approved bytes'
        Write-TestPackageManifest -Path $manifestPath -Packages @($package)

        $thrown = $false
        try {
            Get-GiteaPackage -Mode Offline -ManifestPath $manifestPath -Name 'gitea' -Version '1.24.0' `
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
        $manifestPath = Join-Path $TestDrive 'whatif-packages.manifest.json'
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $package = New-TestPackageMetadata -Content 'online package bytes'
        Write-TestPackageManifest -Path $manifestPath -Packages @($package)

        Mock Invoke-WebRequest -ModuleName Gitea.Download {
            throw 'The online download must not run during WhatIf.'
        }
        $result = Get-GiteaPackage -Mode Online -ManifestPath $manifestPath -Name 'gitea' -Version '1.24.0' `
            -DestinationDirectory $destinationDirectory -WhatIf

        $result.Planned | Should Be $true
        (Test-Path -LiteralPath (Join-Path $destinationDirectory 'gitea.exe')) | Should Be $false
        (Test-Path -LiteralPath (Join-Path $destinationDirectory 'packages.manifest.json')) | Should Be $false
        Assert-MockCalled Invoke-WebRequest -Times 0 -ModuleName Gitea.Download
    }

    It 'downloads online to a staging file before verifying and moving it' {
        $destinationDirectory = Join-Path $TestDrive 'online-packages'
        $manifestPath = Join-Path $TestDrive 'online-packages.manifest.json'
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $content = 'online package bytes'
        $package = New-TestPackageMetadata -Content $content
        Write-TestPackageManifest -Path $manifestPath -Packages @($package)

        Mock Invoke-WebRequest -ModuleName Gitea.Download {
            param($Uri, $OutFile, $UseBasicParsing, $ErrorAction)
            $encoding = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($OutFile, 'online package bytes', $encoding)
        }

        $result = Get-GiteaPackage -Mode Online -ManifestPath $manifestPath -Name 'gitea' -Version '1.24.0' `
            -DestinationDirectory $destinationDirectory

        $result.Changed | Should Be $true
        (Test-GiteaPackageFile -Path $result.Path -Package $package).IsValid | Should Be $true
        $result.ManifestPath | Should Be $manifestPath
        Assert-MockCalled Invoke-WebRequest -Times 1 -ModuleName Gitea.Download
    }

    It 'cleans up a partial staging file when online retrieval fails' {
        $destinationDirectory = Join-Path $TestDrive 'failed-online-packages'
        $manifestPath = Join-Path $TestDrive 'failed-online-packages.manifest.json'
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $package = New-TestPackageMetadata -Content 'expected online bytes'
        Write-TestPackageManifest -Path $manifestPath -Packages @($package)

        Mock Invoke-WebRequest -ModuleName Gitea.Download {
            param($Uri, $OutFile)
            [System.IO.File]::WriteAllText($OutFile, 'partial')
            throw 'request failed'
        }

        $thrown = $false
        try {
            Get-GiteaPackage -Mode Online -ManifestPath $manifestPath -Name 'gitea' -Version '1.24.0' `
                -DestinationDirectory $destinationDirectory
        }
        catch {
            $thrown = $_.Exception.Message -eq 'Online package retrieval failed.'
        }

        $thrown | Should Be $true
        (Get-ChildItem -LiteralPath $destinationDirectory -File).Count | Should Be 0
        Assert-MockCalled Invoke-WebRequest -Times 1 -ModuleName Gitea.Download
    }

    It 'validates the same manifest before either online or offline acquisition' {
        $destinationDirectory = Join-Path $TestDrive 'invalid-manifest-destination'
        $manifestPath = Join-Path $TestDrive 'invalid-manifest.json'
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        $package = New-TestPackageMetadata -Content 'expected bytes'
        $package.SHA256 = 'invalid'
        Write-TestPackageManifest -Path $manifestPath -Packages @($package)

        foreach ($mode in @('Online', 'Offline')) {
            $thrown = $false
            try {
                Get-GiteaPackage -Mode $mode -ManifestPath $manifestPath -Name 'gitea' -Version '1.24.0' `
                    -DestinationDirectory $destinationDirectory
            }
            catch {
                $thrown = $_.Exception.Message -match 'package manifest is invalid'
            }
            $thrown | Should Be $true
        }

        (Get-ChildItem -LiteralPath $destinationDirectory -File).Count | Should Be 0
    }

    It 'rejects a package version that is absent from the manifest' {
        $destinationDirectory = Join-Path $TestDrive 'missing-version-destination'
        $manifestPath = Join-Path $TestDrive 'missing-version.json'
        [void](New-Item -ItemType Directory -Path $destinationDirectory)
        Write-TestPackageManifest -Path $manifestPath -Packages @((New-TestPackageMetadata -Content 'expected bytes'))

        $thrown = $false
        try {
            Get-GiteaPackage -Mode Online -ManifestPath $manifestPath -Name 'gitea' -Version '1.25.0' `
                -DestinationDirectory $destinationDirectory
        }
        catch {
            $thrown = $_.Exception.Message -match 'does not contain exactly one entry'
        }

        $thrown | Should Be $true
    }
}

Remove-Module Gitea.Download
