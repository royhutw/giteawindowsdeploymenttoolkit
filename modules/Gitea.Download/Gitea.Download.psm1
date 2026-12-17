Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ManifestProperties = @('SchemaVersion', 'Packages')
$script:PackageProperties = @(
    'Name', 'Version', 'ReleaseChannel', 'Platform', 'Architecture', 'Source', 'FileName', 'SHA256', 'Approval'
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
        [Parameter(Mandatory = $true)][System.Collections.Generic.List[string]]$Errors
    )

    if ($null -eq $Package -or
        ($Package -isnot [System.Collections.IDictionary] -and
        $Package -isnot [System.Management.Automation.PSCustomObject])) {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'A package entry must be an object.'
        return
    }

    $propertyNames = @(Get-GiteaObjectPropertyNames -Object $Package)
    foreach ($propertyName in $propertyNames) {
        if ($propertyName -notin $script:PackageProperties) {
            Add-GiteaPackageValidationError -Errors $Errors -Message 'A package entry contains an unsupported property.'
        }
    }

    foreach ($requiredName in @('Name', 'Version', 'ReleaseChannel', 'Platform', 'Architecture', 'Source', 'FileName', 'SHA256')) {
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
        $version -match '(?i)^(latest|pinned.*version)$' -or
        $version -match '[\x00-\x1f]') {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'Package Version must be an explicit, printable value.'
    }

    $releaseChannel = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'ReleaseChannel')
    if ($releaseChannel -notin @('Stable', 'PreRelease')) {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'Package ReleaseChannel must be Stable or PreRelease.'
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

    $hasApproval = $propertyNames -contains 'Approval'
    $approval = Get-GiteaObjectPropertyValue -Object $Package -Name 'Approval'
    if ($releaseChannel -eq 'Stable' -and $hasApproval) {
        Add-GiteaPackageValidationError -Errors $Errors -Message 'Stable package entries must not contain an approval record.'
    }
    elseif ($releaseChannel -eq 'PreRelease') {
        if (-not $hasApproval -or $null -eq $approval -or
            ($approval -isnot [System.Collections.IDictionary] -and
            $approval -isnot [System.Management.Automation.PSCustomObject])) {
            Add-GiteaPackageValidationError -Errors $Errors -Message 'PreRelease package entries require an approval record.'
        }
        else {
            $approvalProperties = @('ApprovedBy', 'ApprovedAtUtc', 'PackageVersion', 'SHA256', 'Rationale')
            $approvalNames = @(Get-GiteaObjectPropertyNames -Object $approval)
            foreach ($approvalName in $approvalNames) {
                if ($approvalName -notin $approvalProperties) {
                    Add-GiteaPackageValidationError -Errors $Errors -Message 'The package approval record contains an unsupported property.'
                }
            }
            foreach ($requiredName in $approvalProperties) {
                if ($approvalNames -notcontains $requiredName) {
                    Add-GiteaPackageValidationError -Errors $Errors -Message "The package approval record is missing '$requiredName'."
                }
            }

            $approvedBy = Get-GiteaObjectPropertyValue -Object $approval -Name 'ApprovedBy'
            if ($approvedBy -isnot [string] -or [string]::IsNullOrWhiteSpace($approvedBy) -or
                $approvedBy.Length -gt 128 -or $approvedBy -match '[\x00-\x1f]') {
                Add-GiteaPackageValidationError -Errors $Errors -Message 'Approval ApprovedBy must be a non-empty printable string of at most 128 characters.'
            }

            $approvedAt = Get-GiteaObjectPropertyValue -Object $approval -Name 'ApprovedAtUtc'
            if ($null -eq (ConvertTo-GiteaUtcTimestamp -Value $approvedAt)) {
                Add-GiteaPackageValidationError -Errors $Errors -Message 'Approval ApprovedAtUtc must be a UTC timestamp.'
            }

            $approvedVersion = Get-GiteaObjectPropertyValue -Object $approval -Name 'PackageVersion'
            if ($approvedVersion -isnot [string] -or
                -not [string]::Equals([string]$approvedVersion, $version, [System.StringComparison]::Ordinal)) {
                Add-GiteaPackageValidationError -Errors $Errors -Message 'Approval PackageVersion must match the package Version.'
            }

            $approvedHash = Get-GiteaObjectPropertyValue -Object $approval -Name 'SHA256'
            if ($approvedHash -isnot [string] -or
                -not [string]::Equals([string]$approvedHash, $sha256, [System.StringComparison]::OrdinalIgnoreCase)) {
                Add-GiteaPackageValidationError -Errors $Errors -Message 'Approval SHA256 must match the package SHA256.'
            }

            $rationale = Get-GiteaObjectPropertyValue -Object $approval -Name 'Rationale'
            if ($rationale -isnot [string] -or [string]::IsNullOrWhiteSpace($rationale) -or
                $rationale.Length -gt 2048 -or $rationale -match '[\x00-\x08\x0b\x0c\x0e-\x1f]') {
                Add-GiteaPackageValidationError -Errors $Errors -Message 'Approval Rationale must be a non-empty printable string of at most 2048 characters.'
            }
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
    if (($schemaVersion -isnot [int] -and $schemaVersion -isnot [long]) -or $schemaVersion -ne 2) {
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
        Test-GiteaPackageEntry -Package $package -Errors $entryErrors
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
        $releaseChannel = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'ReleaseChannel')
        $platform = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'Platform')
        $architecture = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'Architecture')
        $fileName = [string](Get-GiteaObjectPropertyValue -Object $package -Name 'FileName')
        if ($name -and $version -and $platform -and $architecture) {
            $identity = [string]::Join([char]0, @($name, $version, $releaseChannel, $platform, $architecture)).ToLowerInvariant()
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

function Import-GiteaPackageManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $resolvedPath = [System.IO.Path]::GetFullPath($Path)
    $attributes = Get-GiteaPathAttributes -Path $resolvedPath
    if ($null -eq $attributes) {
        throw 'The package manifest file was not found.'
    }
    if ($attributes -band [System.IO.FileAttributes]::Directory) {
        throw 'The package manifest path points to a directory.'
    }

    try {
        $json = Get-Content -LiteralPath $resolvedPath -Raw -ErrorAction Stop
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
        throw "The package manifest is invalid: $($validation.Errors -join ' ')"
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
        [ValidateNotNullOrEmpty()]
        [string]$ManifestPath,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Version,

        [ValidateSet('Stable', 'PreRelease')]
        [string]$ReleaseChannel = 'Stable',

        [ValidateNotNullOrEmpty()]
        [string]$Platform = 'windows',

        [ValidateNotNullOrEmpty()]
        [string]$Architecture = 'amd64',

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$DestinationDirectory,

        [string]$OfflinePackageDirectory
    )

    $resolvedManifestPath = [System.IO.Path]::GetFullPath($ManifestPath)
    $manifest = Import-GiteaPackageManifest -Path $resolvedManifestPath
    $matchingPackages = @(
        foreach ($entry in $manifest.Packages) {
            $entryName = [string](Get-GiteaObjectPropertyValue -Object $entry -Name 'Name')
            $entryVersion = [string](Get-GiteaObjectPropertyValue -Object $entry -Name 'Version')
            $entryChannel = [string](Get-GiteaObjectPropertyValue -Object $entry -Name 'ReleaseChannel')
            $entryPlatform = [string](Get-GiteaObjectPropertyValue -Object $entry -Name 'Platform')
            $entryArchitecture = [string](Get-GiteaObjectPropertyValue -Object $entry -Name 'Architecture')
            if ([string]::Equals($entryName, $Name, [System.StringComparison]::OrdinalIgnoreCase) -and
                [string]::Equals($entryVersion, $Version, [System.StringComparison]::Ordinal) -and
                [string]::Equals($entryChannel, $ReleaseChannel, [System.StringComparison]::OrdinalIgnoreCase) -and
                [string]::Equals($entryPlatform, $Platform, [System.StringComparison]::OrdinalIgnoreCase) -and
                [string]::Equals($entryArchitecture, $Architecture, [System.StringComparison]::OrdinalIgnoreCase)) {
                $entry
            }
        }
    )
    if ($matchingPackages.Count -ne 1) {
        throw 'The package manifest does not contain exactly one entry matching the requested package.'
    }
    $Package = $matchingPackages[0]

    $resolvedDestinationDirectory = [System.IO.Path]::GetFullPath($DestinationDirectory)
    if (-not [System.IO.Directory]::Exists($resolvedDestinationDirectory)) {
        throw 'The package destination directory must already exist.'
    }

    $fileName = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'FileName')
    $destinationPath = Join-Path $resolvedDestinationDirectory $fileName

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
        return [pscustomobject]@{
            Name = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Name')
            Version = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Version')
            Path = $destinationPath
            SHA256 = $destinationHash
            ManifestPath = $resolvedManifestPath
            AlreadyPresent = $true
            Planned = $false
            Changed = $false
        }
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
            ManifestPath = $resolvedManifestPath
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

        $finalHash = Get-GiteaPackageHash -Path $destinationPath
        $expectedHash = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'SHA256')
        if (-not [string]::Equals($finalHash, $expectedHash, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw 'The acquired package changed after verification.'
        }

        return [pscustomobject]@{
            Name = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Name')
            Version = [string](Get-GiteaObjectPropertyValue -Object $Package -Name 'Version')
            Path = $destinationPath
            SHA256 = $finalHash
            ManifestPath = $resolvedManifestPath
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
    'Import-GiteaPackageManifest'
    'Test-GiteaPackageManifest'
    'Test-GiteaPackageFile'
    'Get-GiteaPackage'
)
