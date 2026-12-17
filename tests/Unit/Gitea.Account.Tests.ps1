$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Account\Gitea.Account.psd1'
Import-Module -Name $modulePath -Force

function New-TestGiteaSecureString {
    $secureString = New-Object System.Security.SecureString
    $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] 24
    try {
        $random.GetBytes($bytes)
        foreach ($byte in $bytes) {
            $secureString.AppendChar([char](97 + ($byte % 26)))
        }
    }
    finally {
        [Array]::Clear($bytes, 0, $bytes.Length)
        $random.Dispose()
    }
    $secureString.MakeReadOnly()
    return $secureString
}

function New-TestLocalPrincipal {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$Sid
    )

    return [pscustomobject]@{
        Name = $Name
        SID = New-Object System.Security.Principal.SecurityIdentifier($Sid)
    }
}

function Get-TestGiteaAccountParameters {
    param(
        [string]$GroupName = 'GiteaServiceGroup',
        [string]$UserName = 'svc_gitea',
        [object]$Password
    )

    $parameters = @{
        GroupName = $GroupName
        UserName = $UserName
        LogPath = Join-Path $TestDrive ('account-' + [guid]::NewGuid().ToString('N') + '.jsonl')
        OperationId = 'c0c30efb-39ec-4c25-a958-3e6ee3fe9c8b'
        InstallationId = 'GITEA-TEST-01'
    }
    if ($PSBoundParameters.ContainsKey('Password')) {
        $parameters.Password = $Password
    }
    return $parameters
}

