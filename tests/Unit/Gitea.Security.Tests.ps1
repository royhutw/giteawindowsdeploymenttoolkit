$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Security\Gitea.Security.psd1'
Import-Module -Name $modulePath -Force

Describe 'Test-GiteaPrivateKeyLocation' {
    BeforeEach {
        $script:RepositoryRoot = Join-Path $TestDrive ('repository-' + [guid]::NewGuid().ToString('N'))
        $script:PrivateKeyPath = Join-Path $TestDrive ('secrets-' + [guid]::NewGuid().ToString('N') + '\gitea.key')
        [void](New-Item -ItemType Directory -Path $script:RepositoryRoot)
        [void](New-Item -ItemType Directory -Path (Split-Path -Parent $script:PrivateKeyPath))
        [void](New-Item -ItemType File -Path $script:PrivateKeyPath)
    }

    It 'accepts an empty key file outside the repository without returning file contents' {
        $result = Test-GiteaPrivateKeyLocation `
            -PrivateKeyPath $script:PrivateKeyPath `
            -RepositoryRoot $script:RepositoryRoot

        $result.PrivateKeyState | Should Be 'Present'
        $result.IsOutsideRepository | Should Be $true
        $result.ReparsePointFree | Should Be $true
        ($result.PSObject.Properties.Name -contains 'Content') | Should Be $false
        (Get-Item -LiteralPath $script:PrivateKeyPath).Length | Should Be 0
    }

    It 'rejects a private key inside the repository' {
        $keyPath = Join-Path $script:RepositoryRoot 'private.key'
        [void](New-Item -ItemType File -Path $keyPath)

        $failureMessage = $null
        try {
            Test-GiteaPrivateKeyLocation -PrivateKeyPath $keyPath -RepositoryRoot $script:RepositoryRoot
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The private key must be outside the repository.'
        $failureMessage | Should Not Match 'private\.key'
    }

    It 'rejects a missing key file without echoing its path' {
        $missingKeyPath = Join-Path (Split-Path -Parent $script:PrivateKeyPath) 'missing-secret.key'

        $failureMessage = $null
        try {
            Test-GiteaPrivateKeyLocation -PrivateKeyPath $missingKeyPath -RepositoryRoot $script:RepositoryRoot
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'A required security path does not exist.'
        $failureMessage | Should Not Match 'missing-secret'
    }

    It 'rejects relative paths' {
        $failureMessage = $null
        try {
            Test-GiteaPrivateKeyLocation -PrivateKeyPath '.\private.key' -RepositoryRoot $script:RepositoryRoot
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'Private key and repository paths must be absolute.'
    }

    It 'rejects a directory supplied as the private key file' {
        $failureMessage = $null
        try {
            Test-GiteaPrivateKeyLocation -PrivateKeyPath $script:RepositoryRoot -RepositoryRoot $script:RepositoryRoot
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The private key path must refer to a file.'
    }

    It 'rejects a reparse point anywhere in the key or repository path chain' {
        $global:GiteaSecurityTestPrivateKeyPath = [System.IO.Path]::GetFullPath($script:PrivateKeyPath)
        Mock Get-GiteaSecurityPathInfo -ModuleName Gitea.Security {
            if ($Path -eq $global:GiteaSecurityTestPrivateKeyPath) {
                return [pscustomobject]@{
                    Attributes = [System.IO.FileAttributes]::Normal
                    HasReparsePoint = $true
                }
            }

            return [pscustomobject]@{
                Attributes = [System.IO.FileAttributes]::Directory
                HasReparsePoint = $false
            }
        }

        $failureMessage = $null
        try {
            Test-GiteaPrivateKeyLocation `
                -PrivateKeyPath $script:PrivateKeyPath `
                -RepositoryRoot $script:RepositoryRoot
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The private key and repository paths must not traverse reparse points.'
    }
}

Remove-Variable -Name GiteaSecurityTestPrivateKeyPath -Scope Global -ErrorAction SilentlyContinue
Remove-Module Gitea.Security
