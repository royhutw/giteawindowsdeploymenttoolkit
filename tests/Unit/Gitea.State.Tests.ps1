$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.State\Gitea.State.psd1'
Import-Module -Name $modulePath -Force

function Get-TestStateConfiguration {
    return @{
        General = @{
            InstallationId = 'test-instance'
            DeploymentMode = 'SingleHost'
        }
        Database = @{
            Engine = 'SQLite'
            RegistrationToken = 'not-a-real-token'
        }
    }
}

Describe 'Get-GiteaConfigurationHash' {
    It 'produces a deterministic hash independent of dictionary key order' {
        $first = [ordered]@{
            B = 2
            A = 1
        }
        $second = [ordered]@{
            A = 1
            B = 2
        }

        (Get-GiteaConfigurationHash -Configuration $first) |
            Should Be (Get-GiteaConfigurationHash -Configuration $second)
    }

    It 'does not include secret-bearing properties in the hash' {
        $first = Get-TestStateConfiguration
        $second = Get-TestStateConfiguration
        $second.Database.RegistrationToken = 'a-different-token'

        (Get-GiteaConfigurationHash -Configuration $first) |
            Should Be (Get-GiteaConfigurationHash -Configuration $second)
    }
}

Describe 'Gitea installation state' {
    It 'reports NOT_INSTALLED when no state file exists' {
        $path = Join-Path $TestDrive 'missing-state.json'

        $state = Get-GiteaInstallationState -Path $path

        $state.CurrentState | Should Be 'NOT_INSTALLED'
        $state.History.Count | Should Be 0
    }

    It 'records an allowed transition and rejects skipped stages' {
        $path = Join-Path $TestDrive 'state.json'
        $configuration = Get-TestStateConfiguration
        $result = Set-GiteaInstallationState -Path $path -State PREFLIGHT_COMPLETED -ToolkitVersion '0.1.0' `
            -GiteaVersion '1.24.0' -RunnerVersion '0.2.11' -DatabaseEngine SQLite -Configuration $configuration

        $result.Changed | Should Be $true
        $state = Get-GiteaInstallationState -Path $path
        $state.CurrentState | Should Be 'PREFLIGHT_COMPLETED'
        $state.History[0].GiteaVersion | Should Be '1.24.0'
        $state.History[0].DatabaseEngine | Should Be 'SQLite'
        (Get-Content -LiteralPath $path -Raw) | Should Not Match 'not-a-real-token'

        $thrown = $false
        try {
            Set-GiteaInstallationState -Path $path -State DATABASE_READY -ToolkitVersion '0.1.0'
        }
        catch {
            $thrown = $_.Exception.Message -match 'transition'
        }
        $thrown | Should Be $true
    }

    It 'does not write state during WhatIf' {
        $path = Join-Path $TestDrive 'whatif-state.json'

        $result = Set-GiteaInstallationState -Path $path -State PREFLIGHT_COMPLETED -ToolkitVersion '0.1.0' -WhatIf

        $result.Planned | Should Be $true
        (Test-Path -LiteralPath $path) | Should Be $false
    }

    It 'allows resuming only a failed stage marked retry-safe' {
        $path = Join-Path $TestDrive 'resume-state.json'
        Set-GiteaInstallationState -Path $path -State PREFLIGHT_COMPLETED -ToolkitVersion '0.1.0' | Out-Null
        Set-GiteaInstallationState -Path $path -State FAILED -ToolkitVersion '0.1.0' -FailureCode IO_ERROR -RetrySafe -NextStep InspectRedactedLogs | Out-Null

        $result = Set-GiteaInstallationState -Path $path -ToolkitVersion '0.1.0' -Resume

        $result.CurrentState | Should Be 'PREFLIGHT_COMPLETED'
        (Get-GiteaInstallationState -Path $path).CurrentState | Should Be 'PREFLIGHT_COMPLETED'
    }

    It 'rejects a failed stage that is not marked retry-safe' {
        $path = Join-Path $TestDrive 'unsafe-resume-state.json'
        Set-GiteaInstallationState -Path $path -State PREFLIGHT_COMPLETED -ToolkitVersion '0.1.0' | Out-Null
        Set-GiteaInstallationState -Path $path -State FAILED -ToolkitVersion '0.1.0' -FailureCode IO_ERROR | Out-Null

        $thrown = $false
        try {
            Set-GiteaInstallationState -Path $path -ToolkitVersion '0.1.0' -Resume
        }
        catch {
            $thrown = $_.Exception.Message -match 'not marked safe to retry'
        }
        $thrown | Should Be $true
        (Get-GiteaInstallationState -Path $path).CurrentState | Should Be 'FAILED'
    }

    It 'detects state file corruption' {
        $path = Join-Path $TestDrive 'corrupt-state.json'
        Set-GiteaInstallationState -Path $path -State PREFLIGHT_COMPLETED -ToolkitVersion '0.1.0' | Out-Null
        $state = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $state.CurrentState = 'COMPLETED'
        $state | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $path -Encoding UTF8

        $thrown = $false
        try {
            Get-GiteaInstallationState -Path $path
        }
        catch {
            $thrown = $_.Exception.Message -match 'integrity check'
        }
        $thrown | Should Be $true
    }
}

Describe 'Gitea installation lock' {
    It 'creates a verifiable lock and rejects overwriting it' {
        $path = Join-Path $TestDrive 'install.lock'
        $configuration = Get-TestStateConfiguration
        $parameters = @{
            Path = $path
            InstallationId = 'test-instance'
            GiteaVersion = '1.24.0'
            DatabaseEngine = 'SQLite'
            InstallationPath = (Join-Path $TestDrive 'server')
            DataPath = (Join-Path $TestDrive 'data')
            RootUrl = 'http://git.example.test:3000/'
            HttpPort = 3000
            ToolkitVersion = '0.1.0'
            Configuration = $configuration
        }

        $created = New-GiteaInstallationLock @parameters
        $check = Test-GiteaInstallationLock -Path $path -Configuration $configuration

        $created.Created | Should Be $true
        $check.IsValid | Should Be $true
        $check.ConfigMatches | Should Be $true
        (Get-Content -LiteralPath $path -Raw) | Should Not Match 'not-a-real-token'

        $thrown = $false
        try {
            New-GiteaInstallationLock @parameters
        }
        catch {
            $thrown = $_.Exception.Message -match 'will not be overwritten'
        }
        $thrown | Should Be $true
    }

    It 'honors WhatIf without creating a lock' {
        $path = Join-Path $TestDrive 'whatif.lock'
        $result = New-GiteaInstallationLock -Path $path -InstallationId 'test-instance' `
            -GiteaVersion '1.24.0' -DatabaseEngine SQLite `
            -InstallationPath (Join-Path $TestDrive 'server') -DataPath (Join-Path $TestDrive 'data') `
            -RootUrl 'http://git.example.test:3000/' -HttpPort 3000 -ToolkitVersion '0.1.0' `
            -Configuration (Get-TestStateConfiguration) -WhatIf

        $result.Planned | Should Be $true
        (Test-Path -LiteralPath $path) | Should Be $false
    }

    It 'reports configuration drift without invalidating the lock itself' {
        $path = Join-Path $TestDrive 'config-drift.lock'
        $configuration = Get-TestStateConfiguration
        New-GiteaInstallationLock -Path $path -InstallationId 'test-instance' -GiteaVersion '1.24.0' `
            -DatabaseEngine SQLite -InstallationPath (Join-Path $TestDrive 'server') `
            -DataPath (Join-Path $TestDrive 'data') -RootUrl 'http://git.example.test:3000/' `
            -HttpPort 3000 -ToolkitVersion '0.1.0' -Configuration $configuration | Out-Null
        $configuration.General.InstallationId = 'changed-instance'

        $check = Test-GiteaInstallationLock -Path $path -Configuration $configuration

        $check.IsValid | Should Be $false
        $check.ConfigMatches | Should Be $false
        $check.Errors.Count | Should Be 1
    }

    It 'rejects URLs containing embedded credentials' {
        $thrown = $false
        try {
            New-GiteaInstallationLock -Path (Join-Path $TestDrive 'unsafe-url.lock') `
                -InstallationId 'test-instance' -GiteaVersion '1.24.0' -DatabaseEngine SQLite `
                -InstallationPath (Join-Path $TestDrive 'server') -DataPath (Join-Path $TestDrive 'data') `
                -RootUrl 'http://user:password@git.example.test:3000/' -HttpPort 3000 `
                -ToolkitVersion '0.1.0' -Configuration (Get-TestStateConfiguration)
        }
        catch {
            $thrown = $_.Exception.Message -match 'without embedded credentials'
        }

        $thrown | Should Be $true
    }
}

Remove-Module Gitea.State
