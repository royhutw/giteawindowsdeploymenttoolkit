Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:InstallationStates = @(
    'NOT_INSTALLED'
    'PREFLIGHT_COMPLETED'
    'PACKAGES_READY'
    'ACCOUNTS_READY'
    'DATABASE_READY'
    'GITEA_CONFIGURED'
    'GITEA_INITIALIZED'
    'GITEA_SERVICE_READY'
    'RUNNER_READY'
    'FIREWALL_READY'
    'VALIDATION_PASSED'
    'COMPLETED'
    'FAILED'
    'RESTORING'
    'UPGRADING'
)

$script:FailureCodes = @(
    'ACCESS_DENIED'
    'EXTERNAL_PROCESS_FAILED'
    'IO_ERROR'
    'OPERATION_FAILED'
    'VALIDATION_FAILED'
)

function Test-GiteaSensitiveStatePropertyName {
    param([Parameter(Mandatory = $true)][string]$Name)

    if ($Name -match '^(?i:PasswordMode|PasswordNeverExpires|SecretProvider|PrivateKeyPath)$') {
        return $false
    }

    return ($Name -match '(?i)(password|token|secret|private.?key|\.runner|credential)')
}

function ConvertTo-GiteaCanonicalValue {
    param(
        [AllowNull()]
        [object]$Value,

        [switch]$ExcludeSensitiveProperties
    )

    if ($null -eq $Value) {
        return $null
    }

    if ($Value -is [System.Collections.IDictionary]) {
        $result = [ordered]@{}
        $keys = [string[]]@($Value.Keys | ForEach-Object { [string]$_ })
        [System.Array]::Sort($keys, [System.StringComparer]::Ordinal)
        foreach ($key in $keys) {
            if ($ExcludeSensitiveProperties -and (Test-GiteaSensitiveStatePropertyName -Name $key)) {
                continue
            }

            $result[$key] = ConvertTo-GiteaCanonicalValue -Value $Value[$key] -ExcludeSensitiveProperties:$ExcludeSensitiveProperties
        }

        return $result
    }

    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $result = [ordered]@{}
        $propertyNames = [string[]]@(
            $Value.PSObject.Properties |
                Where-Object { $_.MemberType -in @('NoteProperty', 'Property') } |
                ForEach-Object { $_.Name }
        )
        [System.Array]::Sort($propertyNames, [System.StringComparer]::Ordinal)
        foreach ($propertyName in $propertyNames) {
            if ($ExcludeSensitiveProperties -and (Test-GiteaSensitiveStatePropertyName -Name $propertyName)) {
                continue
            }

            $result[$propertyName] = ConvertTo-GiteaCanonicalValue -Value $Value.PSObject.Properties[$propertyName].Value -ExcludeSensitiveProperties:$ExcludeSensitiveProperties
        }

        return $result
    }

    if ($Value -is [DateTime]) {
        return $Value.ToUniversalTime().ToString('o')
    }

    if ($Value -is [DateTimeOffset]) {
        return $Value.UtcDateTime.ToString('o')
    }

    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $items = @()
        foreach ($item in $Value) {
            $items += ,(ConvertTo-GiteaCanonicalValue -Value $item -ExcludeSensitiveProperties:$ExcludeSensitiveProperties)
        }

        return ,$items
    }

    return $Value
}

function Get-GiteaObjectHash {
    param(
        [Parameter(Mandatory = $true)]
        [object]$Value,

        [switch]$ExcludeSensitiveProperties
    )

    $canonicalValue = ConvertTo-GiteaCanonicalValue -Value $Value -ExcludeSensitiveProperties:$ExcludeSensitiveProperties
    $json = ConvertTo-Json -InputObject $canonicalValue -Depth 100 -Compress
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $bytes = $encoding.GetBytes($json)
    $algorithm = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hashBytes = $algorithm.ComputeHash($bytes)
    }
    finally {
        $algorithm.Dispose()
    }

    return ([System.BitConverter]::ToString($hashBytes)).Replace('-', '').ToLowerInvariant()
}

