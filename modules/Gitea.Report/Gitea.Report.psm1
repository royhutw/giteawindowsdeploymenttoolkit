Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-GiteaReportChoice {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory = $true)]
        [string[]]$AllowedValues,

        [Parameter(Mandatory = $true)]
        [string]$FieldName
    )

    foreach ($allowedValue in $AllowedValues) {
        if ([string]::Equals($Value, $allowedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $allowedValue
        }
    }

    throw "Invalid report $FieldName."
}

function Resolve-GiteaReportInstallationId {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value
    )

    if ($Value -notmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,31}$' -or
        $Value -match '(?i)(password|token|secret|private.?key|credential|bearer)' -or
        $Value -match '^[A-Fa-f0-9]{24,}$' -or
        ($Value.Length -ge 24 -and $Value -notmatch '-')) {
        throw 'The report installation ID is invalid or may contain sensitive data.'
    }

    return $Value
}

function Resolve-GiteaReportVersion {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory = $true)]
        [string]$FieldName
    )

    if ($Value -in @('Unknown', 'NotConfigured', 'NotInstalled')) {
        return $Value
    }

    if ($Value -match '(?i)(password|token|secret|private.?key|credential|bearer)' -or
        $Value -match '(?i)^(latest|pinned_version)$' -or
        $Value -notmatch '^v?[0-9][A-Za-z0-9.+-]{0,63}$') {
        throw "The report $FieldName is invalid or may contain sensitive data."
    }

    return $Value
}

