$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Server\Gitea.Server.psd1'
Import-Module -Name $modulePath -Force

Describe 'Test-GiteaServerTargetPaths' {
    BeforeEach {
        $script:ServerPath = Join-Path $TestDrive ('server-' + [guid]::NewGuid().ToString('N'))
        $script:DataPath = Join-Path $TestDrive ('data-' + [guid]::NewGuid().ToString('N'))
    }

    It 'reports absent targets without creating directories' {
        $result = Test-GiteaServerTargetPaths -ServerPath $script:ServerPath -DataPath $script:DataPath

        $result.ServerPathState | Should Be 'Absent'
        $result.DataPathState | Should Be 'Absent'
        $result.PathsClear | Should Be $true
        (Test-Path -LiteralPath $script:ServerPath) | Should Be $false
        (Test-Path -LiteralPath $script:DataPath) | Should Be $false
    }

    It 'reports empty directories as clear' {
        [void](New-Item -ItemType Directory -Path $script:ServerPath)
        [void](New-Item -ItemType Directory -Path $script:DataPath)

        $result = Test-GiteaServerTargetPaths -ServerPath $script:ServerPath -DataPath $script:DataPath

        $result.ServerPathState | Should Be 'Empty'
        $result.DataPathState | Should Be 'Empty'
        $result.PathsClear | Should Be $true
    }

    It 'flags a non-empty server directory for review without returning its contents' {
        [void](New-Item -ItemType Directory -Path $script:ServerPath)
        Set-Content -LiteralPath (Join-Path $script:ServerPath 'keep.txt') -Value 'preserve'

        $result = Test-GiteaServerTargetPaths -ServerPath $script:ServerPath -DataPath $script:DataPath

        $result.ServerPathState | Should Be 'NonEmpty'
        $result.PathsClear | Should Be $false
        ($result.PSObject.Properties.Name -contains 'Entries') | Should Be $false
        (Get-Content -LiteralPath (Join-Path $script:ServerPath 'keep.txt')) | Should Be 'preserve'
    }

    It 'flags a non-empty data directory for review' {
        [void](New-Item -ItemType Directory -Path $script:DataPath)
        Set-Content -LiteralPath (Join-Path $script:DataPath 'keep.txt') -Value 'preserve'

        $result = Test-GiteaServerTargetPaths -ServerPath $script:ServerPath -DataPath $script:DataPath

        $result.DataPathState | Should Be 'NonEmpty'
        $result.PathsClear | Should Be $false
        (Get-Content -LiteralPath (Join-Path $script:DataPath 'keep.txt')) | Should Be 'preserve'
    }

    It 'rejects overlapping server and data paths' {
        $nestedDataPath = Join-Path $script:ServerPath 'Data'

        $thrown = $false
        try {
            Test-GiteaServerTargetPaths -ServerPath $script:ServerPath -DataPath $nestedDataPath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The server and data paths must not overlap.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a file at a configured directory path' {
        Set-Content -LiteralPath $script:ServerPath -Value 'preserve'

        $thrown = $false
        try {
            Test-GiteaServerTargetPaths -ServerPath $script:ServerPath -DataPath $script:DataPath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'A file exists at the server directory path.'
        }

        $thrown | Should Be $true
        (Get-Content -LiteralPath $script:ServerPath) | Should Be 'preserve'
    }

    It 'rejects relative paths' {
        $thrown = $false
        try {
            Test-GiteaServerTargetPaths -ServerPath 'Server' -DataPath $script:DataPath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The server path must be an absolute path.'
        }

        $thrown | Should Be $true
    }
}