function Get-GiteaConfigurationHash {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Configuration
    )

    return Get-GiteaObjectHash -Value $Configuration -ExcludeSensitiveProperties
}

function Resolve-GiteaStatePath {
    param([Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Path)

    try {
        return [System.IO.Path]::GetFullPath($Path)
    }
    catch {
        throw 'The state or lock path could not be normalized.'
    }
}

function Get-GiteaPathAttributes {
    param([Parameter(Mandatory = $true)][string]$Path)

    try {
        return [System.IO.File]::GetAttributes($Path)
    }
    catch [System.IO.FileNotFoundException] {
        return $null
    }
    catch [System.IO.DirectoryNotFoundException] {
        return $null
    }
}

function Get-GiteaStatePayloadHash {
    param([Parameter(Mandatory = $true)][object]$Payload)

    $payloadWithoutIntegrity = [ordered]@{}
    foreach ($property in $Payload.PSObject.Properties) {
        if ($property.Name -ne 'IntegrityHash') {
            $payloadWithoutIntegrity[$property.Name] = $property.Value
        }
    }

    return Get-GiteaObjectHash -Value $payloadWithoutIntegrity
}

function Protect-GiteaStatePayload {
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Payload)

    $Payload['IntegrityHash'] = Get-GiteaObjectHash -Value $Payload
    return [pscustomobject]$Payload
}

function Write-GiteaJsonAtomically {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object]$Value,
        [switch]$CreateNew
    )

    $directory = [System.IO.Path]::GetDirectoryName($Path)
    if (-not [System.IO.Directory]::Exists($directory)) {
        throw "The parent directory for '$Path' does not exist."
    }

    $canonicalValue = ConvertTo-GiteaCanonicalValue -Value $Value
    $json = ConvertTo-Json -InputObject $canonicalValue -Depth 100
    $encoding = New-Object System.Text.UTF8Encoding($false)
    do {
        $temporaryPath = Join-Path $directory ([System.IO.Path]::GetRandomFileName())
    } while ([System.IO.File]::Exists($temporaryPath) -or [System.IO.Directory]::Exists($temporaryPath))
    do {
        $backupPath = Join-Path $directory ([System.IO.Path]::GetRandomFileName())
    } while ([System.IO.File]::Exists($backupPath) -or [System.IO.Directory]::Exists($backupPath))
    $backupCreated = $false

    try {
        $temporaryStream = [System.IO.File]::Open(
            $temporaryPath,
            [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None
        )
        try {
            $bytes = $encoding.GetBytes($json)
            $temporaryStream.Write($bytes, 0, $bytes.Length)
            $temporaryStream.Flush()
        }
        finally {
            $temporaryStream.Dispose()
        }

        if ($CreateNew) {
            [System.IO.File]::Move($temporaryPath, $Path)
            return
        }

        if ([System.IO.File]::Exists($Path)) {
            [System.IO.File]::Replace($temporaryPath, $Path, $backupPath)
            $backupCreated = $true
            [System.IO.File]::Delete($backupPath)
            $backupCreated = $false
        }
        else {
            [System.IO.File]::Move($temporaryPath, $Path)
        }
    }
    finally {
        if ([System.IO.File]::Exists($temporaryPath)) {
            [System.IO.File]::Delete($temporaryPath)
        }
        if ($backupCreated -and [System.IO.File]::Exists($backupPath)) {
            [System.IO.File]::Delete($backupPath)
        }
    }
}

