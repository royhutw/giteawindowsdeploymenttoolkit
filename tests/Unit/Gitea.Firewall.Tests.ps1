$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Firewall\Gitea.Firewall.psd1'
$examplePath = Join-Path $PSScriptRoot '..\..\config\config.example.psd1'
Import-Module -Name $modulePath -Force

function Get-TestFirewallConfiguration {
    $configuration = Import-PowerShellDataFile -LiteralPath $examplePath
    $configuration.Gitea.Version = '1.24.0'
    $configuration.PostgreSQL.Version = '16.4'
    $configuration.Runner.Version = '0.2.11'
    $configuration.WinSW.Version = '2.12.0'
    return $configuration
}

Describe 'New-GiteaFirewallRulePlan' {
    It 'creates a deterministic inbound HTTP plan scoped to configured sources and explicit profiles' {
        $configuration = Get-TestFirewallConfiguration

        $plan = New-GiteaFirewallRulePlan -Configuration $configuration -Profiles @('Private', 'Domain')

        $plan.Enabled | Should Be $true
        $plan.Profiles.Count | Should Be 2
        $plan.Profiles[0] | Should Be 'Domain'
        $plan.Profiles[1] | Should Be 'Private'
        $plan.Rules.Count | Should Be 1
        $rule = $plan.Rules[0]
        $rule.Name | Should Be 'GiteaToolkit-GITEA-PROD-001-Gitea-HTTP'
        $rule.Description | Should Match 'Managed by Gitea Windows Deployment Toolkit'
        $rule.Direction | Should Be 'Inbound'
        $rule.Protocol | Should Be 'TCP'
        $rule.LocalPort | Should Be 3000
        $rule.RemoteAddress[0] | Should Be '192.168.11.0/24'
        $rule.Action | Should Be 'Allow'
        (@($plan.Rules | Where-Object { $_.LocalPort -eq 5432 }).Count) | Should Be 0
        $plan.Warnings.Count | Should Be 0
    }

    It 'adds HTTPS only when enabled and uses the configured TLS port' {
        $configuration = Get-TestFirewallConfiguration
        $configuration.Firewall.HttpsEnabled = $true
        $configuration.TLS.Mode = 'HTTPS'
        $configuration.TLS.CertificatePath = 'C:\certificates\gitea.cer'
        $configuration.TLS.PrivateKeyPath = 'C:\certificates\gitea.key'
        $configuration.Gitea.RootUrl = 'https://git.example.local:443/'

        $plan = New-GiteaFirewallRulePlan -Configuration $configuration -Profiles @('Domain')

        $plan.Rules.Count | Should Be 2
        $httpsRule = $plan.Rules | Where-Object { $_.Name -like '*-HTTPS' }
        $httpsRule.LocalPort | Should Be 443
        $httpsRule.RemoteAddress[0] | Should Be '192.168.11.0/24'
    }

    It 'returns no rules when firewall management is disabled' {
        $configuration = Get-TestFirewallConfiguration
        $configuration.Firewall.Enabled = $false

        $plan = New-GiteaFirewallRulePlan -Configuration $configuration

        $plan.Enabled | Should Be $false
        $plan.Rules.Count | Should Be 0
    }

    It 'requires explicit supported profiles for an enabled firewall plan' {
        $configuration = Get-TestFirewallConfiguration

        $failureMessage = $null
        try {
            New-GiteaFirewallRulePlan -Configuration $configuration
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'Explicit Windows Firewall profiles are required.'

        $failureMessage = $null
        try {
            New-GiteaFirewallRulePlan -Configuration $configuration -Profiles @('BogusProfile-123')
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'A Windows Firewall profile is invalid.'
        $failureMessage | Should Not Match 'BogusProfile-123'
    }

    It 'rejects invalid firewall configuration without echoing source addresses' {
        $configuration = Get-TestFirewallConfiguration
        $configuration.Firewall.AllowedRemoteAddresses = @('sensitive-token')
        $failureMessage = $null

        try {
            New-GiteaFirewallRulePlan -Configuration $configuration -Profiles @('Private')
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'A valid Gitea configuration is required to build a firewall rule plan.'
        $failureMessage | Should Not Match 'sensitive-token'
    }

    It 'rejects unsafe installation IDs before embedding them in rule names' {
        $configuration = Get-TestFirewallConfiguration
        $configuration.General.InstallationId = 'GITEA;Invoke-Anything'
        $failureMessage = $null

        try {
            New-GiteaFirewallRulePlan -Configuration $configuration -Profiles @('Private')
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The installation ID is invalid for a firewall rule name.'
        $failureMessage | Should Not Match 'GITEA;Invoke-Anything'
    }

    It 'surfaces an explicit warning when a source range allows every remote address' {
        $configuration = Get-TestFirewallConfiguration
        $configuration.Firewall.AllowedRemoteAddresses = @('0.0.0.0/0')

        $plan = New-GiteaFirewallRulePlan -Configuration $configuration -Profiles @('Private')

        $plan.Warnings.Count | Should Be 1
        $plan.Warnings[0] | Should Be 'A firewall rule allows traffic from every remote address; confirm this is intentional.'
    }

}

Remove-Module Gitea.Firewall
