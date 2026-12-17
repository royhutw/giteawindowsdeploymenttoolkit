Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ManifestProperties = @('SchemaVersion', 'Packages')
$script:PackageProperties = @(
    'Name', 'Version', 'Platform', 'Architecture', 'Source', 'FileName', 'SHA256', 'DownloadedAtUtc'
)
$script:PackageInputProperties = @(
    'Name', 'Version', 'Platform', 'Architecture', 'Source', 'FileName', 'SHA256', 'DownloadedAtUtc'
)

function Get-GiteaObjectPropertyNames {
    param([Parameter(Mandatory = $true)][object]$Object)

    if ($Object -is [System.Collections.IDictionary]) {
        return @($Object.Keys | ForEach-Object { [string]$_ })
    }

    if ($Object -is [System.Management.Automation.PSCustomObject]) {
        return @(
            $Object.PSObject.Properties |
                Where-Object { $_.MemberType -in @('NoteProperty', 'Property') } |
                ForEach-Object { $_.Name }
        )
    }

    return @()
}

function Get-GiteaObjectPropertyValue {
    param(
        [Parameter(Mandatory = $true)][object]$Object,
        [Parameter(Mandatory = $true)][string]$Name
    )

    if ($Object -is [System.Collections.IDictionary]) {
        foreach ($key in $Object.Keys) {
            if ([string]::Equals([string]$key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
                return ,$Object[$key]
            }
        }

        return $null
    }

    if ($Object -is [System.Management.Automation.PSCustomObject]) {
        $property = $Object.PSObject.Properties[$Name]
        if ($null -ne $property) {
            return ,$property.Value
        }
    }

    return $null
}

function Add-GiteaPackageValidationError {
    param(
        [AllowEmptyCollection()]
        [Parameter(Mandatory = $true)][System.Collections.Generic.List[string]]$Errors,
        [Parameter(Mandatory = $true)][string]$Message
    )

    $Errors.Add($Message)
}

function ConvertTo-GiteaUtcTimestamp {
    param([AllowNull()][object]$Value)

    if ($Value -is [DateTime]) {
        if ($Value.Kind -ne [DateTimeKind]::Utc) {
            return $null
        }
        return $Value.ToUniversalTime().ToString('o')
    }
    if ($Value -is [DateTimeOffset]) {
        if ($Value.Offset -ne [TimeSpan]::Zero) {
            return $null
        }
        return $Value.UtcDateTime.ToString('o')
    }

    if ([string]$Value -notmatch '(?i)(?:Z|\+00:00|-00:00)$') {
        return $null
    }

    $timestamp = [DateTimeOffset]::MinValue
    if (-not [DateTimeOffset]::TryParse(
        [string]$Value,
        [System.Globalization.CultureInfo]::InvariantCulture,
        [System.Globalization.DateTimeStyles]::RoundtripKind,
        [ref]$timestamp
    ) -or $timestamp.Offset -ne [TimeSpan]::Zero) {
        return $null
    }

    return $timestamp.UtcDateTime.ToString('o')
}

function Test-GiteaPackageEntry {
    param(
        [AllowNull()]
        [Parameter(Mandatory = $true)][object]$Package,
        [AllowEmptyCollection()]
        [Parameter(Mandatory = $true)][System.Collections.Generic.List[string]]$Errors,
        [switch]$RequireDownloadDate
    )

    if ($null -eq $Package -or
        ($Package -isnot [System.Collections.IDictionary] -and
        $Package -isnot [System.Management.Automation.PSCustomObject])) {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'A package entry must be an object.'
        return
    }

    $allowedProperties = if ($RequireDownloadDate) { $script:PackageProperties } else { $script:PackageInputProperties }
    $propertyNames = @(Get-GiteaObjectPropertyNames -Object $Package)
    foreach ($propertyName in $propertyNames) {
        if ($propertyName -notin $allowedProperties) {
            Add-GiteaPackageValidationError -Errors $Errors -Message 'A package entry contains an unsupported property.'
        }
    }

    foreach ($requiredName in @('Name', 'Version', 'Platform', 'Architecture', 'Source', 'FileName', 'SHA256')) {
        if ($propertyNames -notcontains $requiredName) {
            Add-GiteaPackageValidationError -Errors $Errors -Message "Package entry is missing '$requiredName'."
        }
        elseif ((Get-GiteaObjectPropertyValue -Object $Package -Name $requiredName) -isnot [string]) {
            Add-GiteaPackageValidationError -Errors $Errors -Message "Package $requiredName must be a string."
        }
    }

    $name = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Name')
    if ($name -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'Package Name is invalid.'
    }

    $version = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Version')
    if ([string]::IsNullOrWhiteSpace($version) -or $version.Length -gt 128 -or
        $version -match '(?i)^(latest|pinned_version|pinned_runner_version)$' -or
        $version -match '[\x00-\x1f]') {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'Package Version must be an explicit, printable value.'
    }

    foreach ($fieldName in @('Platform', 'Architecture')) {
        $fieldValue = [string](Get-GiteaObjectPropertyValue -Object $Package -Name $fieldName)
        if ($fieldValue -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') {
            Add-GiteaPackageValidationError -Errors $Errors -Message "Package $fieldName is invalid."
        }
    }

    $source = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Source')
    $sourceUri = $null
    if (-not [System.Uri]::TryCreate($source, [System.UriKind]::Absolute, [ref]$sourceUri) -or
        $sourceUri.Scheme -ne 'https' -or
        [string]::IsNullOrWhiteSpace($sourceUri.Host) -or
        -not [string]::IsNullOrEmpty($sourceUri.UserInfo) -or
        -not [string]::IsNullOrEmpty($sourceUri.Query) -or
        -not [string]::IsNullOrEmpty($sourceUri.Fragment)) {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'Package Source must be an HTTPS URL without credentials, query, or fragment.'
    }

    $fileName = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'FileName')
    if ([string]::IsNullOrWhiteSpace($fileName) -or
        [string]::Equals($fileName, '.', [System.StringComparison]::Ordinal) -or
        [string]::Equals($fileName, '..', [System.StringComparison]::Ordinal) -or
        -not [string]::Equals([System.IO.Path]::GetFileName($fileName), $fileName, [System.StringComparison]::Ordinal) -or
        [string]::Equals($fileName, 'packages.manifest.json', [System.StringComparison]::OrdinalIgnoreCase) -or
        $fileName -match '[<>:"/\\|?*\x00-\x1f]' -or
        $fileName -match '[ .]$' -or
        $fileName -match '^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)') {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'Package FileName must be a safe file name.'
    }

    $sha256 = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')
    if ($sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'Package SHA256 must contain exactly 64 hexadecimal characters.'
    }

    if ($RequireDownloadDate -or $propertyNames -contains 'DownloadedAtUtc') {
        $downloadedAt = Get-GiteaObjectPropertyValue -Object $Package -Name 'DownloadedAtUtc'
        if ($null -eq (ConvertTo-GiteaUtcTimestamp -Value $downloadedAt)) {
            Add-GiteaPackageValidationError -Errors $Errors -Message 'Package DownloadedAtUtc must be a UTC timestamp.'
        }
    }
}

