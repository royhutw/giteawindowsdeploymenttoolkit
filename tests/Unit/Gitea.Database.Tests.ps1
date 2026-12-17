$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Database\Gitea.Database.psd1'
Import-Module -Name $modulePath -Force

Describe 'Test-GiteaSQLiteDatabasePath' {
    BeforeEach {
        $script:DatabaseDirectory = Join-Path $TestDrive ('database-' + [guid]::NewGuid().ToString('N'))
        [void](New-Item -ItemType Directory -Path $script:DatabaseDirectory -Force)
        $script:DatabaseFilePath = Join-Path $script:DatabaseDirectory 'gitea.db'
    }

    It 'reports an absent database target without creating it' {
        $result = Test-GiteaSQLiteDatabasePath `
            -DatabaseDirectory $script:DatabaseDirectory `
            -DatabaseFilePath $script:DatabaseFilePath

        $result.TargetExists | Should Be $false
        $result.TargetState | Should Be 'Absent'
        (Test-Path -LiteralPath $script:DatabaseFilePath) | Should Be $false
    }

    It 'reports but does not modify an existing target' {
        Set-Content -LiteralPath $script:DatabaseFilePath -Value 'preserve'

        $result = Test-GiteaSQLiteDatabasePath `
            -DatabaseDirectory $script:DatabaseDirectory `
            -DatabaseFilePath $script:DatabaseFilePath

        $result.TargetExists | Should Be $true
        $result.TargetState | Should Be 'ExistingTarget'
        (Get-Content -LiteralPath $script:DatabaseFilePath) | Should Be 'preserve'
    }

    It 'rejects a database file path outside the configured directory' {
        $outsidePath = Join-Path $TestDrive 'database-copy\gitea.db'
        [void](New-Item -ItemType Directory -Path (Split-Path -Parent $outsidePath) -Force)

        $thrown = $false
        try {
            Test-GiteaSQLiteDatabasePath `
                -DatabaseDirectory $script:DatabaseDirectory `
                -DatabaseFilePath $outsidePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The SQLite database file path must be inside the database directory.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a missing database directory' {
        $missingDirectory = Join-Path $TestDrive 'missing-database'

        $thrown = $false
        try {
            Test-GiteaSQLiteDatabasePath `
                -DatabaseDirectory $missingDirectory `
                -DatabaseFilePath (Join-Path $missingDirectory 'gitea.db')
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The database directory must already exist.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a relative database file path' {
        $thrown = $false
        try {
            Test-GiteaSQLiteDatabasePath `
                -DatabaseDirectory $script:DatabaseDirectory `
                -DatabaseFilePath 'gitea.db'
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The SQLite database file path must be an absolute path.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a missing database file parent directory' {
        $missingParentFilePath = Join-Path $script:DatabaseDirectory 'missing\gitea.db'

        $thrown = $false
        try {
            Test-GiteaSQLiteDatabasePath `
                -DatabaseDirectory $script:DatabaseDirectory `
                -DatabaseFilePath $missingParentFilePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The SQLite database file parent directory must already exist.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a directory at the database file path' {
        [void](New-Item -ItemType Directory -Path $script:DatabaseFilePath)

        $thrown = $false
        try {
            Test-GiteaSQLiteDatabasePath `
                -DatabaseDirectory $script:DatabaseDirectory `
                -DatabaseFilePath $script:DatabaseFilePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'A directory exists at the SQLite database file path.'
        }

        $thrown | Should Be $true
        (Test-Path -LiteralPath $script:DatabaseFilePath -PathType Container) | Should Be $true
    }
}
