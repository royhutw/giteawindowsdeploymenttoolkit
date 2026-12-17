$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Backup\Gitea.Backup.psd1'
Import-Module -Name $modulePath -Force

Describe 'Test-GiteaBackupTargetPaths' {
    BeforeEach {
        $script:BackupPath = Join-Path $TestDrive ('backup-' + [guid]::NewGuid().ToString('N'))
        $script:SourcePaths = @(
            (Join-Path $TestDrive ('data-' + [guid]::NewGuid().ToString('N')))
            (Join-Path $TestDrive ('database-' + [guid]::NewGuid().ToString('N')))
        )
    }

    It 'reports an absent target without creating it' {
        $result = Test-GiteaBackupTargetPaths `
            -BackupPath $script:BackupPath `
            -SourcePaths $script:SourcePaths

        $result.TargetState | Should Be 'Absent'
        $result.TargetClear | Should Be $true
        $result.SourcePathCount | Should Be 2
        $result.ReparsePointFree | Should Be $true
        (Test-Path -LiteralPath $script:BackupPath) | Should Be $false
    }

    It 'reports an empty target directory as clear' {
        [void](New-Item -ItemType Directory -Path $script:BackupPath)

        $result = Test-GiteaBackupTargetPaths `
            -BackupPath $script:BackupPath `
            -SourcePaths $script:SourcePaths

        $result.TargetState | Should Be 'Empty'
        $result.TargetClear | Should Be $true
    }

    It 'flags non-empty target directories for review without exposing or changing contents' {
        [void](New-Item -ItemType Directory -Path $script:BackupPath)
        $existingFile = Join-Path $script:BackupPath 'keep.txt'
        Set-Content -LiteralPath $existingFile -Value 'preserve'

        $result = Test-GiteaBackupTargetPaths `
            -BackupPath $script:BackupPath `
            -SourcePaths $script:SourcePaths

        $result.TargetState | Should Be 'NonEmpty'
        $result.TargetClear | Should Be $false
        ($result.PSObject.Properties.Name -contains 'Entries') | Should Be $false
        (Get-Content -LiteralPath $existingFile) | Should Be 'preserve'
    }

    It 'rejects a target equal to a source path' {
        $thrown = $false
        try {
            Test-GiteaBackupTargetPaths `
                -BackupPath $script:SourcePaths[0] `
                -SourcePaths $script:SourcePaths
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The backup target must not overlap any source path.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a target nested inside a source path' {
        $sourceRoot = Join-Path $TestDrive 'source-root'
        $nestedBackupPath = Join-Path $sourceRoot 'backups'

        $thrown = $false
        try {
            Test-GiteaBackupTargetPaths `
                -BackupPath $nestedBackupPath `
                -SourcePaths @($sourceRoot)
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The backup target must not overlap any source path.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a source path nested inside the backup target' {
        $sourcePath = Join-Path $script:BackupPath 'source-data'

        $thrown = $false
        try {
            Test-GiteaBackupTargetPaths `
                -BackupPath $script:BackupPath `
                -SourcePaths @($sourcePath)
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The backup target must not overlap any source path.'
        }

        $thrown | Should Be $true
    }

    It 'rejects a file at the backup target path without modifying it' {
        Set-Content -LiteralPath $script:BackupPath -Value 'preserve'

        $thrown = $false
        try {
            Test-GiteaBackupTargetPaths `
                -BackupPath $script:BackupPath `
                -SourcePaths $script:SourcePaths
        }
        catch {
            $thrown = $_.Exception.Message -eq 'A file exists at the backup target path.'
        }

        $thrown | Should Be $true
        (Get-Content -LiteralPath $script:BackupPath) | Should Be 'preserve'
    }

    It 'rejects a reparse point in the target path chain' {
        [void](New-Item -ItemType Directory -Path $script:BackupPath)
        $global:GiteaBackupTestReparsePath = [System.IO.Path]::GetFullPath($script:BackupPath)
        Mock Get-GiteaBackupPathAttributes -ModuleName Gitea.Backup {
            if ([string]::Equals(
                $Path,
                $global:GiteaBackupTestReparsePath,
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
                return [System.IO.FileAttributes]::Directory -bor
                    [System.IO.FileAttributes]::ReparsePoint
            }

            return [System.IO.File]::GetAttributes($Path)
        }

        $thrown = $false
        try {
            Test-GiteaBackupTargetPaths `
                -BackupPath $script:BackupPath `
                -SourcePaths $script:SourcePaths
        }
        catch {
            $thrown = $_.Exception.Message -eq 'The backup target path traverses a reparse point.'
        }
        finally {
            Remove-Variable -Name GiteaBackupTestReparsePath -Scope Global -ErrorAction SilentlyContinue
        }

        $thrown | Should Be $true
    }

    It 'rejects relative destination and source paths' {
        $destinationThrown = $false
        try {
            Test-GiteaBackupTargetPaths `
                -BackupPath 'Backup' `
                -SourcePaths $script:SourcePaths
        }
        catch {
            $destinationThrown = $_.Exception.Message -eq 'The backup path must be an absolute path.'
        }

        $sourceThrown = $false
        try {
            Test-GiteaBackupTargetPaths `
                -BackupPath $script:BackupPath `
                -SourcePaths @('Data')
        }
        catch {
            $sourceThrown = $_.Exception.Message -eq 'A backup source path must be an absolute path.'
        }

        $destinationThrown | Should Be $true
        $sourceThrown | Should Be $true
    }

    It 'requires at least one source path' {
        $thrown = $false
        try {
            Test-GiteaBackupTargetPaths `
                -BackupPath $script:BackupPath `
                -SourcePaths @()
        }
        catch {
            $thrown = $_.Exception.Message -eq 'At least one source path must be provided.'
        }

        $thrown | Should Be $true
    }
}
