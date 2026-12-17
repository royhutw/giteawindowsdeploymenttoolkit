Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not [Environment]::Is64BitProcess) {
    throw 'Gitea.Account requires a 64-bit PowerShell process.'
}

Import-Module -Name Microsoft.PowerShell.LocalAccounts -ErrorAction Stop

$loggingModulePath = Join-Path $PSScriptRoot '..\Gitea.Logging\Gitea.Logging.psd1'
Import-Module -Name $loggingModulePath -ErrorAction Stop

function Test-GiteaLocalUserName {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Name
    )

    if ([string]::IsNullOrWhiteSpace($Name) -or $Name.Length -gt 20 -or
        $Name -match '^[. ]+$' -or $Name -ne $Name.Trim()) {
        return $false
    }

    $disallowedCharacters = @('"', '/', '\', '[', ']', ':', ';', '|', '=', ',', '+', '*', '?', '<', '>', '@')
    foreach ($character in $Name.ToCharArray()) {
        if ($disallowedCharacters -contains [string]$character -or [char]::IsControl($character)) {
            return $false
        }
    }

    return $true
}

function Test-GiteaLocalGroupName {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Name
    )

    if ([string]::IsNullOrWhiteSpace($Name) -or $Name.Length -gt 48 -or $Name -ne $Name.Trim()) {
        return $false
    }

    foreach ($character in $Name.ToCharArray()) {
        if ([char]::IsControl($character) -or $character -eq '/' -or $character -eq '\') {
            return $false
        }
    }

    return $true
}

function Test-GiteaLocalPrincipalSid {
    param([object]$Principal)

    if ($null -eq $Principal) {
        return $false
    }

    $sidProperty = $Principal.PSObject.Properties['SID']
    if ($null -eq $sidProperty -or
        $sidProperty.Value -isnot [System.Security.Principal.SecurityIdentifier]) {
        return $false
    }

    return -not [string]::IsNullOrWhiteSpace($sidProperty.Value.Value)
}

function Test-GiteaLocalGroupContainsSid {
    param(
        [object[]]$Members,
        [System.Security.Principal.SecurityIdentifier]$Sid
    )

    foreach ($member in $Members) {
        if (-not (Test-GiteaLocalPrincipalSid -Principal $member)) {
            throw 'A local group member could not be identified safely.'
        }

        if ([string]::Equals(
            $member.SID.Value,
            $Sid.Value,
            [System.StringComparison]::OrdinalIgnoreCase
        )) {
            return $true
        }
    }

    return $false
}

function Assert-GiteaLocalAccountIsNotAdministrator {
    param(
        [AllowNull()]
        [object]$User,

        [AllowNull()]
        [object]$Group
    )

    if ($null -ne $User -and $User.SID.Value -match '-500$') {
        throw 'The built-in local Administrator account cannot be used as a service account.'
    }

    $administratorsSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
    try {
        $administratorsMembers = @(Get-LocalGroupMember -SID $administratorsSid -ErrorAction Stop)
    }
    catch {
        throw 'Could not verify local Administrators membership.'
    }

    foreach ($member in $administratorsMembers) {
        if (-not (Test-GiteaLocalPrincipalSid -Principal $member)) {
            throw 'Could not verify local Administrators membership.'
        }
        if ($null -ne $User -and [string]::Equals(
            $member.SID.Value,
            $User.SID.Value,
            [System.StringComparison]::OrdinalIgnoreCase
        )) {
            throw 'The local user is a member of the built-in Administrators group.'
        }
        if ($null -ne $Group -and [string]::Equals(
            $member.SID.Value,
            $Group.SID.Value,
            [System.StringComparison]::OrdinalIgnoreCase
        )) {
            throw 'The target service group is a member of the built-in Administrators group.'
        }
    }
}

function Test-GiteaAccountInstallationId {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value
    )

    if ($Value -notmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,31}$' -or
        $Value -match '(?i)(password|token|secret|private.?key|credential|bearer)') {
        return $false
    }

    if ($Value -match '^[A-Fa-f0-9]{24,}$' -or ($Value.Length -ge 24 -and $Value -notmatch '-')) {
        return $false
    }

    return $true
}