function Get-GiteaInstallationState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $resolvedPath = Resolve-GiteaStatePath -Path $Path
    $attributes = Get-GiteaPathAttributes -Path $resolvedPath
    if ($null -ne $attributes -and ($attributes -band [System.IO.FileAttributes]::Directory)) {
        throw 'The state file path points to a directory.'
    }

    if ($null -eq $attributes) {
        return [pscustomobject]@{
            SchemaVersion = 1
            CurrentState = 'NOT_INSTALLED'
            UpdatedAtUtc = $null
            ToolkitVersion = $null
            GiteaVersion = $null
            RunnerVersion = $null
            DatabaseEngine = $null
            ConfigHash = $null
            FailureCode = $null
            RetrySafe = $null
            NextStep = 'Run preflight before starting installation.'
            History = @()
            IntegrityHash = $null
        }
    }

    try {
        $json = Get-Content -LiteralPath $resolvedPath -Raw -ErrorAction Stop
    }
    catch {
        throw "The installation state file '$resolvedPath' could not be read."
    }
    try {
        $state = $json | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "The installation state file '$resolvedPath' is not valid JSON."
    }

    $requiredProperties = @(
        'SchemaVersion', 'CurrentState', 'UpdatedAtUtc', 'ToolkitVersion', 'GiteaVersion',
        'RunnerVersion', 'DatabaseEngine', 'ConfigHash', 'FailureCode', 'RetrySafe',
        'NextStep', 'History', 'IntegrityHash'
    )
    if ($state -isnot [System.Management.Automation.PSCustomObject] -or
        @($state.PSObject.Properties.Name | Where-Object { $_ -in $requiredProperties }).Count -ne $requiredProperties.Count -or
        $state.SchemaVersion -ne 1 -or $state.CurrentState -notin $script:InstallationStates) {
        throw "The installation state file '$resolvedPath' has an unsupported schema or state."
    }
    if ([string]::IsNullOrWhiteSpace([string]$state.IntegrityHash) -or
        $state.IntegrityHash -ne (Get-GiteaStatePayloadHash -Payload $state)) {
        throw "The installation state file '$resolvedPath' failed its integrity check."
    }

    return $state
}

function Test-GiteaStateTransition {
    param(
        [Parameter(Mandatory = $true)][string]$CurrentState,
        [Parameter(Mandatory = $true)][string]$NextState,
        [switch]$Resume
    )

    if ($CurrentState -eq 'FAILED') {
        if (-not $Resume) {
            throw 'A FAILED installation state requires an explicit retry-safe resume.'
        }
        return
    }

    if ($Resume) {
        throw 'The resume option is valid only when the current state is FAILED.'
    }

    if ($NextState -eq 'FAILED' -and $CurrentState -notin @('COMPLETED', 'FAILED')) {
        return
    }

    $allowedNextStates = @{
        NOT_INSTALLED = @('PREFLIGHT_COMPLETED')
        PREFLIGHT_COMPLETED = @('PACKAGES_READY')
        PACKAGES_READY = @('ACCOUNTS_READY')
        ACCOUNTS_READY = @('DATABASE_READY')
        DATABASE_READY = @('GITEA_CONFIGURED')
        GITEA_CONFIGURED = @('GITEA_INITIALIZED')
        GITEA_INITIALIZED = @('GITEA_SERVICE_READY')
        GITEA_SERVICE_READY = @('RUNNER_READY', 'FIREWALL_READY')
        RUNNER_READY = @('FIREWALL_READY')
        FIREWALL_READY = @('VALIDATION_PASSED')
        VALIDATION_PASSED = @('COMPLETED')
        COMPLETED = @('RESTORING', 'UPGRADING')
        RESTORING = @('COMPLETED')
        UPGRADING = @('COMPLETED')
    }

    if ($CurrentState -notin $allowedNextStates.Keys -or $NextState -notin $allowedNextStates[$CurrentState]) {
        throw "The state transition from '$CurrentState' to '$NextState' is not allowed."
    }
}

