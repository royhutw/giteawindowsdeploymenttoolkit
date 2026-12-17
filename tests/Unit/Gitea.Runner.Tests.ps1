$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Runner\Gitea.Runner.psd1'
Import-Module -Name $modulePath -Force

Describe 'Test-GiteaRunnerTargetPaths' {
    BeforeEach {
        $script:RunnerPath = Join-Path $TestDrive ('runner-' + [guid]::NewGuid().ToString('N'))
        $script:WorkDirectory = Join-Path $script:RunnerPath 'Work'
        $script:DataPath = Join-Path $TestDrive ('data-' + [guid]::NewGuid().ToString('N'))
        $script:DatabasePath = Join-Path $TestDrive ('database-' + [guid]::NewGuid().ToString('N'))
    }

    It 'reports absent targets without creating directories' {
        $result = Test-GiteaRunnerTargetPaths `
            -RunnerPath $script:RunnerPath `
            -WorkDirectory $script:WorkDirectory `
            -DataPath $script:DataPath `
            -DatabasePath $script:DatabasePath

        $result.RunnerPathState | Should Be 'Absent'
        $result.WorkDirectoryState | Should Be 'Absent'
        $result.PathsClear | Should Be $true
        $result.ReparsePointFree | Should Be $true
        (Test-Path -LiteralPath $script:RunnerPath) | Should Be $false
        (Test-Path -LiteralPath $script:WorkDirectory) | Should Be $false
    }

    It 'flags the runner root containing an empty work directory for review' {
        [void](New-Item -ItemType Directory -Path $script:WorkDirectory -Force)

        $result = Test-GiteaRunnerTargetPaths `
            -RunnerPath $script:RunnerPath `
            -WorkDirectory $script:WorkDirectory `
            -DataPath $script:DataPath `
            -DatabasePath $script:DatabasePath

        $result.RunnerPathState | Should Be 'NonEmpty'
        $result.WorkDirectoryState | Should Be 'Empty'
        $result.PathsClear | Should Be $false
    }

    It 'reports a non-empty work directory without exposing or modifying its contents' {
        [void](New-Item -ItemType Directory -Path $script:WorkDirectory -Force)
        $existingFile = Join-Path $script:WorkDirectory 'keep.txt'
        Set-Content -LiteralPath $existingFile -Value 'preserve'

        $result = Test-GiteaRunnerTargetPaths `
            -RunnerPath $script:RunnerPath `
            -WorkDirectory $script:WorkDirectory `
            -DataPath $script:DataPath `
            -DatabasePath $script:DatabasePath

        $result.WorkDirectoryState | Should Be 'NonEmpty'
        $result.PathsClear | Should Be $false
        ($result.PSObject.Properties.Name -contains 'Entries') | Should Be $false
        (Get-Content -LiteralPath $existingFile) | Should Be 'preserve'
    }

    It 'rejects a work directory outside the runner path' {
        $outsideWorkDirectory = Join-Path $TestDrive 'other-work'
        $thrown = $false
        try {
            Test-GiteaRunnerTargetPaths `
                -RunnerPath $script:RunnerPath `
                -WorkDirectory $outsideWorkDirectory `
                -DataPath $script:DataPath `
                -DatabasePath $script:DatabasePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The runner work directory must be under the runner path.'
        }

        $thrown | Should Be $true
    }

    It 'rejects runner paths that overlap the data path' {
        $nestedDataPath = Join-Path $script:RunnerPath 'Data'
        $thrown = $false
        try {
            Test-GiteaRunnerTargetPaths `
                -RunnerPath $script:RunnerPath `
                -WorkDirectory $script:WorkDirectory `
                -DataPath $nestedDataPath `
                -DatabasePath $script:DatabasePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The runner path and work directory must not overlap data or database paths.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a work directory that overlaps the database path' {
        $nestedDatabasePath = Join-Path $script:WorkDirectory 'Database'
        $thrown = $false
        try {
            Test-GiteaRunnerTargetPaths `
                -RunnerPath $script:RunnerPath `
                -WorkDirectory $script:WorkDirectory `
                -DataPath $script:DataPath `
                -DatabasePath $nestedDatabasePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The runner path and work directory must not overlap data or database paths.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a file at the work directory path' {
        [void](New-Item -ItemType Directory -Path $script:RunnerPath)
        Set-Content -LiteralPath $script:WorkDirectory -Value 'preserve'

        $thrown = $false
        try {
            Test-GiteaRunnerTargetPaths `
                -RunnerPath $script:RunnerPath `
                -WorkDirectory $script:WorkDirectory `
                -DataPath $script:DataPath `
                -DatabasePath $script:DatabasePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'A file exists at the runner work directory path.'
        }

        $thrown | Should Be $true
        (Get-Content -LiteralPath $script:WorkDirectory) | Should Be 'preserve'
    }

    It 'rejects a reparse point anywhere in the runner path chain' {
        [void](New-Item -ItemType Directory -Path $script:RunnerPath)
        $global:GiteaRunnerTestReparsePath = [System.IO.Path]::GetFullPath($script:RunnerPath)
        Mock Get-GiteaRunnerPathAttributes -ModuleName Gitea.Runner {
            if ([string]::Equals(
                $Path,
                $global:GiteaRunnerTestReparsePath,
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
                return [System.IO.FileAttributes]::Directory -bor
                    [System.IO.FileAttributes]::ReparsePoint
            }

            return [System.IO.File]::GetAttributes($Path)
        }

        $thrown = $false
        try {
            Test-GiteaRunnerTargetPaths `
                -RunnerPath $script:RunnerPath `
                -WorkDirectory $script:WorkDirectory `
                -DataPath $script:DataPath `
                -DatabasePath $script:DatabasePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'runner directory path traverses a reparse point.'
        }
        finally {
            Remove-Variable -Name GiteaRunnerTestReparsePath -Scope Global -ErrorAction SilentlyContinue
        }

        $thrown | Should Be $true
    }

    It 'rejects relative paths' {
        $thrown = $false
        try {
            Test-GiteaRunnerTargetPaths `
                -RunnerPath 'Runner' `
                -WorkDirectory $script:WorkDirectory `
                -DataPath $script:DataPath `
                -DatabasePath $script:DatabasePath
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The runner path must be an absolute path.'
        }

        $thrown | Should Be $true
    }
}
