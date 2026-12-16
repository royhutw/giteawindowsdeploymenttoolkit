$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Common\Gitea.Common.psd1'
Import-Module -Name $modulePath -Force

Describe 'Gitea.Common path utilities' {
    It 'normalizes relative paths' {
        $path = Join-Path $TestDrive 'nested\..\server'
        $resolved = Resolve-GiteaPath -Path $path

        $resolved | Should Be ([System.IO.Path]::GetFullPath($path))
    }

    It 'detects paths within a root without accepting a sibling prefix' {
        $root = Join-Path $TestDrive 'gitea'
        $child = Join-Path $root 'Data'
        $sibling = Join-Path $TestDrive 'gitea-backup'

        (Test-GiteaPathWithinRoot -Path $child -Root $root) | Should Be $true
        (Test-GiteaPathWithinRoot -Path $sibling -Root $root) | Should Be $false
    }
}

Describe 'New-GiteaDirectory' {
    It 'creates a directory and reports the result' {
        $path = Join-Path $TestDrive 'new-directory'

        $result = New-GiteaDirectory -Path $path

        (Test-Path -LiteralPath $path -PathType Container) | Should Be $true
        $result.Created | Should Be $true
        $result.Planned | Should Be $false
    }

    It 'is idempotent and preserves existing contents' {
        $path = Join-Path $TestDrive 'existing-directory'
        [void](New-Item -ItemType Directory -Path $path)
        Set-Content -LiteralPath (Join-Path $path 'keep.txt') -Value 'preserve'

        $result = New-GiteaDirectory -Path $path

        $result.Created | Should Be $false
        (Get-Content -LiteralPath (Join-Path $path 'keep.txt')) | Should Be 'preserve'
    }

    It 'refuses to replace a file with a directory' {
        $path = Join-Path $TestDrive 'existing-file'
        Set-Content -LiteralPath $path -Value 'preserve'

        $thrown = $false
        try {
            New-GiteaDirectory -Path $path
        }
        catch {
            $thrown = $true
        }

        $thrown | Should Be $true
        (Get-Content -LiteralPath $path) | Should Be 'preserve'
    }

    It 'honors WhatIf without creating the directory' {
        $path = Join-Path $TestDrive 'planned-directory'

        $result = New-GiteaDirectory -Path $path -WhatIf

        $result.Planned | Should Be $true
        (Test-Path -LiteralPath $path) | Should Be $false
    }
}

Describe 'Invoke-GiteaProcess' {
    It 'returns the child process exit code and captures output only when requested' {
        $hostPath = (Get-Process -Id $PID).Path
        $arguments = @(
            '-NoProfile'
            '-NonInteractive'
            '-Command'
            '[Console]::WriteLine("controlled output"); exit 7'
        )

        $result = Invoke-GiteaProcess -FilePath $hostPath -ArgumentList $arguments -CaptureOutput

        $result.ExitCode | Should Be 7
        $result.Succeeded | Should Be $false
        $result.ErrorSummary | Should Be 'External process exited with code 7.'
        $result.StandardOutput | Should Match 'controlled output'
    }

    It 'does not return captured process streams by default' {
        $hostPath = (Get-Process -Id $PID).Path
        $arguments = @('-NoProfile', '-NonInteractive', '-Command', 'exit 0')

        $result = Invoke-GiteaProcess -FilePath $hostPath -ArgumentList $arguments

        $result.ExitCode | Should Be 0
        $result.Succeeded | Should Be $true
        ($result.PSObject.Properties.Name -contains 'StandardOutput') | Should Be $false
    }

    It 'terminates a process that exceeds its timeout' {
        $hostPath = (Get-Process -Id $PID).Path
        $arguments = @('-NoProfile', '-NonInteractive', '-Command', 'Start-Sleep -Seconds 10')
        $thrown = $false

        try {
            Invoke-GiteaProcess -FilePath $hostPath -ArgumentList $arguments -TimeoutSeconds 1
        }
        catch {
            $thrown = $_.Exception.Message -match 'timed out after 1 seconds'
        }

        $thrown | Should Be $true
    }
}