function Set-GiteaInstallationState {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [ValidateSet(
            'PREFLIGHT_COMPLETED', 'PACKAGES_READY', 'ACCOUNTS_READY', 'DATABASE_READY',
            'GITEA_CONFIGURED', 'GITEA_INITIALIZED', 'GITEA_SERVICE_READY', 'RUNNER_READY',
            'FIREWALL_READY', 'VALIDATION_PASSED', 'COMPLETED', 'FAILED', 'RESTORING', 'UPGRADING'
        )]
        [string]$State,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ToolkitVersion,

        [string]$GiteaVersion,
        [string]$RunnerVersion,
        [ValidateSet('SQLite', 'PostgreSQL')]
        [string]$DatabaseEngine,
        [object]$Configuration,
        [ValidateSet('ACCESS_DENIED', 'EXTERNAL_PROCESS_FAILED', 'IO_ERROR', 'OPERATION_FAILED', 'VALIDATION_FAILED')]
        [string]$FailureCode,
        [switch]$RetrySafe,
        [ValidateSet(
            'ContinueInstallation', 'InspectRedactedLogs', 'RetryFailedStage',
            'CorrectConfiguration', 'RunRestore', 'RunUpgrade', 'None'
        )]
        [string]$NextStep,
        [switch]$Resume
    )

    if ($Resume -and $PSBoundParameters.ContainsKey('State')) {
        throw 'Do not specify a target state when resuming; the module uses the recorded retry point.'
    }
    if (-not $Resume -and -not $PSBoundParameters.ContainsKey('State')) {
        throw 'A target state is required unless resuming a retry-safe failure.'
    }
    if ($State -eq 'FAILED' -and -not $PSBoundParameters.ContainsKey('FailureCode')) {
        throw 'A failure code is required when setting state to FAILED.'
    }
    if ($State -ne 'FAILED' -and $PSBoundParameters.ContainsKey('FailureCode')) {
        throw 'A failure code can be supplied only when setting state to FAILED.'
    }

    $resolvedPath = Resolve-GiteaStatePath -Path $Path
    if ([System.IO.Directory]::Exists($resolvedPath)) {
        throw 'The state file path points to a directory.'
    }

    $current = Get-GiteaInstallationState -Path $resolvedPath
    $targetState = $State
    if ($Resume) {
        if ($current.CurrentState -ne 'FAILED') {
            throw 'The resume option is valid only when the current state is FAILED.'
        }
        if ($current.RetrySafe -ne $true) {
            throw 'The failed operation was not marked safe to retry.'
        }
        $existingHistory = @($current.History)
        if ($existingHistory.Count -eq 0 -or
            [string]::IsNullOrEmpty([string]$existingHistory[-1].PreviousState) -or
            $existingHistory[-1].PreviousState -eq 'FAILED') {
            throw 'The failed state does not contain a valid retry point.'
        }
        $targetState = [string]$existingHistory[-1].PreviousState
    }
    Test-GiteaStateTransition -CurrentState $current.CurrentState -NextState $targetState -Resume:$Resume

    $now = [DateTime]::UtcNow.ToString('o')
    $previousState = $current.CurrentState
    $history = @($current.History)
    if ($Resume) {
        $previousState = 'FAILED'
    }

    $resolvedGiteaVersion = if ($PSBoundParameters.ContainsKey('GiteaVersion')) { $GiteaVersion } else { $current.GiteaVersion }
    $resolvedRunnerVersion = if ($PSBoundParameters.ContainsKey('RunnerVersion')) { $RunnerVersion } else { $current.RunnerVersion }
    $resolvedDatabaseEngine = if ($PSBoundParameters.ContainsKey('DatabaseEngine')) { $DatabaseEngine } else { $current.DatabaseEngine }
    $resolvedNextStep = $NextStep
    if ([string]::IsNullOrEmpty($resolvedNextStep)) {
        $resolvedNextStep = if ($targetState -eq 'FAILED') { 'InspectRedactedLogs' } elseif ($targetState -eq 'COMPLETED') { 'None' } else { 'ContinueInstallation' }
    }

    $historyEntry = [pscustomobject]@{
        State = $targetState
        PreviousState = $previousState
        StartedAtUtc = $now
        CompletedAtUtc = $null
        ToolkitVersion = $ToolkitVersion
        GiteaVersion = $resolvedGiteaVersion
        RunnerVersion = $resolvedRunnerVersion
        DatabaseEngine = $resolvedDatabaseEngine
        FailureCode = $FailureCode
        RetrySafe = if ($targetState -eq 'FAILED') { [bool]$RetrySafe } else { $null }
        NextStep = $resolvedNextStep
    }

    if ($history.Count -gt 0 -and $null -eq $history[-1].CompletedAtUtc) {
        $history[-1].CompletedAtUtc = $now
    }
    $history += $historyEntry

    $configurationHash = $current.ConfigHash
    if ($PSBoundParameters.ContainsKey('Configuration')) {
        $configurationHash = Get-GiteaConfigurationHash -Configuration $Configuration
    }

    $payload = [ordered]@{
        SchemaVersion = 1
        CurrentState = $targetState
        UpdatedAtUtc = $now
        ToolkitVersion = $ToolkitVersion
        GiteaVersion = $resolvedGiteaVersion
        RunnerVersion = $resolvedRunnerVersion
        DatabaseEngine = $resolvedDatabaseEngine
        ConfigHash = $configurationHash
        FailureCode = $FailureCode
        RetrySafe = if ($targetState -eq 'FAILED') { [bool]$RetrySafe } else { $null }
        NextStep = $resolvedNextStep
        History = $history
    }
    $protectedPayload = Protect-GiteaStatePayload -Payload $payload

    if (-not $PSCmdlet.ShouldProcess($resolvedPath, "Set installation state to $targetState")) {
        return [pscustomobject]@{
            Path = $resolvedPath
            CurrentState = $targetState
            Changed = $false
            Planned = $true
        }
    }

    Write-GiteaJsonAtomically -Path $resolvedPath -Value $protectedPayload
    return [pscustomobject]@{
        Path = $resolvedPath
        CurrentState = $targetState
        Changed = $true
        Planned = $false
    }
}

