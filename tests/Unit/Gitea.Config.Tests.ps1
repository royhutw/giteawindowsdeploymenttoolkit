$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Config\Gitea.Config.psd1'
$examplePath = Join-Path $PSScriptRoot '..\..\config\config.example.psd1'
Import-Module -Name $modulePath -Force

function Get-ValidTestConfiguration {
    $configuration = Import-PowerShellDataFile -LiteralPath $examplePath
    $configuration.Gitea.Version = '1.24.0'
    $configuration.PostgreSQL.Version = '16.4'
    $configuration.Runner.Version = '0.2.11'
    $configuration.WinSW.Version = '2.12.0'
    return $configuration
}

function New-TestPackageEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Version,
        [Parameter(Mandatory = $true)][string]$FileName,
        [string]$ReleaseChannel = 'Stable'
    )

    return @{
        Name = $Name
        Version = $Version
        ReleaseChannel = $ReleaseChannel
        Platform = 'windows'
        Architecture = 'amd64'
        Source = "https://downloads.example.test/$FileName"
        FileName = $FileName
        SHA256 = ('a' * 64)
    }
}

function Get-ValidTestPackageManifest {
    return @{
        SchemaVersion = 2
        Packages = @(
            (New-TestPackageEntry -Name 'gitea' -Version '1.24.0' -FileName 'gitea.exe')
            (New-TestPackageEntry -Name 'runner' -Version '0.2.11' -FileName 'runner.exe')
            (New-TestPackageEntry -Name 'postgresql' -Version '16.4' -FileName 'postgresql-installer.exe')
            (New-TestPackageEntry -Name 'winsw' -Version '2.12.0' -FileName 'winsw.exe')
        )
    }
}

function Write-TestPackageManifest {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object]$Manifest
    )

    Set-Content -LiteralPath $Path -Value (ConvertTo-Json -InputObject $Manifest -Depth 10) -Encoding UTF8
}