function Resolve-GiteaAccountLogPath {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not [System.IO.Path]::IsPathRooted($Path)) {
        throw 'An absolute audit log path is required.'
    }

    try {
        $resolvedPath = [System.IO.Path]::GetFullPath($Path)
    }
    catch {
        throw 'The audit log path is invalid.'
    }

    if ([System.IO.Directory]::Exists($resolvedPath)) {
        throw 'The audit log path must refer to a file.'
    }

    $parentPath = [System.IO.Path]::GetDirectoryName($resolvedPath)
    if ([string]::IsNullOrEmpty($parentPath) -or -not [System.IO.Directory]::Exists($parentPath)) {
        throw 'The audit log directory must already exist.'
    }

    return $resolvedPath
}

function Write-GiteaAccountAuditEvent {
    param(
        [string]$Path,
        [string]$OperationId,
        [string]$InstallationId,
        [string]$Severity,
        [string]$Action,
        [string]$TargetResource,
        [string]$Result,
        [AllowNull()]
        [string]$ErrorCode
    )

    try {
        $writeResult = Write-GiteaLogEvent -Path $Path -Severity $Severity `
            -OperationId $OperationId -InstallationId $InstallationId `
            -Module 'Gitea.Account' -EventType Audit -Action $Action `
            -TargetResource $TargetResource -Result $Result -ErrorCode $ErrorCode -Confirm:$false
        if ($null -eq $writeResult -or $writeResult.Written -ne $true) {
            throw 'The logger did not confirm the event write.'
        }
    }
    catch {
        throw 'The Account audit event could not be written.'
    }
}

function New-GiteaLocalAccountResult {
    param(
        [string]$GroupName,
        [string]$UserName,
        [bool]$GroupCreated,
        [bool]$UserCreated,
        [bool]$MembershipAdded,
        [bool]$Planned,
        [string[]]$PlannedActions
    )

    return [pscustomobject]@{
        GroupName = $GroupName
        UserName = $UserName
        GroupCreated = $GroupCreated
        UserCreated = $UserCreated
        MembershipAdded = $MembershipAdded
        Changed = ($GroupCreated -or $UserCreated -or $MembershipAdded)
        Planned = $Planned
        PlannedActions = @($PlannedActions)
        AlreadyConfigured = (-not $Planned -and -not $GroupCreated -and -not $UserCreated -and -not $MembershipAdded)
    }
}

function New-GiteaLocalServiceAccount {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$GroupName,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$UserName,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$LogPath,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$OperationId,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$InstallationId,

        [AllowNull()]
        [object]$Password
    )

    if (-not (Test-GiteaLocalGroupName -Name $GroupName)) {
        throw 'The local group name is invalid.'
    }
    if (-not (Test-GiteaLocalUserName -Name $UserName)) {
        throw 'The local user name is invalid.'
    }
    if ([string]::Equals($GroupName, $UserName, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'The local group and user names must be different.'
    }
    if ($null -ne $Password -and $Password -isnot [System.Security.SecureString]) {
        throw 'The password must be supplied as a SecureString.'
    }

    try {
        $normalizedOperationId = [guid]::Parse($OperationId)
    }
    catch {
        throw 'The operation ID must be a GUID.'
    }
    if ($normalizedOperationId -eq [guid]::Empty) {
        throw 'A non-empty operation ID is required.'
    }
    if (-not (Test-GiteaAccountInstallationId -Value $InstallationId)) {
        throw 'The installation ID is invalid or may contain sensitive data.'
    }
    $resolvedLogPath = Resolve-GiteaAccountLogPath -Path $LogPath
    $normalizedOperationIdText = $normalizedOperationId.ToString('D')

    try {
        $localUsers = @(Get-LocalUser -ErrorAction Stop)
        $localGroups = @(Get-LocalGroup -ErrorAction Stop)
    }
    catch {
        throw 'Could not inspect local account state.'
    }

    $matchingUsers = @($localUsers | Where-Object {
        [string]::Equals([string]$_.Name, $UserName, [System.StringComparison]::OrdinalIgnoreCase)
    })
    $matchingGroups = @($localGroups | Where-Object {
        [string]::Equals([string]$_.Name, $GroupName, [System.StringComparison]::OrdinalIgnoreCase)
    })
    $userNameGroupConflicts = @($localGroups | Where-Object {
        [string]::Equals([string]$_.Name, $UserName, [System.StringComparison]::OrdinalIgnoreCase)
    })
    $groupNameUserConflicts = @($localUsers | Where-Object {
        [string]::Equals([string]$_.Name, $GroupName, [System.StringComparison]::OrdinalIgnoreCase)
    })

    if ($matchingUsers.Count -gt 1 -or $matchingGroups.Count -gt 1) {
        throw 'The local account state contains duplicate names.'
    }
    if ($userNameGroupConflicts.Count -gt 0 -or $groupNameUserConflicts.Count -gt 0) {
        throw 'A requested name conflicts with an existing local principal.'
    }

    $user = if ($matchingUsers.Count -eq 1) { $matchingUsers[0] } else { $null }
    $group = if ($matchingGroups.Count -eq 1) { $matchingGroups[0] } else { $null }

    if ($null -ne $group) {
        if (-not (Test-GiteaLocalPrincipalSid -Principal $group)) {
            throw 'The target local group SID could not be verified.'
        }
        if ([string]::Equals(
            $group.SID.Value,
            'S-1-5-32-544',
            [System.StringComparison]::OrdinalIgnoreCase
        )) {
            throw 'The built-in Administrators group cannot be used as a service group.'
        }
    }

    if ($null -ne $user -and -not (Test-GiteaLocalPrincipalSid -Principal $user)) {
        throw 'The target local user SID could not be verified.'
    }
    if ($null -ne $user -or $null -ne $group) {
        Assert-GiteaLocalAccountIsNotAdministrator -User $user -Group $group
    }

    $groupNeedsCreation = ($null -eq $group)
    $userNeedsCreation = ($null -eq $user)
    $membershipExists = $false
    if (-not $groupNeedsCreation -and -not $userNeedsCreation) {
        try {
            $members = @(Get-LocalGroupMember -SID $group.SID -ErrorAction Stop)
            $membershipExists = Test-GiteaLocalGroupContainsSid -Members $members -Sid $user.SID
        }
        catch {
            throw 'Could not inspect local group membership.'
        }
    }
    $membershipNeedsAdding = (-not $membershipExists)

    if (-not $groupNeedsCreation -and -not $userNeedsCreation -and $membershipExists) {
        return (New-GiteaLocalAccountResult -GroupName $group.Name -UserName $user.Name `
            -GroupCreated $false -UserCreated $false -MembershipAdded $false `
            -Planned $false -PlannedActions @())
    }

    if ($userNeedsCreation -and -not $WhatIfPreference) {
        if ($null -eq $Password) {
            throw 'A SecureString password is required to create a new local user.'
        }
        if ($Password.Length -eq 0) {
            throw 'A non-empty SecureString password is required to create a new local user.'
        }
    }

    $plannedActions = New-Object System.Collections.Generic.List[string]
    if ($groupNeedsCreation) {
        $plannedActions.Add('CreateLocalGroup')
    }
    if ($userNeedsCreation) {
        $plannedActions.Add('CreateLocalUser')
    }
    if ($membershipNeedsAdding) {
        $plannedActions.Add('AddUserToLocalGroup')
    }

    $target = "$UserName in $GroupName"
    if (-not $PSCmdlet.ShouldProcess($target, 'Create missing local account resources and ensure group membership')) {
        return (New-GiteaLocalAccountResult -GroupName $GroupName -UserName $UserName `
            -GroupCreated $false -UserCreated $false -MembershipAdded $false `
            -Planned $true -PlannedActions $plannedActions.ToArray())
    }

    try {
        Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
            -InstallationId $InstallationId -Severity INFO -Action AccountProvisioningStarted `
            -TargetResource System -Result Started
    }
    catch {
        throw 'The account operation could not start because audit logging failed.'
    }

    $groupCreated = $false
    if ($groupNeedsCreation) {
        try {
            $group = New-LocalGroup -Name $GroupName -ErrorAction Stop -Confirm:$false
            if (-not (Test-GiteaLocalPrincipalSid -Principal $group)) {
                throw 'The created local group could not be verified.'
            }
        }
        catch {
            try {
                Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
                    -InstallationId $InstallationId -Severity ERROR -Action ServiceGroupCreated `
                    -TargetResource Group -Result Failed -ErrorCode OPERATION_FAILED
            }
            catch {
                throw 'Local group creation failed and the failure could not be recorded.'
            }
            throw 'Failed to create the local group.'
        }
        try {
            Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
                -InstallationId $InstallationId -Severity INFO -Action ServiceGroupCreated `
                -TargetResource Group -Result Completed
        }
        catch {
            throw 'The local group was created but its audit event could not be written.'
        }
        $groupCreated = $true
    }

    $userCreated = $false
    if ($userNeedsCreation) {
        try {
            $user = New-LocalUser -Name $UserName -Password $Password -ErrorAction Stop -Confirm:$false
            if (-not (Test-GiteaLocalPrincipalSid -Principal $user)) {
                throw 'The created local user could not be verified.'
            }
        }
        catch {
            try {
                Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
                    -InstallationId $InstallationId -Severity ERROR -Action ServiceAccountCreated `
                    -TargetResource Account -Result Failed -ErrorCode OPERATION_FAILED
            }
            catch {
                throw 'Local user creation failed and the failure could not be recorded.'
            }
            throw 'Failed to create the local user.'
        }
        try {
            Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
                -InstallationId $InstallationId -Severity INFO -Action ServiceAccountCreated `
                -TargetResource Account -Result Completed
        }
        catch {
            throw 'The local user was created but its audit event could not be written.'
        }
        $userCreated = $true
    }

    if (-not (Test-GiteaLocalPrincipalSid -Principal $group) -or
        -not (Test-GiteaLocalPrincipalSid -Principal $user)) {
        throw 'The local account resources could not be verified.'
    }

    try {
        Assert-GiteaLocalAccountIsNotAdministrator -User $user -Group $group
    }
    catch {
        try {
            Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
                -InstallationId $InstallationId -Severity ERROR -Action AccountProvisioningStarted `
                -TargetResource System -Result Failed -ErrorCode VALIDATION_FAILED
        }
        catch {
            throw 'Account privilege validation failed and the failure could not be recorded.'
        }
        throw 'The account failed the local administrator membership check.'
    }

    $membershipAdded = $false
    if ($membershipNeedsAdding) {
        try {
            Add-LocalGroupMember -SID $group.SID -Member $user.SID.Value -ErrorAction Stop -Confirm:$false
        }
        catch {
            try {
                Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
                    -InstallationId $InstallationId -Severity ERROR -Action GroupMembershipChanged `
                    -TargetResource Group -Result Failed -ErrorCode OPERATION_FAILED
            }
            catch {
                throw 'Group membership update failed and the failure could not be recorded.'
            }
            throw 'Failed to add the local user to the local group.'
        }

        try {
            $members = @(Get-LocalGroupMember -SID $group.SID -ErrorAction Stop)
            if (-not (Test-GiteaLocalGroupContainsSid -Members $members -Sid $user.SID)) {
                throw 'Membership was not present after the update.'
            }
        }
        catch {
            try {
                Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
                    -InstallationId $InstallationId -Severity ERROR -Action GroupMembershipChanged `
                    -TargetResource Group -Result Failed -ErrorCode OPERATION_FAILED
            }
            catch {
                throw 'Group membership verification failed and the failure could not be recorded.'
            }
            throw 'Local group membership verification failed.'
        }
        try {
            Write-GiteaAccountAuditEvent -Path $resolvedLogPath -OperationId $normalizedOperationIdText `
                -InstallationId $InstallationId -Severity INFO -Action GroupMembershipChanged `
                -TargetResource Group -Result Completed
        }
        catch {
            throw 'Group membership changed but its audit event could not be written.'
        }
        $membershipAdded = $true
    }

    return (New-GiteaLocalAccountResult -GroupName $group.Name -UserName $user.Name `
        -GroupCreated $groupCreated -UserCreated $userCreated -MembershipAdded $membershipAdded `
        -Planned $false -PlannedActions @())
}

Export-ModuleMember -Function @(
    'New-GiteaLocalServiceAccount'
)
