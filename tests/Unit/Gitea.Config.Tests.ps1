$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Config\Gitea.Config.psd1'
$examplePath = Join-Path $PSScriptRoot '..\..\config\config.example.psd1'
Import-Module -Name $modulePath -Force

function Get-ValidTestConfiguration {
    $configuration = Import-PowerShellDataFile -LiteralPath $examplePath
    $configuration.Gitea.Version = '1.24.0'
    $configuration.PostgreSQL.Version = '16.4'
    $configuration.Runner.Version = '0.2.11'
    $configuration.Service.WrapperVersion = '2.12.0'
    return $configuration
}

Describe 'Test-GiteaConfiguration' {
    It 'accepts a complete configuration with explicitly pinned versions' {
        $configuration = Get-ValidTestConfiguration

        $result = Test-GiteaConfiguration -Configuration $configuration

        $result.IsValid | Should Be $true
        $result.Errors.Count | Should Be 0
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
        $configuration.Service.RunnerServiceName = $configuration.Service.GiteaServiceName

        $result = Test-GiteaConfiguration -Configuration $configuration

        (@($result.Errors | Where-Object { $_.Path -eq 'Accounts.RunnerService.UserName' })).Count | Should Be 1
        (@($result.Errors | Where-Object { $_.Path -eq 'Service.RunnerServiceName' })).Count | Should Be 1
    }
}

Describe 'Import-GiteaConfiguration' {
    It 'loads, validates, and normalizes configured paths' {
        $path = Join-Path $TestDrive 'valid-config.psd1'
        $text = Get-Content -LiteralPath $examplePath -Raw
        $text = $text.Replace('PINNED_VERSION', '1.24.0')
        $text = $text.Replace('PINNED_RUNNER_VERSION', '0.2.11')
        Set-Content -LiteralPath $path -Value $text -Encoding UTF8

        $configuration = Import-GiteaConfiguration -Path $path

        $configuration.Paths.Root | Should Be ([System.IO.Path]::GetFullPath('C:\Gitea'))
        $configuration.Gitea.Version | Should Be '1.24.0'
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