function Resolve-GiteaReportRootUrl {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value) -or
        $Value -match '(?i)(password|token|secret|private.?key|credential|bearer)') {
        throw 'The report ROOT_URL is invalid or may contain sensitive data.'
    }

    $uri = $null
    if (-not [System.Uri]::TryCreate($Value, [System.UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -notin @('http', 'https') -or
        [string]::IsNullOrEmpty($uri.Host) -or
        -not [string]::IsNullOrEmpty($uri.UserInfo) -or
        -not [string]::IsNullOrEmpty($uri.Query) -or
        -not [string]::IsNullOrEmpty($uri.Fragment) -or
        $uri.AbsolutePath -ne '/') {
        throw 'The report ROOT_URL is invalid or may contain sensitive data.'
    }

    return $uri.AbsoluteUri
}

function New-GiteaDeploymentReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$InstallationStatus,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$InstallationId,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$GiteaVersion,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$RunnerVersion = 'NotConfigured',

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$DatabaseEngine,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$RootUrl,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 65535)]
        [int]$HttpPort,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$GiteaServiceStatus,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$RunnerServiceStatus = 'NotConfigured',

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$FirewallStatus,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$SecurityKeysStatus,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$InstallationLockStatus,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$BackupStatus,

        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Format = 'Markdown'
    )

    $normalizedInstallationStatus = Resolve-GiteaReportChoice -Value $InstallationStatus `
        -AllowedValues @('Completed', 'Failed', 'InProgress') -FieldName 'installation status'
    $normalizedInstallationId = Resolve-GiteaReportInstallationId -Value $InstallationId
    $normalizedGiteaVersion = Resolve-GiteaReportVersion -Value $GiteaVersion -FieldName 'Gitea version'
    $normalizedRunnerVersion = Resolve-GiteaReportVersion -Value $RunnerVersion -FieldName 'Runner version'
    $normalizedDatabaseEngine = Resolve-GiteaReportChoice -Value $DatabaseEngine `
        -AllowedValues @('SQLite', 'PostgreSQL') -FieldName 'database engine'
    $normalizedRootUrl = Resolve-GiteaReportRootUrl -Value $RootUrl
    $normalizedGiteaServiceStatus = Resolve-GiteaReportChoice -Value $GiteaServiceStatus `
        -AllowedValues @('Running', 'Stopped', 'StartPending', 'StopPending', 'ContinuePending', 'PausePending', 'Paused', 'NotInstalled', 'NotConfigured', 'Unknown') `
        -FieldName 'Gitea service status'
    $normalizedRunnerServiceStatus = Resolve-GiteaReportChoice -Value $RunnerServiceStatus `
        -AllowedValues @('Running', 'Stopped', 'StartPending', 'StopPending', 'ContinuePending', 'PausePending', 'Paused', 'NotInstalled', 'NotConfigured', 'Unknown') `
        -FieldName 'Runner service status'
    $normalizedFirewallStatus = Resolve-GiteaReportChoice -Value $FirewallStatus `
        -AllowedValues @('Configured', 'NotConfigured', 'Partial', 'Unknown') -FieldName 'firewall status'
    $normalizedSecurityKeysStatus = Resolve-GiteaReportChoice -Value $SecurityKeysStatus `
        -AllowedValues @('Initialized', 'NotInitialized', 'Unknown') -FieldName 'security key status'
    $normalizedInstallationLockStatus = Resolve-GiteaReportChoice -Value $InstallationLockStatus `
        -AllowedValues @('Enabled', 'Disabled', 'Unknown') -FieldName 'installation lock status'
    $normalizedBackupStatus = Resolve-GiteaReportChoice -Value $BackupStatus `
        -AllowedValues @('Created', 'NotYetCreated', 'Failed', 'Unknown') -FieldName 'backup status'
    $normalizedFormat = Resolve-GiteaReportChoice -Value $Format `
        -AllowedValues @('Markdown', 'Json') -FieldName 'format'

    $report = [ordered]@{
        ReportTitle = 'Gitea Deployment Report'
        InstallationStatus = $normalizedInstallationStatus
        InstallationId = $normalizedInstallationId
        GiteaVersion = $normalizedGiteaVersion
        RunnerVersion = $normalizedRunnerVersion
        DatabaseEngine = $normalizedDatabaseEngine
        RootUrl = $normalizedRootUrl
        HttpPort = $HttpPort
        GiteaServiceStatus = $normalizedGiteaServiceStatus
        RunnerServiceStatus = $normalizedRunnerServiceStatus
        FirewallStatus = $normalizedFirewallStatus
        SecurityKeysStatus = $normalizedSecurityKeysStatus
        InstallationLockStatus = $normalizedInstallationLockStatus
        BackupStatus = $normalizedBackupStatus
    }

    if ($normalizedFormat -eq 'Json') {
        return ConvertTo-Json -InputObject $report -Depth 3
    }

    $runnerVersionDisplay = $report.RunnerVersion
    if ($runnerVersionDisplay -eq 'NotConfigured') {
        $runnerVersionDisplay = 'Not Configured'
    }

    $runnerServiceStatusDisplay = $report.RunnerServiceStatus
    if ($runnerServiceStatusDisplay -eq 'NotConfigured') {
        $runnerServiceStatusDisplay = 'Not Configured'
    }

    $securityKeysStatusDisplay = $report.SecurityKeysStatus
    if ($securityKeysStatusDisplay -eq 'NotInitialized') {
        $securityKeysStatusDisplay = 'Not Initialized'
    }

    $backupStatusDisplay = $report.BackupStatus
    if ($backupStatusDisplay -eq 'NotYetCreated') {
        $backupStatusDisplay = 'Not Yet Created'
    }

    $markdownLines = @(
        '# Gitea Deployment Report'
        ''
        "Installation Status: $($report.InstallationStatus)"
        "Installation ID: $($report.InstallationId)"
        "Gitea Version: $($report.GiteaVersion)"
        "Runner Version: $runnerVersionDisplay"
        "Database Engine: $($report.DatabaseEngine)"
        "ROOT_URL: ``$($report.RootUrl)``"
        "HTTP_PORT: $($report.HttpPort)"
        "Gitea Service: $($report.GiteaServiceStatus)"
        "Runner Service: $runnerServiceStatusDisplay"
        "Firewall: $($report.FirewallStatus)"
        "Security Keys: $securityKeysStatusDisplay"
        "Installation Lock: $($report.InstallationLockStatus)"
        "Backup: $backupStatusDisplay"
    )

    return [string]::Join([System.Environment]::NewLine, $markdownLines)
}

Export-ModuleMember -Function @(
    'New-GiteaDeploymentReport'
)