function New-GiteaInstallationLock {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$InstallationId,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$GiteaVersion,
        [string]$RunnerVersion,
        [Parameter(Mandatory = $true)][ValidateSet('SQLite', 'PostgreSQL')][string]$DatabaseEngine,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$InstallationPath,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$DataPath,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$RootUrl,
        [Parameter(Mandatory = $true)][ValidateRange(1, 65535)][int]$HttpPort,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$ToolkitVersion,
        [Parameter(Mandatory = $true)][ValidateNotNull()][object]$Configuration
    )

    $resolvedPath = Resolve-GiteaStatePath -Path $Path
    $attributes = Get-GiteaPathAttributes -Path $resolvedPath
    if ($null -ne $attributes -and ($attributes -band [System.IO.FileAttributes]::Directory)) {
        throw 'The installation lock path points to a directory.'
    }
    if ($null -ne $attributes) {
        throw "An installation lock already exists at '$resolvedPath'; it will not be overwritten."
    }

    $rootUri = $null
    if (-not [System.Uri]::TryCreate($RootUrl, [System.UriKind]::Absolute, [ref]$rootUri) -or
        -not [string]::IsNullOrEmpty($rootUri.UserInfo) -or
        $rootUri.Scheme -notin @('http', 'https') -or
        -not $rootUri.AbsolutePath.EndsWith('/')) {
        throw 'RootUrl must be an absolute HTTP or HTTPS URL ending in a slash and without embedded credentials.'
    }

    $payload = [ordered]@{
        SchemaVersion = 1
        InstallationId = $InstallationId
        GiteaVersion = $GiteaVersion
        RunnerVersion = $RunnerVersion
        DatabaseEngine = $DatabaseEngine
        InstallationPath = [System.IO.Path]::GetFullPath($InstallationPath)
        DataPath = [System.IO.Path]::GetFullPath($DataPath)
        RootUrl = $rootUri.AbsoluteUri
        HttpPort = $HttpPort
        InstalledAtUtc = [DateTime]::UtcNow.ToString('o')
        ToolkitVersion = $ToolkitVersion
        ConfigHash = Get-GiteaConfigurationHash -Configuration $Configuration
    }
    $protectedPayload = Protect-GiteaStatePayload -Payload $payload

    if (-not $PSCmdlet.ShouldProcess($resolvedPath, 'Create installation lock')) {
        return [pscustomobject]@{
            Path = $resolvedPath
            Created = $false
            Planned = $true
        }
    }

    Write-GiteaJsonAtomically -Path $resolvedPath -Value $protectedPayload -CreateNew
    return [pscustomobject]@{
        Path = $resolvedPath
        Created = $true
        Planned = $false
    }
}

