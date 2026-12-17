Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:AllowedModules = @(
    'Gitea.Logging'
    'Gitea.Common'
    'Gitea.Config'
    'Gitea.State'
    'Gitea.Download'
    'Gitea.Account'
    'Gitea.Database'
    'Gitea.Security'
    'Gitea.Server'
    'Gitea.Runner'
    'Gitea.Service'
    'Gitea.Firewall'
    'Gitea.Backup'
    'Gitea.Restore'
    'Gitea.Report'
)

$script:AllowedActions = @(
    'InstallationStarted'
    'InstallationCompleted'
    'InstallationFailed'
    'PackageDownloaded'
    'PackageHashVerified'
    'AccountProvisioningStarted'
    'ServiceGroupCreated'
    'ServiceAccountCreated'
    'ServiceAccountModified'
    'GroupMembershipChanged'
    'ServiceCreated'
    'ServiceStarted'
    'ServiceStopped'
    'ServiceModified'
    'DatabaseInitialized'
    'GiteaAdminCreated'
    'RunnerRegistered'
    'RunnerUnregistered'
    'RunnerReregistered'
    'FirewallRuleCreated'
    'FirewallRuleRemoved'
    'SecurityKeyGenerated'
    'SecurityKeyRotated'
    'BackupStarted'
    'BackupCompleted'
    'BackupFailed'
    'RestoreStarted'
    'RestoreCompleted'
    'RestoreFailed'
    'UpgradeStarted'
    'UpgradeCompleted'
    'UpgradeFailed'
    'UninstallStarted'
    'UninstallCompleted'
    'UninstallFailed'
    'ConfigurationChanged'
    'InstallationLockChanged'
)

$script:AllowedResources = @(
    'Installation'
    'Package'
    'Account'
    'Group'
    'Service'
    'Database'
    'GiteaAdmin'
    'Runner'
    'FirewallRule'
    'SecurityKey'
    'Backup'
    'Restore'
    'Configuration'
    'Lock'
    'System'
)

$script:ErrorSummaries = @{
    ACCESS_DENIED = 'Access was denied.'
    EXTERNAL_PROCESS_FAILED = 'An external process failed.'
    IO_ERROR = 'A file or stream operation failed.'
    OPERATION_FAILED = 'The operation failed.'
    VALIDATION_FAILED = 'Input validation failed.'
}

function Resolve-GiteaLogChoice {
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

    throw "Invalid $FieldName."
}

function Test-GiteaLogInstallationId {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value
    )

    if ($Value -notmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,31}$') {
        return $false
    }

    if ($Value -match '(?i)(password|token|secret|private.?key|credential|bearer)') {
        return $false
    }

    if ($Value -match '^[A-Fa-f0-9]{24,}$' -or ($Value.Length -ge 24 -and $Value -notmatch '-')) {
        return $false
    }

    return $true
}

function Resolve-GiteaLogPath {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw 'A log file path is required.'
    }

    try {
        $resolvedPath = [System.IO.Path]::GetFullPath($Path)
    }
    catch {
        throw 'The log file path is invalid.'
    }

    if ([System.IO.Directory]::Exists($resolvedPath)) {
        throw 'The log file path must refer to a file.'
    }

    $parentPath = [System.IO.Path]::GetDirectoryName($resolvedPath)
    if ([string]::IsNullOrEmpty($parentPath) -or -not [System.IO.Directory]::Exists($parentPath)) {
        throw 'The log directory must already exist.'
    }

    return $resolvedPath
}

function Write-GiteaLogEvent {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Low')]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Severity,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$OperationId,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$InstallationId,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Module,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$EventType,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Action,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$TargetResource,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Result,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$ErrorCode
    )

    $resolvedPath = Resolve-GiteaLogPath -Path $Path
    $normalizedSeverity = Resolve-GiteaLogChoice -Value $Severity `
        -AllowedValues @('DEBUG', 'INFO', 'WARNING', 'ERROR') -FieldName 'severity'
    $normalizedModule = Resolve-GiteaLogChoice -Value $Module `
        -AllowedValues $script:AllowedModules -FieldName 'module'
    $normalizedEventType = Resolve-GiteaLogChoice -Value $EventType `
        -AllowedValues @('Operational', 'Audit') -FieldName 'event type'
    $normalizedAction = Resolve-GiteaLogChoice -Value $Action `
        -AllowedValues $script:AllowedActions -FieldName 'action'
    $normalizedTargetResource = Resolve-GiteaLogChoice -Value $TargetResource `
        -AllowedValues $script:AllowedResources -FieldName 'target resource'
    $normalizedResult = Resolve-GiteaLogChoice -Value $Result `
        -AllowedValues @('Started', 'Completed', 'Failed', 'Skipped', 'Planned') -FieldName 'result'

    try {
        $normalizedOperationId = [guid]::Parse($OperationId)
    }
    catch {
        throw 'The operation ID must be a GUID.'
    }

    if ($normalizedOperationId -eq [guid]::Empty) {
        throw 'A non-empty operation ID is required.'
    }

    if (-not (Test-GiteaLogInstallationId -Value $InstallationId)) {
        throw 'The installation ID is invalid or may contain sensitive data.'
    }

    $normalizedErrorCode = $null
    $errorSummary = $null
    if ($normalizedResult -eq 'Failed') {
        $normalizedErrorCode = Resolve-GiteaLogChoice -Value $ErrorCode `
            -AllowedValues @($script:ErrorSummaries.Keys) -FieldName 'error code'
        $errorSummary = $script:ErrorSummaries[$normalizedErrorCode]
    }
    elseif (-not [string]::IsNullOrEmpty($ErrorCode)) {
        throw 'An error code may only be supplied for a failed event.'
    }

    $timestamp = [DateTime]::UtcNow.ToString('o', [System.Globalization.CultureInfo]::InvariantCulture)
    $entry = [ordered]@{
        TimestampUtc = $timestamp
        Severity = $normalizedSeverity
        OperationId = $normalizedOperationId.ToString('D')
        InstallationId = $InstallationId
        Module = $normalizedModule
        EventType = $normalizedEventType
        Action = $normalizedAction
        TargetResource = $normalizedTargetResource
        Result = $normalizedResult
        ErrorCode = $normalizedErrorCode
        ErrorSummary = $errorSummary
    }

    if (-not $PSCmdlet.ShouldProcess('log file', 'Append event')) {
        return [pscustomobject]@{
            Written = $false
            Planned = $true
            TimestampUtc = $timestamp
            OperationId = $normalizedOperationId.ToString('D')
        }
    }

    try {
        $jsonLine = ConvertTo-Json -InputObject $entry -Compress -Depth 3
        $encoding = New-Object System.Text.UTF8Encoding($false)
        $lineBytes = $encoding.GetBytes($jsonLine + [Environment]::NewLine)
    }
    catch {
        throw 'The log event could not be serialized.'
    }

    $stream = $null
    try {
        $stream = [System.IO.File]::Open(
            $resolvedPath,
            [System.IO.FileMode]::Append,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::Read
        )
        $stream.Write($lineBytes, 0, $lineBytes.Length)
        $stream.Flush()
    }
    catch {
        throw 'The log event could not be written.'
    }
    finally {
        if ($null -ne $stream) {
            try {
                $stream.Dispose()
            }
            catch {
                throw 'The log event could not be written.'
            }
        }
    }

    return [pscustomobject]@{
        Written = $true
        Planned = $false
        TimestampUtc = $timestamp
        OperationId = $normalizedOperationId.ToString('D')
    }
}

Export-ModuleMember -Function @(
    'Write-GiteaLogEvent'
)
