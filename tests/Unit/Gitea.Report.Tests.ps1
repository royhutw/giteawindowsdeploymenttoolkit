$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Report\Gitea.Report.psd1'
Import-Module -Name $modulePath -Force

function New-TestDeploymentReportParameters {
    return @{
        InstallationStatus = 'Completed'
        InstallationId = 'GITEA-TEST-01'
        GiteaVersion = 'v1.23.0'
        RunnerVersion = 'v0.2.11'
        DatabaseEngine = 'PostgreSQL'
        RootUrl = 'http://git.example.local:3000/'
        HttpPort = 3000
        GiteaServiceStatus = 'Running'
        RunnerServiceStatus = 'Stopped'
        FirewallStatus = 'Configured'
        SecurityKeysStatus = 'Initialized'
        InstallationLockStatus = 'Enabled'
        BackupStatus = 'NotYetCreated'
    }
}

Describe 'New-GiteaDeploymentReport' {
    It 'generates a Markdown deployment summary from approved scalar fields' {
        $parameters = New-TestDeploymentReportParameters

        $report = New-GiteaDeploymentReport @parameters

        $report | Should Match '^# Gitea Deployment Report'
        $report | Should Match 'Installation Status: Completed'
        $report | Should Match 'Installation ID: GITEA-TEST-01'
        $report | Should Match 'Gitea Version: v1.23.0'
        $report | Should Match 'Database Engine: PostgreSQL'
        $report | Should Match 'ROOT_URL: `http://git.example.local:3000/`'
        $report | Should Match 'Gitea Service: Running'
        $report | Should Match 'Backup: Not Yet Created'
    }

    It 'generates parseable JSON with a fixed set of report fields' {
        $parameters = New-TestDeploymentReportParameters
        $parameters.Format = 'Json'

        $report = New-GiteaDeploymentReport @parameters | ConvertFrom-Json

        $report.ReportTitle | Should Be 'Gitea Deployment Report'
        $report.InstallationId | Should Be 'GITEA-TEST-01'
        $report.RootUrl | Should Be 'http://git.example.local:3000/'
        $report.RunnerServiceStatus | Should Be 'Stopped'
        ($report.PSObject.Properties.Name -contains 'Password') | Should Be $false
        ($report.PSObject.Properties.Name -contains 'ConnectionString') | Should Be $false
    }

    It 'defaults runner fields to NotConfigured' {
        $parameters = New-TestDeploymentReportParameters
        $parameters.Remove('RunnerVersion')
        $parameters.Remove('RunnerServiceStatus')

        $report = New-GiteaDeploymentReport @parameters

        $report | Should Match 'Runner Version: Not Configured'
        $report | Should Match 'Runner Service: Not Configured'
    }

    It 'rejects credential-bearing, query, and secret-like ROOT_URL values without echoing them' {
        $parameters = New-TestDeploymentReportParameters
        $parameters.RootUrl = 'https://user:password@git.example.local/'
        $failureMessage = $null

        try {
            New-GiteaDeploymentReport @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The report ROOT_URL is invalid or may contain sensitive data.'
        $failureMessage | Should Not Match 'password'

        $parameters.RootUrl = 'https://git.example.local/?token=hidden'
        $failureMessage = $null
        try {
            New-GiteaDeploymentReport @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The report ROOT_URL is invalid or may contain sensitive data.'
        $failureMessage | Should Not Match 'hidden'
    }

    It 'rejects a ROOT_URL path rather than placing arbitrary path data in the report' {
        $parameters = New-TestDeploymentReportParameters
        $parameters.RootUrl = 'https://git.example.local/private/segment'
        $failureMessage = $null

        try {
            New-GiteaDeploymentReport @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The report ROOT_URL is invalid or may contain sensitive data.'
        $failureMessage | Should Not Match 'private/segment'
    }

    It 'rejects unsafe installation identifiers and unpinned version labels' {
        $parameters = New-TestDeploymentReportParameters
        $parameters.InstallationId = 'GITEA-token-01'
        $failureMessage = $null

        try {
            New-GiteaDeploymentReport @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The report installation ID is invalid or may contain sensitive data.'
        $failureMessage | Should Not Match 'GITEA-token-01'

        $parameters.InstallationId = 'GITEA-TEST-01'
        $parameters.GiteaVersion = 'latest'
        $failureMessage = $null
        try {
            New-GiteaDeploymentReport @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The report Gitea version is invalid or may contain sensitive data.'
        $failureMessage | Should Not Match 'latest'
    }

    It 'rejects unsupported status values without echoing them' {
        $parameters = New-TestDeploymentReportParameters
        $parameters.FirewallStatus = 'secret-value'
        $failureMessage = $null

        try {
            New-GiteaDeploymentReport @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'Invalid report firewall status.'
        $failureMessage | Should Not Match 'secret-value'
    }

    It 'rejects ports outside the TCP port range' {
        $parameters = New-TestDeploymentReportParameters
        $parameters.HttpPort = 65536

        $thrown = $false
        try {
            New-GiteaDeploymentReport @parameters
        }
        catch {
            $thrown = $true
        }

        $thrown | Should Be $true
    }
}

Remove-Module Gitea.Report
