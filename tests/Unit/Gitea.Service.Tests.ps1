$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Service\Gitea.Service.psd1'
Import-Module -Name $modulePath -Force

Describe 'Get-GiteaServiceStatus' {
    BeforeEach {
        $global:GiteaServiceTestServices = @()
    }

    It 'returns only a minimal status snapshot for an existing service' {
        $global:GiteaServiceTestServices = @(
            [pscustomobject]@{
                Name = 'GiteaServer'
                Status = 'Running'
                CanStop = $true
                ServiceHandle = 'must not be returned'
            }
        )
        Mock Get-Service -ModuleName Gitea.Service {
            return $global:GiteaServiceTestServices
        }

        $result = Get-GiteaServiceStatus -ServiceName 'giteaserver'

        $result.ServiceName | Should Be 'GiteaServer'
        $result.Exists | Should Be $true
        $result.Status | Should Be 'Running'
        $result.CanStop | Should Be $true
        ($result.PSObject.Properties.Name -contains 'ServiceHandle') | Should Be $false
    }

    It 'reports an absent service without treating it as running' {
        $global:GiteaServiceTestServices = @(
            [pscustomobject]@{
                Name = 'UnrelatedService'
                Status = 'Running'
                CanStop = $true
            }
        )
        Mock Get-Service -ModuleName Gitea.Service {
            return $global:GiteaServiceTestServices
        }

        $result = Get-GiteaServiceStatus -ServiceName 'MissingService'

        $result.Exists | Should Be $false
        ($null -eq $result.Status) | Should Be $true
        ($null -eq $result.CanStop) | Should Be $true
    }

    It 'rejects a blank service name' {
        $thrown = $false
        try {
            Get-GiteaServiceStatus -ServiceName ' '
        }
        catch {
            $thrown = $_.Exception.Message -eq 'ServiceName must not be empty.'
        }

        $thrown | Should Be $true
    }

    It 'reports inspection failures without exposing native error details' {
        Mock Get-Service -ModuleName Gitea.Service {
            throw 'sensitive service details'
        }

        $thrown = $false
        try {
            Get-GiteaServiceStatus -ServiceName 'GiteaServer'
        }
        catch {
            $thrown = $_.Exception.Message -eq 'Local Windows services could not be inspected.'
        }

        $thrown | Should Be $true
    }

    It 'rejects incomplete service query results' {
        $global:GiteaServiceTestServices = @(
            [pscustomobject]@{
                Name = 'GiteaServer'
                Status = 'Running'
            }
        )
        Mock Get-Service -ModuleName Gitea.Service {
            return $global:GiteaServiceTestServices
        }

        $thrown = $false
        try {
            Get-GiteaServiceStatus -ServiceName 'GiteaServer'
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The Windows service query returned an incomplete result.'
        }

        $thrown | Should Be $true
    }
}