function Test-GiteaInstallationLock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Path,
        [object]$Configuration
    )

    $resolvedPath = Resolve-GiteaStatePath -Path $Path
    $attributes = Get-GiteaPathAttributes -Path $resolvedPath
    if ($null -eq $attributes) {
        return [pscustomobject]@{
            IsValid = $false
            Errors = @('Installation lock was not found.')
            InstallationId = $null
            ConfigMatches = $null
        }
    }
    if ($attributes -band [System.IO.FileAttributes]::Directory) {
        return [pscustomobject]@{
            IsValid = $false
            Errors = @('Installation lock path points to a directory.')
            InstallationId = $null
            ConfigMatches = $null
        }
    }

    try {
        $json = Get-Content -LiteralPath $resolvedPath -Raw -ErrorAction Stop
    }
    catch {
        return [pscustomobject]@{
            IsValid = $false
            Errors = @('Installation lock could not be read.')
            InstallationId = $null
            ConfigMatches = $null
        }
    }
    try {
        $lock = $json | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return [pscustomobject]@{
            IsValid = $false
            Errors = @('Installation lock is not valid JSON.')
            InstallationId = $null
            ConfigMatches = $null
        }
    }

    $requiredProperties = @(
        'SchemaVersion', 'InstallationId', 'GiteaVersion', 'RunnerVersion', 'DatabaseEngine',
        'InstallationPath', 'DataPath', 'RootUrl', 'HttpPort', 'InstalledAtUtc',
        'ToolkitVersion', 'ConfigHash', 'IntegrityHash'
    )
    if ($lock -isnot [System.Management.Automation.PSCustomObject] -or
        @($lock.PSObject.Properties.Name | Where-Object { $_ -in $requiredProperties }).Count -ne $requiredProperties.Count -or
        $lock.SchemaVersion -ne 1 -or [string]::IsNullOrWhiteSpace([string]$lock.IntegrityHash) -or
        $lock.IntegrityHash -ne (Get-GiteaStatePayloadHash -Payload $lock)) {
        return [pscustomobject]@{
            IsValid = $false
            Errors = @('Installation lock failed its schema or integrity check.')
            InstallationId = $null
            ConfigMatches = $null
        }
    }

    $configMatches = $null
    $errors = @()
    if ($PSBoundParameters.ContainsKey('Configuration')) {
        $configMatches = ((Get-GiteaConfigurationHash -Configuration $Configuration) -eq $lock.ConfigHash)
        if (-not $configMatches) {
            $errors += 'Configuration hash does not match the installation lock.'
        }
    }

    return [pscustomobject]@{
        IsValid = ($errors.Count -eq 0)
        Errors = $errors
        InstallationId = $lock.InstallationId
        ConfigMatches = $configMatches
    }
}

Export-ModuleMember -Function @(
    'Get-GiteaConfigurationHash'
    'Get-GiteaInstallationState'
    'Set-GiteaInstallationState'
    'New-GiteaInstallationLock'
    'Test-GiteaInstallationLock'
)
