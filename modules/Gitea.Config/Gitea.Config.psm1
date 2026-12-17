Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$commonModulePath = Join-Path $PSScriptRoot '..\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $commonModulePath -ErrorAction Stop
$downloadModulePath = Join-Path $PSScriptRoot '..\Gitea.Download\Gitea.Download.psd1'
Import-Module -Name $downloadModulePath -ErrorAction Stop

function Test-GiteaDictionary {
    param([object]$Value)

    return ($null -ne $Value -and $Value -is [System.Collections.IDictionary])
}

function Test-GiteaKey {
    param(
        [System.Collections.IDictionary]$Dictionary,
        [string]$Name
    )

    foreach ($key in $Dictionary.Keys) {
        if ([string]::Equals([string]$key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    return $false
}

function Get-GiteaValue {
    param(
        [System.Collections.IDictionary]$Dictionary,
        [string]$Name
    )

    foreach ($key in $Dictionary.Keys) {
        if ([string]::Equals([string]$key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
            $value = $Dictionary[$key]
            if ($value -is [array]) {
                return ,$value
            }
            return $value
        }
    }

    return $null
}

function Get-GiteaObjectValue {
    param(
        [AllowNull()][object]$Object,
        [string]$Name
    )

    if (Test-GiteaDictionary $Object) {
        return Get-GiteaValue -Dictionary $Object -Name $Name
    }

    if ($null -ne $Object -and $Object -is [System.Management.Automation.PSCustomObject]) {
        $property = $Object.PSObject.Properties[$Name]
        if ($null -ne $property) {
            return ,$property.Value
        }
    }

    return $null
}

function Set-GiteaValue {
    param(
        [System.Collections.IDictionary]$Dictionary,
        [string]$Name,
        [object]$Value
    )

    foreach ($key in $Dictionary.Keys) {
        if ([string]::Equals([string]$key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
            $Dictionary[$key] = $Value
            return
        }
    }

    throw "Configuration property '$Name' does not exist."
}

function Add-GiteaValidationError {
    param(
        [System.Collections.Generic.List[object]]$Errors,
        [string]$Path,
        [string]$Message
    )

    $Errors.Add([pscustomobject]@{
        Path = $Path
        Message = $Message
    })
}

function Add-GiteaValidationWarning {
    param(
        [System.Collections.Generic.List[object]]$Warnings,
        [string]$Path,
        [string]$Message
    )

    $Warnings.Add([pscustomobject]@{
        Path = $Path
        Message = $Message
    })
}

function Test-GiteaAbsoluteWindowsPath {
    param([object]$Value)

    if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    return [System.Text.RegularExpressions.Regex]::IsMatch(
        $Value,
        '^(?:[A-Za-z]:[\\/]|\\\\[^\\/]+[\\/][^\\/]+)'
    )
}

function Test-GiteaInteger {
    param([object]$Value)

    return (
        $Value -is [byte] -or
        $Value -is [int16] -or
        $Value -is [int32] -or
        $Value -is [int64] -or
        $Value -is [uint16] -or
        $Value -is [uint32] -or
        $Value -is [uint64]
    )
}

function Test-GiteaValueType {
    param(
        [object]$Value,
        [string]$Type
    )

    if ($null -eq $Value) {
        return ($Type -eq 'NullablePath' -or $Type -eq 'NullableString')
    }

    switch ($Type) {
        'String' { return ($Value -is [string] -and -not [string]::IsNullOrWhiteSpace($Value)) }
        'NullableString' { return ($Value -is [string]) }
        'Path' { return (Test-GiteaAbsoluteWindowsPath -Value $Value) }
        'NullablePath' { return (Test-GiteaAbsoluteWindowsPath -Value $Value) }
        'Boolean' { return ($Value -is [bool]) }
        'Integer' { return (Test-GiteaInteger -Value $Value) }
        'Port' {
            return ((Test-GiteaInteger -Value $Value) -and [long]$Value -ge 1 -and [long]$Value -le 65535)
        }
        'StringArray' {
            if ($Value -isnot [System.Collections.IEnumerable] -or $Value -is [string]) {
                return $false
            }

            foreach ($item in $Value) {
                if ($item -isnot [string] -or [string]::IsNullOrWhiteSpace($item)) {
                    return $false
                }
            }

            return $true
        }
        default { throw "Unsupported configuration value type '$Type'." }
    }
}

function Test-GiteaSensitivePropertyName {
    param([string]$Name)

    if ($Name -match '^(?i:PasswordMode|PasswordNeverExpires|SecretProvider|PrivateKeyPath)$') {
        return $false
    }

    return ($Name -match '(?i)(password|token|secret|private.?key|\.runner|credential)')
}

function Find-GiteaSensitiveProperties {
    param(
        [object]$Value,
        [string]$Prefix,
        [System.Collections.Generic.List[object]]$Errors
    )

    if (-not (Test-GiteaDictionary -Value $Value)) {
        return
    }

    foreach ($key in $Value.Keys) {
        $keyName = [string]$key
        $propertyPath = if ([string]::IsNullOrEmpty($Prefix)) { $keyName } else { "$Prefix.$keyName" }
        if (Test-GiteaSensitivePropertyName -Name $keyName) {
            Add-GiteaValidationError -Errors $Errors -Path $propertyPath -Message 'Secret-bearing properties are not allowed in PSD1 configuration.'
        }

        Find-GiteaSensitiveProperties -Value $Value[$key] -Prefix $propertyPath -Errors $Errors
    }
}

function Test-GiteaSectionKeys {
    param(
        [System.Collections.IDictionary]$Section,
        [string]$Path,
        [string[]]$AllowedKeys,
        [System.Collections.Generic.List[object]]$Errors
    )

    foreach ($key in $Section.Keys) {
        if ($key -isnot [string] -or $AllowedKeys -notcontains [string]$key) {
            Add-GiteaValidationError -Errors $Errors -Path "$Path.$key" -Message 'Unknown configuration property.'
        }
    }
}

function Test-GiteaField {
    param(
        [System.Collections.IDictionary]$Section,
        [string]$SectionPath,
        [string]$Name,
        [string]$Type,
        [bool]$Required,
        [System.Collections.Generic.List[object]]$Errors
    )

    $fieldPath = "$SectionPath.$Name"
    if (-not (Test-GiteaKey -Dictionary $Section -Name $Name)) {
        if ($Required) {
            Add-GiteaValidationError -Errors $Errors -Path $fieldPath -Message 'Required property is missing.'
        }
        return
    }

    $value = Get-GiteaValue -Dictionary $Section -Name $Name
    if (-not (Test-GiteaValueType -Value $value -Type $Type)) {
        Add-GiteaValidationError -Errors $Errors -Path $fieldPath -Message "Expected value type '$Type'."
    }
}

function Test-GiteaEnumField {
    param(
        [System.Collections.IDictionary]$Section,
        [string]$SectionPath,
        [string]$Name,
        [string[]]$AllowedValues,
        [bool]$Required,
        [System.Collections.Generic.List[object]]$Errors
    )

    Test-GiteaField -Section $Section -SectionPath $SectionPath -Name $Name -Type 'String' -Required $Required -Errors $Errors
    if (Test-GiteaKey -Dictionary $Section -Name $Name) {
        $value = Get-GiteaValue -Dictionary $Section -Name $Name
        if ($value -is [string] -and $AllowedValues -notcontains $value) {
            $matched = $false
            foreach ($allowedValue in $AllowedValues) {
                if ([string]::Equals($value, $allowedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $matched = $true
                    break
                }
            }

            if (-not $matched) {
                Add-GiteaValidationError -Errors $Errors -Path "$SectionPath.$Name" -Message "Allowed values: $($AllowedValues -join ', ')."
            }
        }
    }
}

function Test-GiteaPinnedVersion {
    param(
        [System.Collections.IDictionary]$Section,
        [string]$SectionPath,
        [string]$Name,
        [bool]$Required,
        [System.Collections.Generic.List[object]]$Errors
    )

    Test-GiteaField -Section $Section -SectionPath $SectionPath -Name $Name -Type 'String' -Required $Required -Errors $Errors
    if (Test-GiteaKey -Dictionary $Section -Name $Name) {
        $value = Get-GiteaValue -Dictionary $Section -Name $Name
        if ($value -is [string] -and (
            [string]::Equals($value, 'latest', [System.StringComparison]::OrdinalIgnoreCase) -or
            $value -match '(?i)^(PINNED|PLACEHOLDER)'
        )) {
            Add-GiteaValidationError -Errors $Errors -Path "$SectionPath.$Name" -Message 'Use an explicit release version; placeholders and latest are not valid.'
        }
    }
}

function Test-GiteaPortUniqueness {
    param(
        [System.Collections.IDictionary]$Configuration,
        [System.Collections.Generic.List[object]]$Errors
    )

    $ports = New-Object System.Collections.Generic.List[object]
    $gitea = Get-GiteaValue -Dictionary $Configuration -Name 'Gitea'
    $database = Get-GiteaValue -Dictionary $Configuration -Name 'Database'
    $tls = Get-GiteaValue -Dictionary $Configuration -Name 'TLS'

    if ((Test-GiteaDictionary $gitea) -and (Test-GiteaKey $gitea 'HttpPort')) {
        $ports.Add([pscustomobject]@{ Name = 'Gitea.HttpPort'; Value = (Get-GiteaValue $gitea 'HttpPort') })
    }
    if ((Test-GiteaDictionary $database) -and (Get-GiteaValue $database 'Engine') -eq 'PostgreSQL' -and (Test-GiteaKey $database 'Port')) {
        $ports.Add([pscustomobject]@{ Name = 'Database.Port'; Value = (Get-GiteaValue $database 'Port') })
    }
    if ((Test-GiteaDictionary $tls) -and (Get-GiteaValue $tls 'Mode') -eq 'HTTPS' -and (Test-GiteaKey $tls 'HttpsPort')) {
        $ports.Add([pscustomobject]@{ Name = 'TLS.HttpsPort'; Value = (Get-GiteaValue $tls 'HttpsPort') })
    }

    for ($left = 0; $left -lt $ports.Count; $left++) {
        for ($right = $left + 1; $right -lt $ports.Count; $right++) {
            if ((Test-GiteaInteger $ports[$left].Value) -and
                (Test-GiteaInteger $ports[$right].Value) -and
                [long]$ports[$left].Value -eq [long]$ports[$right].Value) {
                Add-GiteaValidationError -Errors $Errors -Path $ports[$right].Name -Message "Port conflicts with $($ports[$left].Name)."
            }
        }
    }
}

function Test-GiteaPathConflicts {
    param(
        [System.Collections.IDictionary]$Configuration,
        [System.Collections.Generic.List[object]]$Errors,
        [System.Collections.Generic.List[object]]$Warnings
    )

    $paths = Get-GiteaValue -Dictionary $Configuration -Name 'Paths'
    if (-not (Test-GiteaDictionary $paths)) {
        return
    }

    $exclusiveNames = @('Server', 'Runner', 'Data', 'Database', 'State', 'Packages', 'WinSW')
    for ($left = 0; $left -lt $exclusiveNames.Count; $left++) {
        $leftName = $exclusiveNames[$left]
        $leftPath = Get-GiteaValue -Dictionary $paths -Name $leftName
        if (-not (Test-GiteaAbsoluteWindowsPath $leftPath)) {
            continue
        }

        for ($right = $left + 1; $right -lt $exclusiveNames.Count; $right++) {
            $rightName = $exclusiveNames[$right]
            $rightPath = Get-GiteaValue -Dictionary $paths -Name $rightName
            if (-not (Test-GiteaAbsoluteWindowsPath $rightPath)) {
                continue
            }

            if ((Test-GiteaPathWithinRoot -Path $leftPath -Root $rightPath) -or
                (Test-GiteaPathWithinRoot -Path $rightPath -Root $leftPath)) {
                Add-GiteaValidationError -Errors $Errors -Path "Paths.$rightName" -Message "Path overlaps Paths.$leftName."
            }
        }
    }

    $rootPath = Get-GiteaValue -Dictionary $paths -Name 'Root'
    foreach ($name in $exclusiveNames) {
        $path = Get-GiteaValue -Dictionary $paths -Name $name
        if ((Test-GiteaAbsoluteWindowsPath $rootPath) -and
            (Test-GiteaAbsoluteWindowsPath $path) -and
            (-not (Test-GiteaPathWithinRoot -Path $path -Root $rootPath) -or
            [string]::Equals(
                (Resolve-GiteaPath -Path $path),
                (Resolve-GiteaPath -Path $rootPath),
                [System.StringComparison]::OrdinalIgnoreCase
            ))) {
            Add-GiteaValidationError -Errors $Errors -Path "Paths.$name" -Message 'Path must be a distinct directory under Paths.Root.'
        }
    }

    $backupPath = Get-GiteaValue -Dictionary $paths -Name 'Backup'
    if (Test-GiteaAbsoluteWindowsPath $backupPath) {
        foreach ($name in @('Server', 'Runner', 'Data', 'Database', 'State', 'Packages', 'WinSW')) {
            $sourcePath = Get-GiteaValue -Dictionary $paths -Name $name
            if ((Test-GiteaAbsoluteWindowsPath $sourcePath) -and
                ((Test-GiteaPathWithinRoot -Path $backupPath -Root $sourcePath) -or
                (Test-GiteaPathWithinRoot -Path $sourcePath -Root $backupPath))) {
                Add-GiteaValidationError -Errors $Errors -Path 'Paths.Backup' -Message "Backup path overlaps Paths.$name."
            }
        }
    }

    $postgreSql = Get-GiteaValue -Dictionary $Configuration -Name 'PostgreSQL'
    if (Test-GiteaDictionary $postgreSql) {
        $postgreSqlDataPath = Get-GiteaValue -Dictionary $postgreSql -Name 'DataPath'
        if (Test-GiteaAbsoluteWindowsPath $postgreSqlDataPath) {
            foreach ($name in @('Server', 'Runner', 'Data')) {
                $sourcePath = Get-GiteaValue -Dictionary $paths -Name $name
                if ((Test-GiteaAbsoluteWindowsPath $sourcePath) -and
                    ((Test-GiteaPathWithinRoot -Path $postgreSqlDataPath -Root $sourcePath) -or
                    (Test-GiteaPathWithinRoot -Path $sourcePath -Root $postgreSqlDataPath))) {
                    Add-GiteaValidationError -Errors $Errors -Path 'PostgreSQL.DataPath' -Message "PostgreSQL data path overlaps Paths.$name."
                }
            }
        }
    }

    if ((Test-GiteaAbsoluteWindowsPath $rootPath) -and
        (Test-GiteaAbsoluteWindowsPath $backupPath) -and
        $rootPath -match '^[A-Za-z]:' -and
        $backupPath -match '^[A-Za-z]:' -and
        [string]::Equals($rootPath.Substring(0, 2), $backupPath.Substring(0, 2), [System.StringComparison]::OrdinalIgnoreCase)) {
        Add-GiteaValidationWarning -Warnings $Warnings -Path 'Paths.Backup' -Message 'Backup and installation paths use the same drive; confirm backups are also stored off-host.'
    }
}

function Test-GiteaNetworkAddress {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    $parts = $Value.Split('/')
    if ($parts.Length -gt 2) {
        return $false
    }

    $address = $null
    if (-not [System.Net.IPAddress]::TryParse($parts[0], [ref]$address)) {
        return $false
    }
    if ($parts.Length -eq 1) {
        return $true
    }

    $prefix = 0
    if (-not [int]::TryParse($parts[1], [ref]$prefix)) {
        return $false
    }

    $maxPrefix = $address.GetAddressBytes().Length * 8
    return ($prefix -ge 0 -and $prefix -le $maxPrefix)
}

function Test-GiteaLoopbackHost {
    param([string]$Value)

    if ([string]::Equals($Value, 'localhost', [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }

    $address = $null
    return (
        [System.Net.IPAddress]::TryParse($Value, [ref]$address) -and
        [System.Net.IPAddress]::IsLoopback($address)
    )
}

function Test-GiteaConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$Configuration,

        [Parameter()]
        [AllowNull()]
        [object]$PackageManifest
    )

    $errors = New-Object 'System.Collections.Generic.List[object]'
    $warnings = New-Object 'System.Collections.Generic.List[object]'

    if (-not (Test-GiteaDictionary -Value $Configuration)) {
        Add-GiteaValidationError -Errors $errors -Path '$' -Message 'Configuration root must be a PSD1 hashtable.'
        return [pscustomobject]@{
            IsValid = $false
            Errors = @($errors.ToArray())
            Warnings = @()
        }
    }

    Find-GiteaSensitiveProperties -Value $Configuration -Prefix '' -Errors $errors

    $sectionRules = @(
        @{ Name = 'General'; Required = $true; Allowed = @('InstallationId', 'DeploymentMode', 'Environment') }
        @{ Name = 'Paths'; Required = $true; Allowed = @('Root', 'Server', 'Runner', 'Data', 'Database', 'Backup', 'State', 'Packages', 'WinSW') }
        @{ Name = 'Download'; Required = $true; Allowed = @('Mode', 'ManifestPath', 'OfflinePackagePath', 'VerifyHash') }
        @{ Name = 'Gitea'; Required = $true; Allowed = @('Version', 'Domain', 'RootUrl', 'HttpPort', 'RunMode') }
        @{ Name = 'Database'; Required = $true; Allowed = @('Engine', 'Host', 'Port', 'Name', 'User') }
        @{ Name = 'PostgreSQL'; Required = $false; Allowed = @('Version', 'InstallPath', 'DataPath', 'ListenAddress', 'ServiceName') }
        @{ Name = 'Accounts'; Required = $true; Allowed = @('GiteaService', 'PostgreSQLService', 'RunnerService') }
        @{ Name = 'Security'; Required = $true; Allowed = @('SecretProvider') }
        @{ Name = 'Admin'; Required = $true; Allowed = @('UserName', 'Email', 'PasswordMode') }
        @{ Name = 'Runner'; Required = $true; Allowed = @('Enabled', 'Version', 'DeploymentMode', 'Name', 'Labels', 'WorkDirectory') }
        @{ Name = 'WinSW'; Required = $true; Allowed = @('Version', 'ReleaseChannel') }
        @{ Name = 'Service'; Required = $true; Allowed = @('Wrapper', 'Gitea', 'Runner') }
        @{ Name = 'Firewall'; Required = $true; Allowed = @('Enabled', 'AllowedRemoteAddresses', 'HttpPort', 'HttpsEnabled') }
        @{ Name = 'TLS'; Required = $true; Allowed = @('Mode', 'CertificatePath', 'PrivateKeyPath', 'TrustedCaPath', 'HttpsPort') }
        @{ Name = 'Backup'; Required = $true; Allowed = @('Enabled', 'RetentionCount', 'Encrypt') }
        @{ Name = 'Restore'; Required = $true; Allowed = @('BackupSource', 'RequireApproval') }
    )

    $sections = @{}
    foreach ($rule in $sectionRules) {
        if (-not (Test-GiteaKey -Dictionary $Configuration -Name $rule.Name)) {
            if ($rule.Required) {
                Add-GiteaValidationError -Errors $errors -Path $rule.Name -Message 'Required section is missing.'
            }
            continue
        }

        $section = Get-GiteaValue -Dictionary $Configuration -Name $rule.Name
        if (-not (Test-GiteaDictionary -Value $section)) {
            Add-GiteaValidationError -Errors $errors -Path $rule.Name -Message 'Section must be a hashtable.'
            continue
        }

        $sections[$rule.Name] = $section
        Test-GiteaSectionKeys -Section $section -Path $rule.Name -AllowedKeys $rule.Allowed -Errors $errors
    }

    foreach ($key in $Configuration.Keys) {
        if ($key -isnot [string] -or $sectionRules.Name -notcontains [string]$key) {
            Add-GiteaValidationError -Errors $errors -Path ([string]$key) -Message 'Unknown configuration section.'
        }
    }

    $general = $sections['General']
    if ($null -ne $general) {
        Test-GiteaField $general 'General' 'InstallationId' 'String' $true $errors
        Test-GiteaEnumField $general 'General' 'DeploymentMode' @('SingleHost', 'SeparateRunnerHost') $true $errors
        Test-GiteaField $general 'General' 'Environment' 'String' $false $errors
    }

    $paths = $sections['Paths']
    if ($null -ne $paths) {
        foreach ($name in @('Root', 'Server', 'Runner', 'Data', 'Database', 'Backup', 'State', 'Packages', 'WinSW')) {
            Test-GiteaField $paths 'Paths' $name 'Path' $true $errors
        }
    }

    $download = $sections['Download']
    if ($null -ne $download) {
        Test-GiteaEnumField $download 'Download' 'Mode' @('Online', 'Offline') $true $errors
        Test-GiteaField $download 'Download' 'ManifestPath' 'Path' $true $errors
        Test-GiteaField $download 'Download' 'OfflinePackagePath' 'NullablePath' $false $errors
        Test-GiteaField $download 'Download' 'VerifyHash' 'Boolean' $true $errors
        if ((Get-GiteaValue $download 'Mode') -eq 'Offline' -and
            ([string]::IsNullOrWhiteSpace([string](Get-GiteaValue $download 'OfflinePackagePath')))) {
            Add-GiteaValidationError $errors 'Download.OfflinePackagePath' 'Offline mode requires a package directory.'
        }
        if ((Test-GiteaKey $download 'VerifyHash') -and (Get-GiteaValue $download 'VerifyHash') -ne $true) {
            Add-GiteaValidationError $errors 'Download.VerifyHash' 'Package hash verification must be enabled.'
        }
    }

    $gitea = $sections['Gitea']
    if ($null -ne $gitea) {
        Test-GiteaPinnedVersion $gitea 'Gitea' 'Version' $true $errors
        Test-GiteaField $gitea 'Gitea' 'Domain' 'String' $true $errors
        Test-GiteaField $gitea 'Gitea' 'RootUrl' 'String' $true $errors
        Test-GiteaField $gitea 'Gitea' 'HttpPort' 'Port' $true $errors
        Test-GiteaField $gitea 'Gitea' 'RunMode' 'String' $false $errors

        $domain = Get-GiteaValue $gitea 'Domain'
        if ($domain -is [string] -and [System.Uri]::CheckHostName($domain) -eq [System.UriHostNameType]::Unknown) {
            Add-GiteaValidationError $errors 'Gitea.Domain' 'Expected a valid DNS name or IP address.'
        }

        $rootUrl = Get-GiteaValue $gitea 'RootUrl'
        $parsedRootUrl = $null
        if ($rootUrl -is [string]) {
            if (-not [System.Uri]::TryCreate($rootUrl, [System.UriKind]::Absolute, [ref]$parsedRootUrl) -or
                -not $rootUrl.EndsWith('/', [System.StringComparison]::Ordinal)) {
                Add-GiteaValidationError $errors 'Gitea.RootUrl' 'Expected an absolute HTTP/HTTPS URL ending in a slash.'
            }
            elseif ($parsedRootUrl.Scheme -notin @('http', 'https') -or -not [string]::IsNullOrEmpty($parsedRootUrl.UserInfo)) {
                Add-GiteaValidationError $errors 'Gitea.RootUrl' 'Only HTTP/HTTPS URLs without embedded credentials are allowed.'
            }
        }
    }

    $database = $sections['Database']
    $databaseEngine = $null
    if ($null -ne $database) {
        Test-GiteaEnumField $database 'Database' 'Engine' @('SQLite', 'PostgreSQL') $true $errors
        $databaseEngine = Get-GiteaValue $database 'Engine'
        $isPostgreSql = [string]::Equals([string]$databaseEngine, 'PostgreSQL', [System.StringComparison]::OrdinalIgnoreCase)
        Test-GiteaField $database 'Database' 'Host' 'String' $isPostgreSql $errors
        Test-GiteaField $database 'Database' 'Port' 'Port' $isPostgreSql $errors
        Test-GiteaField $database 'Database' 'Name' 'String' $isPostgreSql $errors
        Test-GiteaField $database 'Database' 'User' 'String' $isPostgreSql $errors

        if ($isPostgreSql -and [string]::Equals([string](Get-GiteaValue $database 'User'), 'postgres', [System.StringComparison]::OrdinalIgnoreCase)) {
            Add-GiteaValidationError $errors 'Database.User' 'Gitea must not use the PostgreSQL superuser.'
        }
        if ($isPostgreSql -and $null -ne $general -and
            (Get-GiteaValue $general 'DeploymentMode') -eq 'SingleHost' -and
            (Get-GiteaValue $database 'Host') -is [string] -and
            -not (Test-GiteaLoopbackHost (Get-GiteaValue $database 'Host'))) {
            Add-GiteaValidationError $errors 'Database.Host' 'SingleHost PostgreSQL must use a loopback host.'
        }
        if (-not $isPostgreSql) {
            foreach ($postgresField in @('Host', 'Port', 'Name', 'User')) {
                if ((Test-GiteaKey $database $postgresField) -and $null -ne (Get-GiteaValue $database $postgresField)) {
                    Add-GiteaValidationError $errors "Database.$postgresField" 'PostgreSQL connection values must be omitted for SQLite.'
                }
            }
        }
    }

    $postgreSql = $sections['PostgreSQL']
    if ($null -ne $postgreSql -or [string]::Equals([string]$databaseEngine, 'PostgreSQL', [System.StringComparison]::OrdinalIgnoreCase)) {
        if ($null -eq $postgreSql) {
            Add-GiteaValidationError $errors 'PostgreSQL' 'PostgreSQL section is required when Database.Engine is PostgreSQL.'
        }
        else {
            $required = [string]::Equals([string]$databaseEngine, 'PostgreSQL', [System.StringComparison]::OrdinalIgnoreCase)
            Test-GiteaPinnedVersion $postgreSql 'PostgreSQL' 'Version' $required $errors
            Test-GiteaField $postgreSql 'PostgreSQL' 'InstallPath' 'Path' $required $errors
            Test-GiteaField $postgreSql 'PostgreSQL' 'DataPath' 'Path' $required $errors
            Test-GiteaField $postgreSql 'PostgreSQL' 'ListenAddress' 'String' $required $errors
            Test-GiteaField $postgreSql 'PostgreSQL' 'ServiceName' 'String' $required $errors

            $listenAddress = Get-GiteaValue $postgreSql 'ListenAddress'
            $parsedListenAddress = $null
            if ($listenAddress -is [string] -and -not [System.Net.IPAddress]::TryParse($listenAddress, [ref]$parsedListenAddress)) {
                Add-GiteaValidationError $errors 'PostgreSQL.ListenAddress' 'ListenAddress must be an explicit IP address.'
            }
            if ($null -ne $general -and
                (Get-GiteaValue $general 'DeploymentMode') -eq 'SingleHost' -and
                $listenAddress -is [string] -and
                -not (Test-GiteaLoopbackHost $listenAddress)) {
                Add-GiteaValidationError $errors 'PostgreSQL.ListenAddress' 'SingleHost PostgreSQL must listen on a loopback address.'
            }
        }
        if ($null -ne $postgreSql -and
            -not [string]::Equals([string]$databaseEngine, 'PostgreSQL', [System.StringComparison]::OrdinalIgnoreCase)) {
            Add-GiteaValidationError $errors 'PostgreSQL' 'PostgreSQL settings must be omitted when Database.Engine is SQLite.'
        }
    }

    $accounts = $sections['Accounts']
    if ($null -ne $accounts) {
        $enabledAccountNames = New-Object System.Collections.Generic.List[object]
        $enabledGroupNames = New-Object System.Collections.Generic.List[object]
        $accountRules = @(
            @{ Name = 'GiteaService'; Required = $true; ShouldBeEnabled = $true }
            @{ Name = 'PostgreSQLService'; Required = [string]::Equals([string]$databaseEngine, 'PostgreSQL', [System.StringComparison]::OrdinalIgnoreCase); ShouldBeEnabled = [string]::Equals([string]$databaseEngine, 'PostgreSQL', [System.StringComparison]::OrdinalIgnoreCase) }
            @{ Name = 'RunnerService'; Required = ((Test-GiteaDictionary $sections['Runner']) -and (Get-GiteaValue $sections['Runner'] 'Enabled') -eq $true); ShouldBeEnabled = ((Test-GiteaDictionary $sections['Runner']) -and (Get-GiteaValue $sections['Runner'] 'Enabled') -eq $true) }
        )

        foreach ($accountRule in $accountRules) {
            $accountName = $accountRule.Name
            if (-not (Test-GiteaKey $accounts $accountName)) {
                if ($accountRule.Required) {
                    Add-GiteaValidationError $errors "Accounts.$accountName" 'Required account definition is missing.'
                }
                continue
            }

            $account = Get-GiteaValue $accounts $accountName
            if (-not (Test-GiteaDictionary $account)) {
                Add-GiteaValidationError $errors "Accounts.$accountName" 'Account definition must be a hashtable.'
                continue
            }

            Test-GiteaSectionKeys $account "Accounts.$accountName" @('Enabled', 'AccountType', 'GroupName', 'UserName', 'PasswordMode', 'PasswordNeverExpires') $errors
            Test-GiteaField $account "Accounts.$accountName" 'Enabled' 'Boolean' $true $errors
            Test-GiteaEnumField $account "Accounts.$accountName" 'AccountType' @('Local') $true $errors
            Test-GiteaField $account "Accounts.$accountName" 'GroupName' 'String' $true $errors
            Test-GiteaField $account "Accounts.$accountName" 'UserName' 'String' $true $errors
            Test-GiteaEnumField $account "Accounts.$accountName" 'PasswordMode' @('Prompt', 'Generate', 'SecretProvider', 'ProtectedFile') ([bool](Get-GiteaValue $account 'Enabled')) $errors
            Test-GiteaField $account "Accounts.$accountName" 'PasswordNeverExpires' 'Boolean' $false $errors

            if ($accountRule.ShouldBeEnabled -and (Get-GiteaValue $account 'Enabled') -ne $true) {
                Add-GiteaValidationError $errors "Accounts.$accountName.Enabled" 'The account must be enabled for this deployment.'
            }
            if (-not $accountRule.Required -and (Get-GiteaValue $account 'Enabled') -eq $true) {
                Add-GiteaValidationError $errors "Accounts.$accountName.Enabled" 'This account must be disabled when its related feature is not enabled.'
            }
            if ((Get-GiteaValue $account 'Enabled') -eq $true -and
                (Get-GiteaValue $account 'UserName') -is [string]) {
                $userName = [string](Get-GiteaValue $account 'UserName')
                foreach ($existingName in $enabledAccountNames) {
                    if ([string]::Equals($userName, [string]$existingName.Value, [System.StringComparison]::OrdinalIgnoreCase)) {
                        Add-GiteaValidationError $errors "Accounts.$accountName.UserName" "Service account name conflicts with $($existingName.Path)."
                    }
                }
                $enabledAccountNames.Add([pscustomobject]@{
                    Path = "Accounts.$accountName.UserName"
                    Value = $userName
                })
            }
            if ((Get-GiteaValue $account 'Enabled') -eq $true -and
                (Get-GiteaValue $account 'GroupName') -is [string]) {
                $groupName = [string](Get-GiteaValue $account 'GroupName')
                foreach ($existingName in $enabledGroupNames) {
                    if ([string]::Equals($groupName, [string]$existingName.Value, [System.StringComparison]::OrdinalIgnoreCase)) {
                        Add-GiteaValidationError $errors "Accounts.$accountName.GroupName" "Service group name conflicts with $($existingName.Path)."
                    }
                }
                $enabledGroupNames.Add([pscustomobject]@{
                    Path = "Accounts.$accountName.GroupName"
                    Value = $groupName
                })
            }
            if ((Test-GiteaKey $account 'PasswordNeverExpires') -and (Get-GiteaValue $account 'PasswordNeverExpires') -eq $true) {
                Add-GiteaValidationWarning $warnings "Accounts.$accountName.PasswordNeverExpires" 'Confirm this setting complies with the organization password policy.'
            }
        }
    }

    $security = $sections['Security']
    if ($null -ne $security) {
        Test-GiteaEnumField $security 'Security' 'SecretProvider' @('Prompt', 'Generate', 'SecretProvider', 'ProtectedFile') $true $errors
    }

    $admin = $sections['Admin']
    if ($null -ne $admin) {
        Test-GiteaField $admin 'Admin' 'UserName' 'String' $true $errors
        Test-GiteaField $admin 'Admin' 'Email' 'String' $true $errors
        Test-GiteaEnumField $admin 'Admin' 'PasswordMode' @('Prompt', 'SecretProvider') $true $errors
        $email = Get-GiteaValue $admin 'Email'
        if ($email -is [string] -and $email -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
            Add-GiteaValidationError $errors 'Admin.Email' 'Expected a valid email address.'
        }
    }

    $runner = $sections['Runner']
    if ($null -ne $runner) {
        Test-GiteaField $runner 'Runner' 'Enabled' 'Boolean' $true $errors
        $runnerEnabled = (Get-GiteaValue $runner 'Enabled') -eq $true
        Test-GiteaPinnedVersion $runner 'Runner' 'Version' $runnerEnabled $errors
        Test-GiteaEnumField $runner 'Runner' 'DeploymentMode' @('Local', 'Remote') $runnerEnabled $errors
        Test-GiteaField $runner 'Runner' 'Name' 'String' $runnerEnabled $errors
        Test-GiteaField $runner 'Runner' 'Labels' 'StringArray' $runnerEnabled $errors
        Test-GiteaField $runner 'Runner' 'WorkDirectory' 'Path' $runnerEnabled $errors

        if ($runnerEnabled -and (Get-GiteaValue $runner 'Labels') -is [System.Collections.IEnumerable]) {
            $runnerMode = Get-GiteaValue $runner 'DeploymentMode'
            $labels = Get-GiteaValue $runner 'Labels'
            if (@($labels | Where-Object { [string]::Equals([string]$_, 'windows-host', [System.StringComparison]::OrdinalIgnoreCase) }).Count -eq 0) {
                Add-GiteaValidationError $errors 'Runner.Labels' 'Windows Host Runner configuration must include the windows-host label.'
            }
            foreach ($label in $labels) {
                if ([string]$label -match '(?i)^(ubuntu|linux|macos|macosx)(-|$)') {
                    Add-GiteaValidationError $errors 'Runner.Labels' "Non-Windows execution label '$label' cannot be assigned to this Windows Host Runner."
                }
            }
        }

        if ($null -ne $general) {
            $deploymentMode = Get-GiteaValue $general 'DeploymentMode'
            $runnerMode = Get-GiteaValue $runner 'DeploymentMode'
            if ($runnerEnabled -and $deploymentMode -eq 'SingleHost' -and $runnerMode -ne 'Local') {
                Add-GiteaValidationError $errors 'Runner.DeploymentMode' 'SingleHost requires Runner.DeploymentMode Local.'
            }
            if ($runnerEnabled -and $deploymentMode -eq 'SeparateRunnerHost' -and $runnerMode -ne 'Remote') {
                Add-GiteaValidationError $errors 'Runner.DeploymentMode' 'SeparateRunnerHost requires Runner.DeploymentMode Remote.'
            }
            if ($deploymentMode -eq 'SeparateRunnerHost' -and -not $runnerEnabled) {
                Add-GiteaValidationError $errors 'Runner.Enabled' 'SeparateRunnerHost requires an enabled Runner.'
            }
        }

        $workDirectory = Get-GiteaValue $runner 'WorkDirectory'
        if ($runnerEnabled -and (Test-GiteaAbsoluteWindowsPath $workDirectory) -and $null -ne $paths) {
            $runnerPath = Get-GiteaValue $paths 'Runner'
            if ((Test-GiteaAbsoluteWindowsPath $runnerPath) -and
                -not (Test-GiteaPathWithinRoot -Path $workDirectory -Root $runnerPath)) {
                Add-GiteaValidationError $errors 'Runner.WorkDirectory' 'Runner work directory must be under Paths.Runner.'
            }
            foreach ($protectedPathName in @('Data', 'Database')) {
                $protectedPath = Get-GiteaValue $paths $protectedPathName
                if ((Test-GiteaAbsoluteWindowsPath $protectedPath) -and
                    ((Test-GiteaPathWithinRoot $workDirectory $protectedPath) -or
                    (Test-GiteaPathWithinRoot $protectedPath $workDirectory))) {
                    Add-GiteaValidationError $errors 'Runner.WorkDirectory' "Runner work directory must not overlap Paths.$protectedPathName."
                }
            }
        }
    }

    $winsw = $sections['WinSW']
    if ($null -ne $winsw) {
        Test-GiteaPinnedVersion $winsw 'WinSW' 'Version' $true $errors
        Test-GiteaEnumField $winsw 'WinSW' 'ReleaseChannel' @('Stable', 'PreRelease') $false $errors
    }

    $service = $sections['Service']
    if ($null -ne $service) {
        Test-GiteaEnumField $service 'Service' 'Wrapper' @('WinSW') $true $errors
        $serviceEntries = @{}
        foreach ($serviceName in @('Gitea', 'Runner')) {
            if (-not (Test-GiteaKey $service $serviceName)) {
                Add-GiteaValidationError $errors "Service.$serviceName" 'Required section is missing.'
                continue
            }
            $serviceEntry = Get-GiteaValue $service $serviceName
            if (-not (Test-GiteaDictionary $serviceEntry)) {
                Add-GiteaValidationError $errors "Service.$serviceName" 'Section must be a hashtable.'
                continue
            }
            $serviceEntries[$serviceName] = $serviceEntry
            Test-GiteaSectionKeys $serviceEntry "Service.$serviceName" @('Enabled', 'ServiceName', 'DisplayName', 'StartupType', 'WorkingDirectory') $errors
            Test-GiteaField $serviceEntry "Service.$serviceName" 'Enabled' 'Boolean' $true $errors
            Test-GiteaField $serviceEntry "Service.$serviceName" 'ServiceName' 'String' $true $errors
            Test-GiteaField $serviceEntry "Service.$serviceName" 'DisplayName' 'String' $true $errors
            Test-GiteaField $serviceEntry "Service.$serviceName" 'StartupType' 'String' $true $errors
            Test-GiteaField $serviceEntry "Service.$serviceName" 'WorkingDirectory' 'Path' $true $errors
        }

        $runnerEnabled = ((Test-GiteaDictionary $runner) -and (Get-GiteaValue $runner 'Enabled') -eq $true)
        if ($serviceEntries.ContainsKey('Gitea') -and (Get-GiteaValue $serviceEntries['Gitea'] 'Enabled') -ne $true) {
            Add-GiteaValidationError $errors 'Service.Gitea.Enabled' 'The Gitea service must be enabled.'
        }
        if ($serviceEntries.ContainsKey('Runner') -and
            (Get-GiteaValue $serviceEntries['Runner'] 'Enabled') -ne $runnerEnabled) {
            Add-GiteaValidationError $errors 'Service.Runner.Enabled' 'Must match Runner.Enabled.'
        }
        foreach ($serviceName in @('Gitea', 'Runner')) {
            if (-not $serviceEntries.ContainsKey($serviceName) -or -not (Test-GiteaDictionary $paths)) {
                continue
            }

            $pathName = if ($serviceName -eq 'Gitea') { 'Server' } else { 'Runner' }
            $servicePath = Get-GiteaValue $serviceEntries[$serviceName] 'WorkingDirectory'
            $expectedPath = Get-GiteaValue $paths $pathName
            if ((Test-GiteaAbsoluteWindowsPath $servicePath) -and
                (Test-GiteaAbsoluteWindowsPath $expectedPath) -and
                -not [string]::Equals(
                    (Resolve-GiteaPath -Path $servicePath),
                    (Resolve-GiteaPath -Path $expectedPath),
                    [System.StringComparison]::OrdinalIgnoreCase
                )) {
                Add-GiteaValidationError $errors "Service.$serviceName.WorkingDirectory" "Must match Paths.$pathName."
            }
        }

        $serviceNames = New-Object System.Collections.Generic.List[object]
        if ($serviceEntries.ContainsKey('Gitea') -and (Get-GiteaValue $serviceEntries['Gitea'] 'ServiceName') -is [string]) {
            $serviceNames.Add([pscustomobject]@{
                Path = 'Service.Gitea.ServiceName'
                Value = (Get-GiteaValue $serviceEntries['Gitea'] 'ServiceName')
            })
        }
        if ($runnerEnabled -and $serviceEntries.ContainsKey('Runner') -and
            (Get-GiteaValue $serviceEntries['Runner'] 'ServiceName') -is [string]) {
            $serviceNames.Add([pscustomobject]@{
                Path = 'Service.Runner.ServiceName'
                Value = (Get-GiteaValue $serviceEntries['Runner'] 'ServiceName')
            })
        }
        if ($null -ne $postgreSql -and (Get-GiteaValue $postgreSql 'ServiceName') -is [string] -and
            [string]::Equals([string]$databaseEngine, 'PostgreSQL', [System.StringComparison]::OrdinalIgnoreCase)) {
            $serviceNames.Add([pscustomobject]@{ Path = 'PostgreSQL.ServiceName'; Value = (Get-GiteaValue $postgreSql 'ServiceName') })
        }

        for ($left = 0; $left -lt $serviceNames.Count; $left++) {
            for ($right = $left + 1; $right -lt $serviceNames.Count; $right++) {
                if ([string]::Equals([string]$serviceNames[$left].Value, [string]$serviceNames[$right].Value, [System.StringComparison]::OrdinalIgnoreCase)) {
                    Add-GiteaValidationError $errors $serviceNames[$right].Path "Service name conflicts with $($serviceNames[$left].Path)."
                }
            }
        }
    }

    if ($PSBoundParameters.ContainsKey('PackageManifest')) {
        if ($null -eq $PackageManifest) {
            Add-GiteaValidationError $errors 'Download.ManifestPath' 'Package manifest must be an object.'
        }
        else {
            $manifestValidation = Test-GiteaPackageManifest -Manifest $PackageManifest
            if (-not $manifestValidation.IsValid) {
                Add-GiteaValidationError $errors 'Download.ManifestPath' "Package manifest is invalid: $($manifestValidation.Errors -join ' ')"
            }
            else {
                $requestedPackages = New-Object System.Collections.Generic.List[object]
                if ($null -ne $gitea -and (Get-GiteaValue $gitea 'Version') -is [string]) {
                    $requestedPackages.Add([pscustomobject]@{
                        Path = 'Gitea.Version'
                        Name = 'gitea'
                        Version = (Get-GiteaValue $gitea 'Version')
                        ReleaseChannel = 'Stable'
                    })
                }
                if ((Test-GiteaDictionary $runner) -and (Get-GiteaValue $runner 'Enabled') -eq $true -and
                    (Get-GiteaValue $runner 'Version') -is [string]) {
                    $requestedPackages.Add([pscustomobject]@{
                        Path = 'Runner.Version'
                        Name = 'runner'
                        Version = (Get-GiteaValue $runner 'Version')
                        ReleaseChannel = 'Stable'
                    })
                }
                if ([string]::Equals([string]$databaseEngine, 'PostgreSQL', [System.StringComparison]::OrdinalIgnoreCase) -and
                    $null -ne $postgreSql -and (Get-GiteaValue $postgreSql 'Version') -is [string]) {
                    $requestedPackages.Add([pscustomobject]@{
                        Path = 'PostgreSQL.Version'
                        Name = 'postgresql'
                        Version = (Get-GiteaValue $postgreSql 'Version')
                        ReleaseChannel = 'Stable'
                    })
                }
                if ($null -ne $winsw -and (Get-GiteaValue $winsw 'Version') -is [string]) {
                    $releaseChannel = if ([string]::IsNullOrWhiteSpace([string](Get-GiteaValue $winsw 'ReleaseChannel'))) {
                        'Stable'
                    }
                    else {
                        [string](Get-GiteaValue $winsw 'ReleaseChannel')
                    }
                    $requestedPackages.Add([pscustomobject]@{
                        Path = 'WinSW.Version'
                        Name = 'winsw'
                        Version = (Get-GiteaValue $winsw 'Version')
                        ReleaseChannel = $releaseChannel
                    })
                }

                $manifestPackages = Get-GiteaObjectValue -Object $PackageManifest -Name 'Packages'
                foreach ($requestedPackage in $requestedPackages) {
                    $matchingEntries = @(
                        foreach ($manifestPackage in $manifestPackages) {
                            if ([string]::Equals(
                                [string](Get-GiteaObjectValue $manifestPackage 'Name'),
                                $requestedPackage.Name,
                                [System.StringComparison]::OrdinalIgnoreCase
                            ) -and
                            [string]::Equals(
                                [string](Get-GiteaObjectValue $manifestPackage 'Version'),
                                $requestedPackage.Version,
                                [System.StringComparison]::Ordinal
                            ) -and
                            [string]::Equals(
                                [string](Get-GiteaObjectValue $manifestPackage 'ReleaseChannel'),
                                $requestedPackage.ReleaseChannel,
                                [System.StringComparison]::OrdinalIgnoreCase
                            ) -and
                            [string]::Equals(
                                [string](Get-GiteaObjectValue $manifestPackage 'Platform'),
                                'windows',
                                [System.StringComparison]::OrdinalIgnoreCase
                            ) -and
                            [string]::Equals(
                                [string](Get-GiteaObjectValue $manifestPackage 'Architecture'),
                                'amd64',
                                [System.StringComparison]::OrdinalIgnoreCase
                            )) {
                                $manifestPackage
                            }
                        }
                    )
                    if ($matchingEntries.Count -ne 1) {
                        Add-GiteaValidationError $errors $requestedPackage.Path 'No unique Windows amd64 package entry matches the configured version and release channel.'
                    }
                }
            }
        }
    }

    $firewall = $sections['Firewall']
    if ($null -ne $firewall) {
        Test-GiteaField $firewall 'Firewall' 'Enabled' 'Boolean' $true $errors
        Test-GiteaField $firewall 'Firewall' 'AllowedRemoteAddresses' 'StringArray' ((Get-GiteaValue $firewall 'Enabled') -eq $true) $errors
        Test-GiteaField $firewall 'Firewall' 'HttpPort' 'Port' $true $errors
        Test-GiteaField $firewall 'Firewall' 'HttpsEnabled' 'Boolean' $true $errors

        if ((Test-GiteaKey $firewall 'AllowedRemoteAddresses')) {
            foreach ($address in (Get-GiteaValue $firewall 'AllowedRemoteAddresses')) {
                if ($address -is [string] -and -not (Test-GiteaNetworkAddress $address)) {
                    Add-GiteaValidationError $errors 'Firewall.AllowedRemoteAddresses' "Invalid IP address or CIDR entry: '$address'."
                }
                elseif ($address -is [string] -and $address -in @('0.0.0.0/0', '::/0')) {
                    Add-GiteaValidationWarning $warnings 'Firewall.AllowedRemoteAddresses' 'A rule allows traffic from every remote address; confirm this is intentional.'
                }
            }
        }
        if ((Get-GiteaValue $firewall 'Enabled') -eq $true -and
            (Test-GiteaKey $firewall 'AllowedRemoteAddresses') -and
            @((Get-GiteaValue $firewall 'AllowedRemoteAddresses')).Count -eq 0) {
            Add-GiteaValidationError $errors 'Firewall.AllowedRemoteAddresses' 'At least one remote address must be specified when Firewall is enabled.'
        }
        if ((Test-GiteaKey $firewall 'HttpPort') -and (Test-GiteaDictionary $gitea) -and
            (Get-GiteaValue $firewall 'HttpPort') -ne (Get-GiteaValue $gitea 'HttpPort')) {
            Add-GiteaValidationError $errors 'Firewall.HttpPort' 'Firewall HTTP port must match Gitea.HttpPort.'
        }
    }

    $tls = $sections['TLS']
    if ($null -ne $tls) {
        Test-GiteaEnumField $tls 'TLS' 'Mode' @('HTTP', 'HTTPS') $true $errors
        Test-GiteaField $tls 'TLS' 'CertificatePath' 'NullablePath' $false $errors
        Test-GiteaField $tls 'TLS' 'PrivateKeyPath' 'NullablePath' $false $errors
        Test-GiteaField $tls 'TLS' 'TrustedCaPath' 'NullablePath' $false $errors
        Test-GiteaField $tls 'TLS' 'HttpsPort' 'Port' ((Get-GiteaValue $tls 'Mode') -eq 'HTTPS') $errors

        if ((Get-GiteaValue $tls 'Mode') -eq 'HTTPS') {
            foreach ($requiredPath in @('CertificatePath', 'PrivateKeyPath')) {
                if ([string]::IsNullOrWhiteSpace([string](Get-GiteaValue $tls $requiredPath))) {
                    Add-GiteaValidationError $errors "TLS.$requiredPath" 'HTTPS requires this path.'
                }
            }
            if ((Test-GiteaDictionary $firewall) -and (Get-GiteaValue $firewall 'HttpsEnabled') -ne $true) {
                Add-GiteaValidationError $errors 'Firewall.HttpsEnabled' 'Firewall HTTPS must be enabled when TLS.Mode is HTTPS.'
            }
        }
        elseif ((Test-GiteaDictionary $firewall) -and (Get-GiteaValue $firewall 'HttpsEnabled') -eq $true) {
            Add-GiteaValidationError $errors 'Firewall.HttpsEnabled' 'Firewall HTTPS cannot be enabled when TLS.Mode is HTTP.'
        }

        if ($null -ne $gitea -and (Get-GiteaValue $gitea 'RootUrl') -is [string]) {
            $rootScheme = ([string](Get-GiteaValue $gitea 'RootUrl')).Split(':')[0]
            $expectedScheme = if ((Get-GiteaValue $tls 'Mode') -eq 'HTTPS') { 'https' } else { 'http' }
            if (-not [string]::Equals($rootScheme, $expectedScheme, [System.StringComparison]::OrdinalIgnoreCase)) {
                Add-GiteaValidationError $errors 'Gitea.RootUrl' 'URL scheme must match TLS.Mode.'
            }
        }
    }

    $backup = $sections['Backup']
    if ($null -ne $backup) {
        Test-GiteaField $backup 'Backup' 'Enabled' 'Boolean' $true $errors
        Test-GiteaField $backup 'Backup' 'RetentionCount' 'Integer' $true $errors
        Test-GiteaField $backup 'Backup' 'Encrypt' 'Boolean' $true $errors
        if ((Test-GiteaKey $backup 'RetentionCount') -and
            (Test-GiteaInteger (Get-GiteaValue $backup 'RetentionCount')) -and
            [long](Get-GiteaValue $backup 'RetentionCount') -lt 1) {
            Add-GiteaValidationError $errors 'Backup.RetentionCount' 'RetentionCount must be at least 1.'
        }
        if ((Get-GiteaValue $backup 'Enabled') -eq $true -and (Get-GiteaValue $backup 'Encrypt') -eq $false) {
            Add-GiteaValidationWarning $warnings 'Backup.Encrypt' 'Backups containing secrets should be encrypted.'
        }
    }

    $restore = $sections['Restore']
    if ($null -ne $restore) {
        Test-GiteaField $restore 'Restore' 'BackupSource' 'NullablePath' $false $errors
        Test-GiteaField $restore 'Restore' 'RequireApproval' 'Boolean' $true $errors
    }

    Test-GiteaPortUniqueness -Configuration $Configuration -Errors $errors
    Test-GiteaPathConflicts -Configuration $Configuration -Errors $errors -Warnings $warnings

    return [pscustomobject]@{
        IsValid = ($errors.Count -eq 0)
        Errors = @($errors.ToArray())
        Warnings = @($warnings.ToArray())
    }
}

function Import-GiteaConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $resolvedPath = Resolve-GiteaPath -Path $Path
    if (-not (Test-Path -LiteralPath $resolvedPath -PathType Leaf)) {
        throw "Configuration file not found: '$resolvedPath'."
    }

    try {
        $configuration = Import-PowerShellDataFile -LiteralPath $resolvedPath -ErrorAction Stop
    }
    catch [System.Management.Automation.ParseException] {
        throw "Failed to parse PSD1 configuration file '$resolvedPath'."
    }
    catch [System.InvalidOperationException] {
        throw "Failed to load PSD1 configuration file '$resolvedPath'."
    }

    $winswConfiguration = Get-GiteaValue -Dictionary $configuration -Name 'WinSW'
    if ((Test-GiteaDictionary $winswConfiguration) -and
        -not (Test-GiteaKey -Dictionary $winswConfiguration -Name 'ReleaseChannel')) {
        $winswConfiguration['ReleaseChannel'] = 'Stable'
    }

    $validation = Test-GiteaConfiguration -Configuration $configuration
    if (-not $validation.IsValid) {
        $summary = ($validation.Errors | ForEach-Object { "$($_.Path): $($_.Message)" }) -join '; '
        throw "Configuration validation failed: $summary"
    }

    $downloadConfiguration = Get-GiteaValue -Dictionary $configuration -Name 'Download'
    $manifestPath = Get-GiteaValue -Dictionary $downloadConfiguration -Name 'ManifestPath'
    try {
        $packageManifest = Import-GiteaPackageManifest -Path $manifestPath
    }
    catch {
        throw "Package manifest validation failed: $($_.Exception.Message)"
    }

    $validation = Test-GiteaConfiguration -Configuration $configuration -PackageManifest $packageManifest
    if (-not $validation.IsValid) {
        $summary = ($validation.Errors | ForEach-Object { "$($_.Path): $($_.Message)" }) -join '; '
        throw "Configuration validation failed: $summary"
    }

    $pathValues = @(
        @{ Section = 'Paths'; Name = 'Root' }
        @{ Section = 'Paths'; Name = 'Server' }
        @{ Section = 'Paths'; Name = 'Runner' }
        @{ Section = 'Paths'; Name = 'Data' }
        @{ Section = 'Paths'; Name = 'Database' }
        @{ Section = 'Paths'; Name = 'Backup' }
        @{ Section = 'Paths'; Name = 'State' }
        @{ Section = 'Paths'; Name = 'Packages' }
        @{ Section = 'Paths'; Name = 'WinSW' }
        @{ Section = 'Download'; Name = 'ManifestPath' }
        @{ Section = 'Download'; Name = 'OfflinePackagePath' }
        @{ Section = 'PostgreSQL'; Name = 'InstallPath' }
        @{ Section = 'PostgreSQL'; Name = 'DataPath' }
        @{ Section = 'Runner'; Name = 'WorkDirectory' }
        @{ Section = 'TLS'; Name = 'CertificatePath' }
        @{ Section = 'TLS'; Name = 'PrivateKeyPath' }
        @{ Section = 'TLS'; Name = 'TrustedCaPath' }
        @{ Section = 'Restore'; Name = 'BackupSource' }
    )

    foreach ($pathValue in $pathValues) {
        $section = Get-GiteaValue -Dictionary $configuration -Name $pathValue.Section
        if ((Test-GiteaDictionary $section) -and
            (Test-GiteaKey $section $pathValue.Name) -and
            $null -ne (Get-GiteaValue $section $pathValue.Name)) {
            Set-GiteaValue -Dictionary $section -Name $pathValue.Name -Value (Resolve-GiteaPath -Path (Get-GiteaValue $section $pathValue.Name))
        }
    }

    $serviceConfiguration = Get-GiteaValue -Dictionary $configuration -Name 'Service'
    foreach ($serviceName in @('Gitea', 'Runner')) {
        $serviceEntry = Get-GiteaValue -Dictionary $serviceConfiguration -Name $serviceName
        if ((Test-GiteaDictionary $serviceEntry) -and
            (Test-GiteaKey -Dictionary $serviceEntry -Name 'WorkingDirectory')) {
            Set-GiteaValue -Dictionary $serviceEntry -Name 'WorkingDirectory' -Value (
                Resolve-GiteaPath -Path (Get-GiteaValue -Dictionary $serviceEntry -Name 'WorkingDirectory')
            )
        }
    }

    return $configuration
}

function Add-GiteaFlattenedConfiguration {
    param(
        [System.Collections.IDictionary]$Configuration,
        [string]$Prefix,
        [System.Collections.IDictionary]$Destination
    )

    foreach ($key in $Configuration.Keys) {
        $path = if ([string]::IsNullOrEmpty($Prefix)) { [string]$key } else { "$Prefix.$key" }
        $value = $Configuration[$key]
        if (Test-GiteaDictionary $value) {
            Add-GiteaFlattenedConfiguration -Configuration $value -Prefix $path -Destination $Destination
        }
        else {
            $Destination[$path] = $value
        }
    }
}

function Test-GiteaValuesEqual {
    param(
        [object]$Left,
        [object]$Right
    )

    if ($null -eq $Left -or $null -eq $Right) {
        return ($null -eq $Left -and $null -eq $Right)
    }
    if ($Left -is [string] -or $Right -is [string]) {
        return [object]::Equals($Left, $Right)
    }
    if ($Left -is [System.Collections.IEnumerable] -and $Right -is [System.Collections.IEnumerable]) {
        $leftItems = @($Left)
        $rightItems = @($Right)
        if ($leftItems.Count -ne $rightItems.Count) {
            return $false
        }
        for ($index = 0; $index -lt $leftItems.Count; $index++) {
            if (-not [object]::Equals($leftItems[$index], $rightItems[$index])) {
                return $false
            }
        }
        return $true
    }

    return [object]::Equals($Left, $Right)
}

function Get-GiteaSafeDifferenceValue {
    param(
        [string]$Path,
        [object]$Value
    )

    foreach ($segment in ($Path -split '\.')) {
        if (Test-GiteaSensitivePropertyName -Name $segment) {
            return '<redacted>'
        }
    }

    if (Test-GiteaContainsSensitiveProperty -Value $Value) {
        return '<redacted>'
    }

    return $Value
}

function Test-GiteaContainsSensitiveProperty {
    param([object]$Value)

    if (Test-GiteaDictionary $Value) {
        foreach ($key in $Value.Keys) {
            if ((Test-GiteaSensitivePropertyName -Name ([string]$key)) -or
                (Test-GiteaContainsSensitiveProperty -Value $Value[$key])) {
                return $true
            }
        }
    }
    elseif ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        foreach ($item in $Value) {
            if (Test-GiteaContainsSensitiveProperty -Value $item) {
                return $true
            }
        }
    }

    return $false
}

function Compare-GiteaConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$ReferenceConfiguration,

        [Parameter(Mandatory = $true)]
        [object]$DifferenceConfiguration
    )

    if (-not (Test-GiteaDictionary $ReferenceConfiguration) -or
        -not (Test-GiteaDictionary $DifferenceConfiguration)) {
        throw 'Both configuration values must be PSD1 hashtables.'
    }

    $reference = @{}
    $difference = @{}
    Add-GiteaFlattenedConfiguration -Configuration $ReferenceConfiguration -Prefix '' -Destination $reference
    Add-GiteaFlattenedConfiguration -Configuration $DifferenceConfiguration -Prefix '' -Destination $difference

    $allPaths = @($reference.Keys + $difference.Keys | Sort-Object -Unique)
    $changes = New-Object System.Collections.Generic.List[object]
    foreach ($path in $allPaths) {
        $hasReference = $reference.Contains($path)
        $hasDifference = $difference.Contains($path)
        if ($hasReference -and $hasDifference -and (Test-GiteaValuesEqual $reference[$path] $difference[$path])) {
            continue
        }

        $changeType = if (-not $hasReference) { 'Added' } elseif (-not $hasDifference) { 'Removed' } else { 'Changed' }
        $oldValue = if ($hasReference) { Get-GiteaSafeDifferenceValue $path $reference[$path] } else { $null }
        $newValue = if ($hasDifference) { Get-GiteaSafeDifferenceValue $path $difference[$path] } else { $null }
        $changes.Add([pscustomobject]@{
            Path = $path
            ChangeType = $changeType
            OldValue = $oldValue
            NewValue = $newValue
        })
    }

    return @($changes.ToArray())
}

Export-ModuleMember -Function @(
    'Import-GiteaConfiguration'
    'Test-GiteaConfiguration'
    'Compare-GiteaConfiguration'
)
