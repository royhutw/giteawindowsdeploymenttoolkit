Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$configurationModulePath = Join-Path $PSScriptRoot '..\Gitea.Config\Gitea.Config.psd1'
Import-Module -Name $configurationModulePath -ErrorAction Stop

function Resolve-GiteaFirewallProfiles {
    param(
        [AllowNull()]
        [string[]]$Profiles
    )

    if ($null -eq $Profiles -or $Profiles.Count -eq 0) {
        throw 'Explicit Windows Firewall profiles are required.'
    }

    $normalizedProfiles = New-Object 'System.Collections.Generic.List[string]'
    foreach ($profile in $Profiles) {
        $normalizedProfile = $null
        foreach ($allowedProfile in @('Domain', 'Private', 'Public')) {
            if ([string]::Equals(
                    $profile,
                    $allowedProfile,
                    [System.StringComparison]::OrdinalIgnoreCase
                )) {
                $normalizedProfile = $allowedProfile
                break
            }
        }

        if ($null -eq $normalizedProfile) {
            throw 'A Windows Firewall profile is invalid.'
        }

        if (-not $normalizedProfiles.Contains($normalizedProfile)) {
            $normalizedProfiles.Add($normalizedProfile)
        }
    }

    return [string[]]@(
        foreach ($allowedProfile in @('Domain', 'Private', 'Public')) {
            if ($normalizedProfiles.Contains($allowedProfile)) {
                $allowedProfile
            }
        }
    )
}

function Resolve-GiteaFirewallInstallationId {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value
    )

    if ($Value -notmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,31}$' -or
        $Value -match '(?i)(password|token|secret|private.?key|credential|bearer)' -or
        $Value -match '^[A-Fa-f0-9]{24,}$' -or
        ($Value.Length -ge 24 -and $Value -notmatch '-')) {
        throw 'The installation ID is invalid for a firewall rule name.'
    }

    return $Value
}

function New-GiteaFirewallRulePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$Configuration,

        [Parameter()]
        [AllowNull()]
        [string[]]$Profiles
    )

    try {
        $validation = Test-GiteaConfiguration -Configuration $Configuration
    }
    catch {
        throw 'A valid Gitea configuration is required to build a firewall rule plan.'
    }

    if ($null -eq $validation -or $validation.IsValid -ne $true) {
        throw 'A valid Gitea configuration is required to build a firewall rule plan.'
    }

    if ($Configuration.Firewall.Enabled -ne $true) {
        return [pscustomobject]@{
            Enabled = $false
            Profiles = @()
            Rules = @()
            Warnings = @()
        }
    }

    $normalizedProfiles = Resolve-GiteaFirewallProfiles -Profiles $Profiles
    $installationId = Resolve-GiteaFirewallInstallationId `
        -Value ([string]$Configuration.General.InstallationId)
    $remoteAddresses = [string[]]@($Configuration.Firewall.AllowedRemoteAddresses)
    $rules = New-Object 'System.Collections.Generic.List[object]'
    $warnings = New-Object 'System.Collections.Generic.List[string]'

    if (@($remoteAddresses | Where-Object { $_ -in @('0.0.0.0/0', '::/0') }).Count -gt 0) {
        $warnings.Add('A firewall rule allows traffic from every remote address; confirm this is intentional.')
    }

    $rules.Add([pscustomobject]@{
        Name = "GiteaToolkit-$installationId-Gitea-HTTP"
        Description = "Managed by Gitea Windows Deployment Toolkit; Installation ID=$installationId; Rule=Gitea HTTP."
        Profile = $normalizedProfiles
        Direction = 'Inbound'
        Protocol = 'TCP'
        LocalPort = [int]$Configuration.Firewall.HttpPort
        RemoteAddress = $remoteAddresses
        Action = 'Allow'
        Enabled = $true
    })

    if ($Configuration.Firewall.HttpsEnabled -eq $true) {
        $rules.Add([pscustomobject]@{
            Name = "GiteaToolkit-$installationId-Gitea-HTTPS"
            Description = "Managed by Gitea Windows Deployment Toolkit; Installation ID=$installationId; Rule=Gitea HTTPS."
            Profile = $normalizedProfiles
            Direction = 'Inbound'
            Protocol = 'TCP'
            LocalPort = [int]$Configuration.TLS.HttpsPort
            RemoteAddress = $remoteAddresses
            Action = 'Allow'
            Enabled = $true
        })
    }

    return [pscustomobject]@{
        Enabled = $true
        Profiles = $normalizedProfiles
        Rules = @($rules.ToArray())
        Warnings = @($warnings.ToArray())
    }
}

Export-ModuleMember -Function @(
    'New-GiteaFirewallRulePlan'
)