Describe 'Test-GiteaConfiguration' {
    It 'accepts a complete configuration with explicitly pinned versions' {
        $configuration = Get-ValidTestConfiguration

        $result = Test-GiteaConfiguration -Configuration $configuration

        $result.IsValid | Should Be $true
        $result.Errors.Count | Should Be 0
    }

    It 'requires selected versions to match the authoritative package manifest' {
        $configuration = Get-ValidTestConfiguration
        $manifest = Get-ValidTestPackageManifest
        $result = Test-GiteaConfiguration -Configuration $configuration -PackageManifest $manifest

        $result.IsValid | Should Be $true
        $result.Errors.Count | Should Be 0

        $configuration.WinSW.Version = '2.13.0'
        $mismatched = Test-GiteaConfiguration -Configuration $configuration -PackageManifest $manifest
        $mismatched.IsValid | Should Be $false
        (@($mismatched.Errors | Where-Object { $_.Path -eq 'WinSW.Version' })).Count | Should Be 1
    }

    It 'requires a matching approval record for a pre-release manifest selection' {
        $configuration = Get-ValidTestConfiguration
        $configuration.WinSW.ReleaseChannel = 'PreRelease'
        $manifest = Get-ValidTestPackageManifest
        $winsw = $manifest.Packages | Where-Object { $_.Name -eq 'winsw' }
        $winsw.ReleaseChannel = 'PreRelease'
        $winsw.Approval = @{
            ApprovedBy = 'release-maintainer'
            ApprovedAtUtc = '2026-01-02T03:04:05Z'
            PackageVersion = '2.12.0'
            SHA256 = $winsw.SHA256
            Rationale = 'Pinned package passed the required disposable VM verification.'
        }

        $approved = Test-GiteaConfiguration -Configuration $configuration -PackageManifest $manifest
        $approved.IsValid | Should Be $true

        $winsw.Approval.SHA256 = ('b' * 64)
        $unapproved = Test-GiteaConfiguration -Configuration $configuration -PackageManifest $manifest
        $unapproved.IsValid | Should Be $false
        (@($unapproved.Errors | Where-Object { $_.Path -eq 'Download.ManifestPath' })).Count | Should Be 1
    }

    It 'accepts SQLite configuration without PostgreSQL connection or service settings' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Database.Engine = 'SQLite'
        foreach ($name in @('Host', 'Port', 'Name', 'User')) {
            $configuration.Database.Remove($name)
        }
        $configuration.Remove('PostgreSQL')
        $configuration.Accounts.PostgreSQLService.Enabled = $false

        $result = Test-GiteaConfiguration -Configuration $configuration

        $result.IsValid | Should Be $true
        $result.Errors.Count | Should Be 0
    }

    It 'warns when a service password is configured never to expire' {
        $configuration = Get-ValidTestConfiguration

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Warnings | Where-Object { $_.Path -eq 'Accounts.GiteaService.PasswordNeverExpires' })).Count | Should Be 1
    }

    It 'warns when enabled backups are not encrypted' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Backup.Encrypt = $false

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Warnings | Where-Object { $_.Path -eq 'Backup.Encrypt' })).Count | Should Be 1
    }

    It 'reports missing required values without throwing' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Gitea.Remove('HttpPort')

        $result = Test-GiteaConfiguration -Configuration $configuration

        $result.IsValid | Should Be $false
        (@($result.Errors | Where-Object { $_.Path -eq 'Gitea.HttpPort' })).Count | Should Be 1
    }

    It 'reports invalid root objects without throwing' {
        $result = Test-GiteaConfiguration -Configuration @{}

        $result.IsValid | Should Be $false
        $result.Errors.Count | Should BeGreaterThan 0
    }

    It 'rejects a value with the wrong type' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Download.VerifyHash = 'true'

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Download.VerifyHash' })).Count | Should Be 1
    }

    It 'rejects placeholder and latest package versions' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Gitea.Version = 'latest'

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Gitea.Version' })).Count | Should Be 1
    }

    It 'rejects PostgreSQL superuser credentials and non-loopback single-host listeners' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Database.User = 'postgres'
        $configuration.PostgreSQL.ListenAddress = '0.0.0.0'

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Database.User' })).Count | Should Be 1
        (@($result.Errors | Where-Object { $_.Path -eq 'PostgreSQL.ListenAddress' })).Count | Should Be 1
    }

    It 'rejects a non-loopback PostgreSQL host in SingleHost mode' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Database.Host = 'db.example.local'

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Database.Host' })).Count | Should Be 1
    }

    It 'rejects port and path conflicts' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Gitea.HttpPort = $configuration.Database.Port
        $configuration.Firewall.HttpPort = $configuration.Gitea.HttpPort
        $configuration.Paths.Data = $configuration.Paths.Server

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Database.Port' })).Count | Should Be 1
        (@($result.Errors | Where-Object { $_.Path -eq 'Paths.Data' })).Count | Should Be 1
    }

    It 'rejects a service path that equals the installation root' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Paths.Server = $configuration.Paths.Root

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Paths.Server' })).Count | Should Be 1
    }

    It 'rejects unknown and secret-bearing fields without echoing their values' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Admin.Password = $null

        $result = Test-GiteaConfiguration -Configuration $configuration

        $result.IsValid | Should Be $false
        (@($result.Errors | Where-Object { $_.Path -eq 'Admin.Password' })).Count | Should BeGreaterThan 0
    }

    It 'requires offline package input and matching TLS and URL schemes' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Download.Mode = 'Offline'
        $configuration.TLS.Mode = 'HTTPS'

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Download.OfflinePackagePath' })).Count | Should Be 1
        (@($result.Errors | Where-Object { $_.Path -eq 'TLS.CertificatePath' })).Count | Should Be 1
        (@($result.Errors | Where-Object { $_.Path -eq 'Gitea.RootUrl' })).Count | Should Be 1
    }

    It 'requires a Windows host label for a local Runner' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Runner.Labels = @('windows')

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Runner.Labels' })).Count | Should Be 1
    }

    It 'rejects Linux labels on a Windows Host Runner' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Runner.Labels = @('windows-host', 'ubuntu-latest')

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Runner.Labels' })).Count | Should Be 1
    }

    It 'requires distinct enabled service account and service names' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Accounts.RunnerService.UserName = $configuration.Accounts.GiteaService.UserName
        $configuration.Service.Runner.ServiceName = $configuration.Service.Gitea.ServiceName

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Accounts.RunnerService.UserName' })).Count | Should Be 1
        (@($result.Errors | Where-Object { $_.Path -eq 'Service.Runner.ServiceName' })).Count | Should Be 1
    }

    It 'rejects obsolete flat service fields and SHA-256 duplicated in PSD1' {
        $configuration = Get-ValidTestConfiguration
        $configuration.Service.WrapperVersion = '2.12.0'
        $configuration.WinSW.SHA256 = 'a' * 64
        $configuration.WinSW.ApprovalReference = 'review-123'

        $result = Test-GiteaConfiguration -Configuration $configuration

        $result.IsValid | Should Be $false
        (@($result.Errors | Where-Object { $_.Path -eq 'Service.WrapperVersion' })).Count | Should Be 1
        (@($result.Errors | Where-Object { $_.Path -eq 'WinSW.SHA256' })).Count | Should BeGreaterThan 0
        (@($result.Errors | Where-Object { $_.Path -eq 'WinSW.ApprovalReference' })).Count | Should Be 1
    }
}

