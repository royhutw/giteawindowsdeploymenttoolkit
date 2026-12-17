$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Restore\Gitea.Restore.psd1'
Import-Module -Name $modulePath -Force

Describe 'Test-GiteaRestoreTargetPaths' {
    BeforeEach {
        $script:TargetPaths = @(
            (Join-Path $TestDrive ('server-' + [guid]::NewGuid().ToString('N')))
            (Join-Path $TestDrive ('data-' + [guid]::NewGuid().ToString('N')))
        )
        $script:ProtectedPaths = @(
            (Join-Path $TestDrive ('backup-' + [guid]::NewGuid().ToString('N')))
        )
    }

    It 'reports absent targets without creating directories' {
        $result = Test-GiteaRestoreTargetPaths `
            -TargetPaths $script:TargetPaths `
            -ProtectedPaths $script:ProtectedPaths

        $result.TargetCount | Should Be 2
        $result.ProtectedPathCount | Should Be 1
        $result.TargetsClear | Should Be $true
        $result.ReparsePointFree | Should Be $true
        $result.Targets[0].State | Should Be 'Absent'
        $result.Targets[1].State | Should Be 'Absent'
        (Test-Path -LiteralPath $script:TargetPaths[0]) | Should Be $false
        (Test-Path -LiteralPath $script:TargetPaths[1]) | Should Be $false
    }

    It 'reports an empty target directory as clear' {
        [void](New-Item -ItemType Directory -Path $script:TargetPaths[0])

        $result = Test-GiteaRestoreTargetPaths `
            -TargetPaths $script:TargetPaths[0] `
            -ProtectedPaths $script:ProtectedPaths

        $result.Targets[0].State | Should Be 'Empty'
        $result.Targets[0].Clear | Should Be $true
        $result.TargetsClear | Should Be $true
    }

    It 'flags non-empty targets for review without exposing or changing contents' {
        [void](New-Item -ItemType Directory -Path $script:TargetPaths[0])
        $existingFile = Join-Path $script:TargetPaths[0] 'keep.txt'
        Set-Content -LiteralPath $existingFile -Value 'preserve'

        $result = Test-GiteaRestoreTargetPaths `
            -TargetPaths $script:TargetPaths[0] `
            -ProtectedPaths $script:ProtectedPaths

        $result.Targets[0].State | Should Be 'NonEmpty'
        $result.Targets[0].Clear | Should Be $false
        $result.TargetsClear | Should Be $false
        ($result.Targets[0].PSObject.Properties.Name -contains 'Entries') | Should Be $false
        (Get-Content -LiteralPath $existingFile) | Should Be 'preserve'
    }

    It 'rejects overlapping restore target paths' {
        $nestedTargetPath = Join-Path $script:TargetPaths[0] 'Data'
        $thrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths @($script:TargetPaths[0], $nestedTargetPath) `
                -ProtectedPaths $script:ProtectedPaths
        }
        catch {
            $thrown = $_.Exception.Message -eq 'Restore target paths must not overlap each other.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a restore target equal to a protected path' {
        $thrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths $script:ProtectedPaths[0] `
                -ProtectedPaths $script:ProtectedPaths
        }
        catch {
            $thrown = $_.Exception.Message -eq 'A restore target path must not overlap a protected path.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a restore target nested inside a protected path' {
        $protectedRoot = Join-Path $TestDrive 'protected-root'
        $nestedTargetPath = Join-Path $protectedRoot 'target'
        $thrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths $nestedTargetPath `
                -ProtectedPaths @($protectedRoot)
        }
        catch {
            $thrown = $_.Exception.Message -eq 'A restore target path must not overlap a protected path.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a file at a restore target path without modifying it' {
        Set-Content -LiteralPath $script:TargetPaths[0] -Value 'preserve'

        $thrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths $script:TargetPaths[0] `
                -ProtectedPaths $script:ProtectedPaths
        }
        catch {
            $thrown = $_.Exception.Message -eq 'A file exists at a restore target path.'
        }

        $thrown | Should Be $true
        (Get-Content -LiteralPath $script:TargetPaths[0]) | Should Be 'preserve'
    }

    It 'rejects a reparse point in a restore target path chain' {
        [void](New-Item -ItemType Directory -Path $script:TargetPaths[0])
        $global:GiteaRestoreTestReparsePath = [System.IO.Path]::GetFullPath($script:TargetPaths[0])
        Mock Get-GiteaRestorePathAttributes -ModuleName Gitea.Restore {
            if ([string]::Equals(
                $Path,
                $global:GiteaRestoreTestReparsePath,
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
                return [System.IO.FileAttributes]::Directory -bor
                    [System.IO.FileAttributes]::ReparsePoint
            }

            return [System.IO.File]::GetAttributes($Path)
        }

        $thrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths $script:TargetPaths[0] `
                -ProtectedPaths $script:ProtectedPaths
        }
        catch {
            $thrown = $_.Exception.Message -eq 'A restore target path traverses a reparse point.'
        }
        finally {
            Remove-Variable -Name GiteaRestoreTestReparsePath -Scope Global -ErrorAction SilentlyContinue
        }

        $thrown | Should Be $true
    }

    It 'rejects relative target and protected paths' {
        $targetThrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths @('Server') `
                -ProtectedPaths $script:ProtectedPaths
        }
        catch {
            $targetThrown = $_.Exception.Message -eq 'A restore target path must be an absolute path.'
        }

        $protectedThrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths $script:TargetPaths[0] `
                -ProtectedPaths @('Backup')
        }
        catch {
            $protectedThrown = $_.Exception.Message -eq 'A protected path must be an absolute path.'
        }

        $targetThrown | Should Be $true
        $protectedThrown | Should Be $true
    }

    It 'requires restore targets and protected paths' {
        $targetsThrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths @() `
                -ProtectedPaths $script:ProtectedPaths
        }
        catch {
            $targetsThrown = $_.Exception.Message -eq 'At least one restore target path must be provided.'
        }

        $protectedThrown = $false
        try {
            Test-GiteaRestoreTargetPaths `
                -TargetPaths $script:TargetPaths[0] `
                -ProtectedPaths @()
        }
        catch {
            $protectedThrown = $_.Exception.Message -eq 'At least one protected path must be provided.'
        }

        $targetsThrown | Should Be $true
        $protectedThrown | Should Be $true
    }
}