function Test-GiteaPackageManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Manifest
    )

    $errors = New-Object 'System.Collections.Generic.List[string]'
    if ($Manifest -isnot [System.Collections.IDictionary] -and
        $Manifest -isnot [System.Management.Automation.PSCustomObject]) {
        Add-GiteaPackageValidationError -Errors $errors -Message 'The package manifest must be an object.'
        return [pscustomobject]@{ IsValid = $false; Errors = @($errors.ToArray()) }
    }

    $propertyNames = @(Get-GiteaObjectPropertyNames -Object $Manifest)
    foreach ($propertyName in $propertyNames) {
        if ($propertyName -notin $script:ManifestProperties) {
            Add-GiteaPackageValidationError -Errors $errors -Message 'The package manifest contains an unsupported property.'
        }
    }
    foreach ($requiredName in $script:ManifestProperties) {
        if ($propertyNames -notcontains $requiredName) {
            Add-GiteaPackageValidationError -Errors $errors -Message "The package manifest is missing '$requiredName'."
        }
    }

    $schemaVersion = Get-GiteaObjectPropertyValue -Object $Manifest -Name 'SchemaVersion'
    if (($schemaVersion -isnot [int] -and $schemaVersion -isnot [long]) -or $schemaVersion -ne 1) {
        Add-GiteaPackageValidationError -Errors $errors -Message 'The package manifest schema version is unsupported.'
    }

    $packages = Get-GiteaObjectPropertyValue -Object $Manifest -Name 'Packages'
    if ($null -eq $packages -or $packages -is [string] -or
        ($packages -isnot [System.Collections.IEnumerable])) {
        Add-GiteaPackageValidationError -Errors $errors -Message 'Packages must be a collection.'
        return [pscustomobject]@{ IsValid = ($errors.Count -eq 0); Errors = @($errors.ToArray()) }
    }

    $seenIdentities = @{}
    $seenFileNames = @{}
    foreach ($package in $packages) {
        $entryErrors = New-Object 'System.Collections.Generic.List[string]'
        Test-GiteaPackageEntry -Package $package -Errors $entryErrors -RequireDownloadDate
        foreach ($entryError in $entryErrors) {
            Add-GiteaPackageValidationError -Errors $errors -Message $entryError
        }
        if ($null -eq $package -or
            ($package -isnot [System.Collections.IDictionary] -and
                $package -isnot [System.Management.Automation.PSCustomObject])) {
            continue
        }

        $name = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'Name')
        $version = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'Version')
        $platform = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'Platform')
        $architecture = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'Architecture')
        $fileName = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'FileName')
        if ($name -and $version -and $platform -and $architecture) {
            $identity = [string]::Join([char]0, @($name, $version, $platform, $architecture)).ToLowerInvariant()
            if ($seenIdentities.ContainsKey($identity)) {
                Add-GiteaPackageValidationError -Errors $errors -Message 'The package manifest contains a duplicate package identity.'
            }
            else {
                $seenIdentities[$identity] = $true
            }
        }
        if ($fileName) {
            $fileKey = $fileName.ToLowerInvariant()
            if ($seenFileNames.ContainsKey($fileKey)) {
                Add-GiteaPackageValidationError -Errors $errors -Message 'The package manifest contains a duplicate file name.'
            }
            else {
                $seenFileNames[$fileKey] = $true
            }
        }
    }

    return [pscustomobject]@{
        IsValid = ($errors.Count -eq 0)
        Errors = @($errors.ToArray())
    }
}