Describe 'Import-GiteaConfiguration' {
    It 'loads, validates, and normalizes configured paths' {
        $path = Join-Path $TestDrive 'valid-config.psd1'
        $manifestPath = Join-Path $TestDrive 'packages.manifest.json'
        Write-TestPackageManifest -Path $manifestPath -Manifest (Get-ValidTestPackageManifest)
        $text = Get-Content -LiteralPath $examplePath -Raw
        $text = $text.Replace('PINNED_VERSION', '1.24.0')
        $text = $text.Replace('PINNED_POSTGRESQL_VERSION', '16.4')
        $text = $text.Replace('PINNED_RUNNER_VERSION', '0.2.11')
        $text = $text.Replace('PINNED_WINSW_VERSION', '2.12.0')
        $text = $text.Replace('C:\Gitea\Installer\packages.manifest.json', $manifestPath)
        Set-Content -LiteralPath $path -Value $text -Encoding UTF8

        $configuration = Import-GiteaConfiguration -Path $path

        $configuration.Paths.Root | Should Be ([System.IO.Path]::GetFullPath('C:\Gitea'))
        $configuration.Gitea.Version | Should Be '1.24.0'
        $configuration.WinSW.ReleaseChannel | Should Be 'Stable'
        $configuration.Download.ManifestPath | Should Be ([System.IO.Path]::GetFullPath($manifestPath))
    }

    It 'defaults an omitted WinSW release channel to Stable' {
        $path = Join-Path $TestDrive 'stable-default-config.psd1'
        $manifestPath = Join-Path $TestDrive 'stable-default-manifest.json'
        Write-TestPackageManifest -Path $manifestPath -Manifest (Get-ValidTestPackageManifest)
        $text = Get-Content -LiteralPath $examplePath -Raw
        $text = $text.Replace('PINNED_VERSION', '1.24.0')
        $text = $text.Replace('PINNED_POSTGRESQL_VERSION', '16.4')
        $text = $text.Replace('PINNED_RUNNER_VERSION', '0.2.11')
        $text = $text.Replace('PINNED_WINSW_VERSION', '2.12.0')
        $text = $text.Replace('C:\Gitea\Installer\packages.manifest.json', $manifestPath)
        $text = [System.Text.RegularExpressions.Regex]::Replace(
            $text,
            '(?m)^\s*ReleaseChannel = "Stable"\r?\n',
            ''
        )
        Set-Content -LiteralPath $path -Value $text -Encoding UTF8

        $configuration = Import-GiteaConfiguration -Path $path

        $configuration.WinSW.ReleaseChannel | Should Be 'Stable'
    }

    It 'rejects malformed or invalid configuration before returning it' {
        $thrown = $false
        try {
            Import-GiteaConfiguration -Path $examplePath
        }
        catch {
            $thrown = $_.Exception.Message -match 'Gitea.Version'
        }

        $thrown | Should Be $true
    }

    It 'rejects a missing authoritative package manifest' {
        $path = Join-Path $TestDrive 'missing-manifest-config.psd1'
        $text = Get-Content -LiteralPath $examplePath -Raw
        $text = $text.Replace('PINNED_VERSION', '1.24.0')
        $text = $text.Replace('PINNED_POSTGRESQL_VERSION', '16.4')
        $text = $text.Replace('PINNED_RUNNER_VERSION', '0.2.11')
        $text = $text.Replace('PINNED_WINSW_VERSION', '2.12.0')
        $text = $text.Replace(
            'C:\Gitea\Installer\packages.manifest.json',
            (Join-Path $TestDrive 'not-present.json')
        )
        Set-Content -LiteralPath $path -Value $text -Encoding UTF8
        $message = ''

        try {
            Import-GiteaConfiguration -Path $path
        }
        catch {
            $message = $_.Exception.Message
        }

        $message | Should Match 'Package manifest validation failed: The package manifest file was not found'
    }

    It 'reports malformed PSD1 without echoing its contents' {
        $path = Join-Path $TestDrive 'malformed-config.psd1'
        Set-Content -LiteralPath $path -Value '@{ General = ' -Encoding UTF8
        $message = ''

        try {
            Import-GiteaConfiguration -Path $path
        }
        catch {
            $message = $_.Exception.Message
        }

        $message | Should Match 'Failed to (parse|load) PSD1 configuration'
        $message | Should Not Match 'General ='
    }
}

