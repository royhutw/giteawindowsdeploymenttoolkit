Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-GiteaLocalWindowsServices {
    try {
        return @(Get-Service -ErrorAction Stop)
    }
    catch {
        throw 'Local Windows services could not be inspected.'
    }
}

function Get-GiteaServiceStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$ServiceName
    )

    if ([string]::IsNullOrWhiteSpace($ServiceName)) {
        throw 'ServiceName must not be empty.'
    }

    $services = @(Get-GiteaLocalWindowsServices)
    $matchingServices = New-Object 'System.Collections.Generic.List[object]'
    foreach ($service in $services) {
        if ($null -eq $service -or $null -eq $service.PSObject.Properties['Name']) {
            throw 'The Windows service query returned an incomplete result.'
        }

        if ([string]::Equals(
                [string]$service.Name,
                $ServiceName,
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
            $matchingServices.Add($service)
        }
    }

    if ($matchingServices.Count -gt 1) {
        throw 'The Windows service query returned ambiguous results.'
    }

    if ($matchingServices.Count -eq 0) {
        return [pscustomobject]@{
            ServiceName = $ServiceName
            Exists = $false
            Status = $null
            CanStop = $null
        }
    }

    $service = $matchingServices[0]
    if ($null -eq $service.PSObject.Properties['Status'] -or
        $null -eq $service.PSObject.Properties['CanStop'] -or
        $null -eq $service.Status) {
        throw 'The Windows service query returned an incomplete result.'
    }

    return [pscustomobject]@{
        ServiceName = [string]$service.Name
        Exists = $true
        Status = [string]$service.Status
        CanStop = [bool]$service.CanStop
    }
}

Export-ModuleMember -Function @(
    'Get-GiteaServiceStatus'
)