function Get-GiteaPackageIdentity {
    param([Parameter(Mandatory = $true)][object]$Package)

    $parts = @(
        [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Name')
        [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Version')
        [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Platform')
        [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Architecture')
    )
    return [string]::Join([char]0, $parts).ToLowerInvariant()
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

function Get-GiteaPackageHash {
    param([Parameter(Mandatory = $true)][string]$Path)

    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
}

function New-GiteaPackageManifestRecord {
    param(
        [Parameter(Mandatory = $true)][object]$Package,
        [Parameter(Mandatory = $true)][string]$DownloadedAtUtc
    )

    return [pscustomobject][ordered]@{
        Name = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Name')
        Version = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Version')
        Platform = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Platform')
        Architecture = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Architecture')
        Source = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Source')
        FileName = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'FileName')
        SHA256 = ([string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')).ToLowerInvariant()
        DownloadedAtUtc = $DownloadedAtUtc
    }
}

function Write-GiteaPackageManifestAtomically {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object]$Manifest
    )

    $directory = [System.IO.Path]::GetDirectoryName($Path)
    $json = ConvertTo-Json -InputObject $Manifest -Depth 100
    $encoding = New-Object System.Text.UTF8Encoding($false)
    do {
        $temporaryPath = Join-Path $directory ([System.IO.Path]::GetRandomFileName())
    } while ([System.IO.File]::Exists($temporaryPath) -or [System.IO.Directory]::Exists($temporaryPath))
    do {
        $backupPath = Join-Path $directory ([System.IO.Path]::GetRandomFileName())
    } while ([System.IO.File]::Exists($backupPath) -or [System.IO.Directory]::Exists($backupPath))
    $backupCreated = $false

    try {
        $stream = [System.IO.File]::Open(
            $temporaryPath,
            [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None
        )
        try {
            $bytes = $encoding.GetBytes($json)
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush()
        }
        finally {
            $stream.Dispose()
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

function Read-GiteaPackageManifest {
    param([Parameter(Mandatory = $true)][string]$Path)

    $attributes = Get-GiteaPathAttributes -Path $Path
    if ($null -eq $attributes) {
        return [pscustomobject]@{ SchemaVersion = 1; Packages = @() }
    }
    if ($attributes -band [System.IO.FileAttributes]::Directory) {
        throw 'The package manifest path points to a directory.'
    }

    try {
        $json = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
    }
    catch {
        throw 'The package manifest could not be read.'
    }
    try {
        $manifest = $json | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw 'The package manifest is not valid JSON.'
    }

    $validation = Test-GiteaPackageManifest -Manifest $manifest
    if (-not $validation.IsValid) {
        throw 'The existing package manifest has an unsupported or invalid structure.'
    }
    return $manifest
}

function Test-GiteaPackageFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory = $true)][ValidateNotNull()][object]$Package
    )

    $errors = New-Object 'System.Collections.Generic.List[string]'
    Test-GiteaPackageEntry -Package $Package -Errors $errors
    if ($errors.Count -gt 0) {
        return [pscustomobject]@{
            IsValid = $false
            Errors = @($errors.ToArray())
            ActualSHA256 = $null
        }
    }

    $resolvedPath = [System.IO.Path]::GetFullPath($Path)
    $attributes = Get-GiteaPathAttributes -Path $resolvedPath
    if ($null -eq $attributes -or ($attributes -band [System.IO.FileAttributes]::Directory)) {
        return [pscustomobject]@{
            IsValid = $false
            Errors = @('Package file was not found.')
            ActualSHA256 = $null
        }
    }

    $actualHash = Get-GiteaPackageHash -Path $resolvedPath
    $expectedHash = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')
    $matches = [string]::Equals($actualHash, $expectedHash, [System.StringComparison]::OrdinalIgnoreCase)
    $resultErrors = if ($matches) { @() } else { @('Package SHA-256 does not match its manifest entry.') }
    return [pscustomobject]@{
        IsValid = $matches
        Errors = $resultErrors
        ActualSHA256 = $actualHash
    }
}

function Get-GiteaPackage {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Online', 'Offline')]
        [string]$Mode,

        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [object]$Package,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$DestinationDirectory,

        [string]$OfflinePackageDirectory
    )

    $packageErrors = New-Object 'System.Collections.Generic.List[string]'
    Test-GiteaPackageEntry -Package $Package -Errors $packageErrors
    if ($packageErrors.Count -gt 0) {
        throw 'Package metadata is invalid or contains unsupported properties.'
    }

    $resolvedDestinationDirectory = [System.IO.Path]::GetFullPath($DestinationDirectory)
    if (-not [System.IO.Directory]::Exists($resolvedDestinationDirectory)) {
        throw 'The package destination directory must already exist.'
    }

    $fileName = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'FileName')
    $destinationPath = Join-Path $resolvedDestinationDirectory $fileName
    $manifestPath = Join-Path $resolvedDestinationDirectory 'packages.manifest.json'
    $manifest = Read-GiteaPackageManifest -Path $manifestPath
    $packageIdentity = Get-GiteaPackageIdentity -Package $Package
    $manifestPackages = @($manifest.Packages)
    $matchingEntry = $null
    foreach ($entry in $manifestPackages) {
        if ((Get-GiteaPackageIdentity -Package $entry) -eq $packageIdentity) {
            $matchingEntry = $entry
        }
        if ([string]::Equals(
            [string](Get-GiteaObjectPropertyValue -Object $entry -Name 'FileName'),
            $fileName,
            [System.StringComparison]::OrdinalIgnoreCase
        ) -and (Get-GiteaPackageIdentity -Package $entry) -ne $packageIdentity) {
            throw 'The requested package file name conflicts with another manifest entry.'
        }
    }

    if ($null -ne $matchingEntry -and
        (-not [string]::Equals(
            [string](Get-GiteaObjectPropertyValue -Object $matchingEntry -Name 'FileName'),
            $fileName,
            [System.StringComparison]::OrdinalIgnoreCase
        ) -or
        -not [string]::Equals(
            [string](Get-GiteaObjectPropertyValue -Object $matchingEntry -Name 'SHA256'),
            [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256'),
            [System.StringComparison]::OrdinalIgnoreCase
        ) -or
        -not [string]::Equals(
            [string](Get-GiteaObjectPropertyValue -Object $matchingEntry -Name 'Source'),
            [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Source'),
            [System.StringComparison]::Ordinal
        ))) {
        throw 'The package identity conflicts with an existing manifest entry.'
    }

    $destinationAttributes = Get-GiteaPathAttributes -Path $destinationPath
    if ($null -ne $destinationAttributes -and ($destinationAttributes -band [System.IO.FileAttributes]::Directory)) {
        throw 'The package destination path points to a directory.'
    }
    $destinationExists = ($null -ne $destinationAttributes)
    if ($destinationExists) {
        $destinationHash = Get-GiteaPackageHash -Path $destinationPath
        $expectedHash = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')
        if (-not [string]::Equals($destinationHash, $expectedHash, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw 'A different file already exists at the package destination; it will not be overwritten.'
        }
        if ($null -ne $matchingEntry) {
            return [pscustomobject]@{
                Name = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Name')
                Version = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Version')
                Path = $destinationPath
                SHA256 = $destinationHash
                ManifestPath = $manifestPath
                AlreadyPresent = $true
                Planned = $false
                Changed = $false
            }
        }
        if ($null -eq (Get-GiteaObjectPropertyValue -Object $Package -Name 'DownloadedAtUtc')) {
            throw 'An existing verified package without a manifest entry requires DownloadedAtUtc metadata.'
        }
    }

    $providedDownloadDate = Get-GiteaObjectPropertyValue -Object $Package -Name 'DownloadedAtUtc'
    if ($Mode -eq 'Offline' -and $null -eq $providedDownloadDate -and $null -eq $matchingEntry) {
        throw 'Offline acquisition requires the original DownloadedAtUtc provenance.'
    }

    $sourcePath = $null
    if ($Mode -eq 'Offline') {
        if ([string]::IsNullOrWhiteSpace($OfflinePackageDirectory) -or
            -not [System.IO.Directory]::Exists([System.IO.Path]::GetFullPath($OfflinePackageDirectory))) {
            throw 'Offline mode requires an existing package directory.'
        }
        $sourcePath = Join-Path ([System.IO.Path]::GetFullPath($OfflinePackageDirectory)) $fileName
        $sourceAttributes = Get-GiteaPathAttributes -Path $sourcePath
        if ($null -eq $sourceAttributes -or ($sourceAttributes -band [System.IO.FileAttributes]::Directory)) {
            throw 'The offline package file was not found.'
        }
        $sourceHash = Get-GiteaPackageHash -Path $sourcePath
        $expectedHash = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')
        if (-not [string]::Equals($sourceHash, $expectedHash, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw 'The offline package SHA-256 does not match its manifest entry.'
        }
    }

    if (-not $PSCmdlet.ShouldProcess($destinationPath, 'Acquire and verify pinned package')) {
        return [pscustomobject]@{
            Name = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Name')
            Version = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Version')
            Path = $destinationPath
            SHA256 = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')
            ManifestPath = $manifestPath
            AlreadyPresent = $destinationExists
            Planned = $true
            Changed = $false
        }
    }

    $temporaryPath = Join-Path $resolvedDestinationDirectory ([System.IO.Path]::GetRandomFileName())
    while ([System.IO.File]::Exists($temporaryPath) -or [System.IO.Directory]::Exists($temporaryPath)) {
        $temporaryPath = Join-Path $resolvedDestinationDirectory ([System.IO.Path]::GetRandomFileName())
    }
    try {
        if (-not $destinationExists) {
            if ($Mode -eq 'Online') {
                $source = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Source')
                try {
                    Invoke-WebRequest -Uri $source -OutFile $temporaryPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop | Out-Null
                }
                catch {
                    throw 'Online package retrieval failed.'
                }
            }
            else {
                try {
                    [System.IO.File]::Copy($sourcePath, $temporaryPath, $false)
                }
                catch {
                    throw 'The offline package could not be staged.'
                }
            }

            $stagedHash = Get-GiteaPackageHash -Path $temporaryPath
            $expectedHash = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')
            if (-not [string]::Equals($stagedHash, $expectedHash, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw 'The acquired package SHA-256 does not match its manifest entry.'
            }

            [System.IO.File]::Move($temporaryPath, $destinationPath)
        }

        $now = [DateTime]::UtcNow.ToString('o')
        $downloadedAt = $now
        if ($Mode -eq 'Offline') {
            if ($null -ne $providedDownloadDate) {
                $downloadedAt = ConvertTo-GiteaUtcTimestamp -Value $providedDownloadDate
            }
            elseif ($null -ne $matchingEntry) {
                $downloadedAt = ConvertTo-GiteaUtcTimestamp -Value (
                    Get-GiteaObjectPropertyValue -Object $matchingEntry -Name 'DownloadedAtUtc'
                )
            }
        }
        elseif ($destinationExists) {
            $downloadedAt = ConvertTo-GiteaUtcTimestamp -Value (
                Get-GiteaObjectPropertyValue -Object $Package -Name 'DownloadedAtUtc'
            )
        }

        $newRecord = New-GiteaPackageManifestRecord -Package $Package -DownloadedAtUtc $downloadedAt
        if ($null -ne $matchingEntry) {
            $newPackages = @()
            foreach ($entry in $manifestPackages) {
                if ((Get-GiteaPackageIdentity -Package $entry) -eq $packageIdentity) {
                    $newPackages += $newRecord
                }
                else {
                    $newPackages += $entry
                }
            }
        }
        else {
            $newPackages = @($manifestPackages + $newRecord)
        }
        $updatedManifest = [pscustomobject][ordered]@{
            SchemaVersion = 1
            Packages = $newPackages
        }

        $validation = Test-GiteaPackageManifest -Manifest $updatedManifest
        if (-not $validation.IsValid) {
            throw "The updated package manifest failed validation: $($validation.Errors -join ' ')"
        }
        $finalHash = Get-GiteaPackageHash -Path $destinationPath
        $expectedHash = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')
        if (-not [string]::Equals($finalHash, $expectedHash, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw 'The package changed before its manifest could be committed.'
        }
        Write-GiteaPackageManifestAtomically -Path $manifestPath -Manifest $updatedManifest

        return [pscustomobject]@{
            Name = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Name')
            Version = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Version')
            Path = $destinationPath
            SHA256 = $finalHash
            ManifestPath = $manifestPath
            AlreadyPresent = $destinationExists
            Planned = $false
            Changed = $true
        }
    }
    finally {
        if ([System.IO.File]::Exists($temporaryPath)) {
            [System.IO.File]::Delete($temporaryPath)
        }
    }
}

Export-ModuleMember -Function @(
    'Test-GiteaPackageManifest'
    'Test-GiteaPackageFile'
    'Get-GiteaPackage'
)