Describe 'Compare-GiteaConfiguration' {
    It 'returns deterministic additions, removals, and changed values' {
        $before = @{
            General = @{ InstallationId = 'instance-a'; Environment = 'Test' }
        }
        $after = @{
            General = @{ InstallationId = 'instance-b'; DeploymentMode = 'SingleHost' }
        }

        $changes = Compare-GiteaConfiguration -ReferenceConfiguration $before -DifferenceConfiguration $after

        (@($changes | Where-Object { $_.Path -eq 'General.InstallationId' -and $_.ChangeType -eq 'Changed' })).Count | Should Be 1
        (@($changes | Where-Object { $_.Path -eq 'General.Environment' -and $_.ChangeType -eq 'Removed' })).Count | Should Be 1
        (@($changes | Where-Object { $_.Path -eq 'General.DeploymentMode' -and $_.ChangeType -eq 'Added' })).Count | Should Be 1
    }

    It 'redacts values under sensitive property names' {
        $before = @{ Credentials = @{ ApiToken = $false } }
        $after = @{ Credentials = @{ ApiToken = $true } }

        $change = Compare-GiteaConfiguration -ReferenceConfiguration $before -DifferenceConfiguration $after

        $change[0].OldValue | Should Be '<redacted>'
        $change[0].NewValue | Should Be '<redacted>'
    }

    It 'redacts sensitive values nested inside collection properties' {
        $before = @{ Metadata = @(@{ RunnerToken = $false }) }
        $after = @{ Metadata = @(@{ RunnerToken = $true }) }

        $change = Compare-GiteaConfiguration -ReferenceConfiguration $before -DifferenceConfiguration $after

        $change[0].OldValue | Should Be '<redacted>'
        $change[0].NewValue | Should Be '<redacted>'
    }
}