Describe 'New-GiteaLocalServiceAccount' {
    AfterEach {
        Remove-Variable GiteaAccountTestState -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable GiteaAccountTestGroup -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable GiteaAccountTestUser -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable GiteaAccountTestMemberPresent -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable GiteaAccountTestAdministratorsMember -Scope Global -ErrorAction SilentlyContinue
    }

    It 'creates a missing local group and user and adds the user by SID' {
        $global:GiteaAccountTestState = @{
            Group = $null
            User = $null
            MemberSids = @()
            AdministratorsMemberSids = @()
            GroupSid = 'S-1-5-21-100-200-300-1001'
            UserSid = 'S-1-5-21-100-200-300-1002'
        }

        Mock Get-LocalGroup -ModuleName Gitea.Account {
            if ($null -ne $global:GiteaAccountTestState.Group) {
                return $global:GiteaAccountTestState.Group
            }
        }
        Mock Get-LocalUser -ModuleName Gitea.Account {
            if ($null -ne $global:GiteaAccountTestState.User) {
                return $global:GiteaAccountTestState.User
            }
        }
        Mock Get-LocalGroupMember -ModuleName Gitea.Account {
            param($SID)
            $sids = if ($SID.Value -eq 'S-1-5-32-544') {
                $global:GiteaAccountTestState.AdministratorsMemberSids
            }
            else {
                $global:GiteaAccountTestState.MemberSids
            }
            foreach ($sid in $sids) {
                [pscustomobject]@{
                    Name = 'local member'
                    SID = New-Object System.Security.Principal.SecurityIdentifier($sid)
                }
            }
        }
        Mock New-LocalGroup -ModuleName Gitea.Account {
            param($Name)
            $global:GiteaAccountTestState.Group = [pscustomobject]@{
                Name = $Name
                SID = New-Object System.Security.Principal.SecurityIdentifier(
                    $global:GiteaAccountTestState.GroupSid
                )
            }
            return $global:GiteaAccountTestState.Group
        }
        Mock New-LocalUser -ModuleName Gitea.Account {
            param($Name, $Password)
            if ($Password -isnot [System.Security.SecureString]) {
                throw 'The password argument was not a SecureString.'
            }
            $global:GiteaAccountTestState.User = [pscustomobject]@{
                Name = $Name
                SID = New-Object System.Security.Principal.SecurityIdentifier(
                    $global:GiteaAccountTestState.UserSid
                )
            }
            return $global:GiteaAccountTestState.User
        }
        Mock Add-LocalGroupMember -ModuleName Gitea.Account {
            $global:GiteaAccountTestState.MemberSids = @($Member)
        }

        $password = New-TestGiteaSecureString
        $parameters = Get-TestGiteaAccountParameters -Password $password
        $result = New-GiteaLocalServiceAccount @parameters

        $result.GroupCreated | Should Be $true
        $result.UserCreated | Should Be $true
        $result.MembershipAdded | Should Be $true
        $result.Changed | Should Be $true
        ($result.PSObject.Properties.Name -contains 'Password') | Should Be $false
        Assert-MockCalled New-LocalGroup -Times 1 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled New-LocalUser -Times 1 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled Add-LocalGroupMember -Times 1 -ModuleName Gitea.Account -Scope It
        $global:GiteaAccountTestState.MemberSids[0] | Should Be $global:GiteaAccountTestState.UserSid
        $events = @(Get-Content -LiteralPath $parameters.LogPath | ForEach-Object { $_ | ConvertFrom-Json })
        $events.Count | Should Be 4
        $events[0].Action | Should Be 'AccountProvisioningStarted'
        $events[1].Action | Should Be 'ServiceGroupCreated'
        $events[2].Action | Should Be 'ServiceAccountCreated'
        $events[3].Action | Should Be 'GroupMembershipChanged'
        $events[1].TargetResource | Should Be 'Group'
        $events[2].TargetResource | Should Be 'Account'
        $events[3].Result | Should Be 'Completed'
        ($events[2].PSObject.Properties.Name -contains 'Password') | Should Be $false
    }

    It 'does not reset or modify existing accounts and is idempotent' {
        $global:GiteaAccountTestGroup = New-TestLocalPrincipal -Name 'GiteaServiceGroup' -Sid 'S-1-5-21-100-200-300-1101'
        $global:GiteaAccountTestUser = New-TestLocalPrincipal -Name 'svc_gitea' -Sid 'S-1-5-21-100-200-300-1102'

        Mock Get-LocalGroup -ModuleName Gitea.Account { return $global:GiteaAccountTestGroup }
        Mock Get-LocalUser -ModuleName Gitea.Account { return $global:GiteaAccountTestUser }
        Mock Get-LocalGroupMember -ModuleName Gitea.Account {
            param($SID)
            if ($SID.Value -ne 'S-1-5-32-544') {
                return $global:GiteaAccountTestUser
            }
        }
        Mock New-LocalGroup -ModuleName Gitea.Account { throw 'Unexpected group creation.' }
        Mock New-LocalUser -ModuleName Gitea.Account { throw 'Unexpected user creation.' }
        Mock Add-LocalGroupMember -ModuleName Gitea.Account { throw 'Unexpected membership change.' }

        $parameters = Get-TestGiteaAccountParameters
        $result = New-GiteaLocalServiceAccount @parameters

        $result.AlreadyConfigured | Should Be $true
        $result.Changed | Should Be $false
        (Test-Path -LiteralPath $parameters.LogPath) | Should Be $false
        Assert-MockCalled New-LocalGroup -Times 0 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled New-LocalUser -Times 0 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled Add-LocalGroupMember -Times 0 -ModuleName Gitea.Account -Scope It
    }

    It 'does not require or set a password for an existing user missing group membership' {
        $global:GiteaAccountTestGroup = New-TestLocalPrincipal -Name 'GiteaServiceGroup' -Sid 'S-1-5-21-100-200-300-1201'
        $global:GiteaAccountTestUser = New-TestLocalPrincipal -Name 'svc_gitea' -Sid 'S-1-5-21-100-200-300-1202'
        $global:GiteaAccountTestMemberPresent = $false

        Mock Get-LocalGroup -ModuleName Gitea.Account { return $global:GiteaAccountTestGroup }
        Mock Get-LocalUser -ModuleName Gitea.Account { return $global:GiteaAccountTestUser }
        Mock Get-LocalGroupMember -ModuleName Gitea.Account {
            param($SID)
            if ($SID.Value -ne 'S-1-5-32-544' -and $global:GiteaAccountTestMemberPresent) {
                return $global:GiteaAccountTestUser
            }
        }
        Mock Add-LocalGroupMember -ModuleName Gitea.Account {
            $global:GiteaAccountTestMemberPresent = $true
        }
        Mock New-LocalGroup -ModuleName Gitea.Account { throw 'Unexpected group creation.' }
        Mock New-LocalUser -ModuleName Gitea.Account { throw 'Existing passwords must not be reset.' }

        $parameters = Get-TestGiteaAccountParameters
        $result = New-GiteaLocalServiceAccount @parameters

        $result.GroupCreated | Should Be $false
        $result.UserCreated | Should Be $false
        $result.MembershipAdded | Should Be $true
        $events = @(Get-Content -LiteralPath $parameters.LogPath | ForEach-Object { $_ | ConvertFrom-Json })
        $events.Count | Should Be 2
        $event = $events[1]
        $event.Action | Should Be 'GroupMembershipChanged'
        $event.TargetResource | Should Be 'Group'
        $event.Result | Should Be 'Completed'
        Assert-MockCalled Add-LocalGroupMember -Times 1 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled New-LocalUser -Times 0 -ModuleName Gitea.Account -Scope It
        Remove-Variable GiteaAccountTestMemberPresent -Scope Global
    }

    It 'plans creation with WhatIf without requiring a password or changing host state' {
        Mock Get-LocalGroup -ModuleName Gitea.Account {}
        Mock Get-LocalUser -ModuleName Gitea.Account {}
        Mock New-LocalGroup -ModuleName Gitea.Account { throw 'WhatIf must not create a group.' }
        Mock New-LocalUser -ModuleName Gitea.Account { throw 'WhatIf must not create a user.' }
        Mock Add-LocalGroupMember -ModuleName Gitea.Account { throw 'WhatIf must not change membership.' }

        $parameters = Get-TestGiteaAccountParameters
        $result = New-GiteaLocalServiceAccount @parameters -WhatIf

        $result.Planned | Should Be $true
        $result.PlannedActions.Count | Should Be 3
        (Test-Path -LiteralPath $parameters.LogPath) | Should Be $false
        Assert-MockCalled New-LocalGroup -Times 0 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled New-LocalUser -Times 0 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled Add-LocalGroupMember -Times 0 -ModuleName Gitea.Account -Scope It
    }

    It 'fails safely when creation fails and does not expose the native error text' {
        Mock Get-LocalGroup -ModuleName Gitea.Account {}
        Mock Get-LocalUser -ModuleName Gitea.Account {}
        Mock New-LocalGroup -ModuleName Gitea.Account {
            param($Name)
            [pscustomobject]@{
                Name = $Name
                SID = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-21-100-200-300-1301')
            }
        }
        Mock New-LocalUser -ModuleName Gitea.Account {
            throw 'test-only native error text'
        }
        Mock Add-LocalGroupMember -ModuleName Gitea.Account {
            throw 'Membership must not be attempted after user creation fails.'
        }

        $failureMessage = $null
        $parameters = Get-TestGiteaAccountParameters -Password (New-TestGiteaSecureString)
        try {
            New-GiteaLocalServiceAccount @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'Failed to create the local user.'
        $failureMessage | Should Not Match 'test-only native error text'
        $events = @(Get-Content -LiteralPath $parameters.LogPath | ForEach-Object { $_ | ConvertFrom-Json })
        $events.Count | Should Be 3
        $events[2].Action | Should Be 'ServiceAccountCreated'
        $events[2].Result | Should Be 'Failed'
        $events[2].ErrorCode | Should Be 'OPERATION_FAILED'
        $events[2].ErrorSummary | Should Be 'The operation failed.'
        (Get-Content -LiteralPath $parameters.LogPath -Raw) | Should Not Match 'test-only native error text'
        Assert-MockCalled Add-LocalGroupMember -Times 0 -ModuleName Gitea.Account -Scope It
    }

    It 'refuses the built-in Administrators group before attempting changes' {
        $global:GiteaAccountTestGroup = New-TestLocalPrincipal -Name 'Administrators' -Sid 'S-1-5-32-544'
        Mock Get-LocalGroup -ModuleName Gitea.Account { return $global:GiteaAccountTestGroup }
        Mock Get-LocalUser -ModuleName Gitea.Account {}
        Mock New-LocalUser -ModuleName Gitea.Account { throw 'Must not create a user.' }
        Mock Add-LocalGroupMember -ModuleName Gitea.Account { throw 'Must not add a member.' }

        $failureMessage = $null
        $parameters = Get-TestGiteaAccountParameters -GroupName 'Administrators'
        try {
            New-GiteaLocalServiceAccount @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The built-in Administrators group cannot be used as a service group.'
        Assert-MockCalled New-LocalUser -Times 0 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled Add-LocalGroupMember -Times 0 -ModuleName Gitea.Account -Scope It
    }

    It 'refuses an existing service user that is directly in Administrators' {
        $global:GiteaAccountTestGroup = New-TestLocalPrincipal `
            -Name 'GiteaServiceGroup' -Sid 'S-1-5-21-100-200-300-1501'
        $global:GiteaAccountTestUser = New-TestLocalPrincipal `
            -Name 'svc_gitea' -Sid 'S-1-5-21-100-200-300-1502'
        $global:GiteaAccountTestAdministratorsMember = New-TestLocalPrincipal `
            -Name 'svc_gitea' -Sid 'S-1-5-21-100-200-300-1502'

        Mock Get-LocalGroup -ModuleName Gitea.Account { return $global:GiteaAccountTestGroup }
        Mock Get-LocalUser -ModuleName Gitea.Account { return $global:GiteaAccountTestUser }
        Mock Get-LocalGroupMember -ModuleName Gitea.Account {
            param($SID)
            if ($SID.Value -eq 'S-1-5-32-544') {
                return $global:GiteaAccountTestAdministratorsMember
            }
        }
        Mock Add-LocalGroupMember -ModuleName Gitea.Account {
            throw 'The service account must not gain membership.'
        }

        $failureMessage = $null
        $parameters = Get-TestGiteaAccountParameters
        try {
            New-GiteaLocalServiceAccount @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The local user is a member of the built-in Administrators group.'
        Assert-MockCalled Add-LocalGroupMember -Times 0 -ModuleName Gitea.Account -Scope It
    }

    It 'requires a non-empty secure password when creating a user without WhatIf' {
        Mock Get-LocalGroup -ModuleName Gitea.Account {}
        Mock Get-LocalUser -ModuleName Gitea.Account {}
        Mock New-LocalGroup -ModuleName Gitea.Account {
            param($Name)
            [pscustomobject]@{
                Name = $Name
                SID = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-21-100-200-300-1401')
            }
        }

        $failureMessage = $null
        $parameters = Get-TestGiteaAccountParameters
        try {
            New-GiteaLocalServiceAccount @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'A SecureString password is required to create a new local user.'
        Assert-MockCalled New-LocalGroup -Times 0 -ModuleName Gitea.Account -Scope It
    }

    It 'does not mutate accounts if the initial audit event cannot be written' {
        Mock Get-LocalGroup -ModuleName Gitea.Account {}
        Mock Get-LocalUser -ModuleName Gitea.Account {}
        Mock Write-GiteaLogEvent -ModuleName Gitea.Account {
            throw 'test-only logger failure text'
        }
        Mock New-LocalGroup -ModuleName Gitea.Account {
            throw 'The group must not be created before audit logging succeeds.'
        }
        Mock New-LocalUser -ModuleName Gitea.Account {
            throw 'The user must not be created before audit logging succeeds.'
        }

        $failureMessage = $null
        $parameters = Get-TestGiteaAccountParameters -Password (New-TestGiteaSecureString)
        try {
            New-GiteaLocalServiceAccount @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The account operation could not start because audit logging failed.'
        $failureMessage | Should Not Match 'test-only logger failure text'
        Assert-MockCalled New-LocalGroup -Times 0 -ModuleName Gitea.Account -Scope It
        Assert-MockCalled New-LocalUser -Times 0 -ModuleName Gitea.Account -Scope It
    }
}

Remove-Module Gitea.Account
