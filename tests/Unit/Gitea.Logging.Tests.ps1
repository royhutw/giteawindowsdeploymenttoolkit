$modulePath = Join-Path $PSScriptRoot '..\..\modules\Gitea.Logging\Gitea.Logging.psd1'
Import-Module -Name $modulePath -Force

function New-TestLogEventParameters {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    return @{
        Path = $Path
        Severity = 'INFO'
        OperationId = [guid]'5b97ff3a-838f-48af-a812-0c1a93284174'
        InstallationId = 'GITEA-TEST-01'
        Module = 'Gitea.Logging'
        EventType = 'Audit'
        Action = 'InstallationStarted'
        TargetResource = 'Installation'
        Result = 'Started'
    }
}

Describe 'Write-GiteaLogEvent' {
    It 'writes one structured UTF-8 JSON Lines event with the required fields' {
        $path = Join-Path $TestDrive 'events.jsonl'
        $parameters = New-TestLogEventParameters -Path $path

        $result = Write-GiteaLogEvent @parameters
        $line = Get-Content -LiteralPath $path -Raw
        $entry = $line.Trim() | ConvertFrom-Json

        $result.Written | Should Be $true
        $entry.Severity | Should Be 'INFO'
        $entry.OperationId | Should Be '5b97ff3a-838f-48af-a812-0c1a93284174'
        $entry.InstallationId | Should Be 'GITEA-TEST-01'
        $entry.Module | Should Be 'Gitea.Logging'
        $entry.EventType | Should Be 'Audit'
        $entry.Action | Should Be 'InstallationStarted'
        $entry.TargetResource | Should Be 'Installation'
        $entry.Result | Should Be 'Started'
        $entry.ErrorCode | Should Be $null
        $entry.ErrorSummary | Should Be $null
        $line | Should Match '"TimestampUtc":"[^"]+Z"'
    }

    It 'accepts account provisioning audit actions' {
        $path = Join-Path $TestDrive 'account-events.jsonl'
        $parameters = New-TestLogEventParameters -Path $path
        $parameters.Action = 'ServiceGroupCreated'
        $parameters.TargetResource = 'Group'
        $parameters.Result = 'Completed'

        $result = Write-GiteaLogEvent @parameters
        $entry = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json

        $result.Written | Should Be $true
        $entry.Action | Should Be 'ServiceGroupCreated'
        $entry.TargetResource | Should Be 'Group'
        $entry.Result | Should Be 'Completed'
    }

    It 'uses a fixed safe summary for a failed event and appends without replacing earlier events' {
        $path = Join-Path $TestDrive 'append.jsonl'
        $parameters = New-TestLogEventParameters -Path $path
        Write-GiteaLogEvent @parameters | Out-Null

        $parameters.Severity = 'ERROR'
        $parameters.Action = 'InstallationFailed'
        $parameters.Result = 'Failed'
        $parameters.ErrorCode = 'EXTERNAL_PROCESS_FAILED'
        Write-GiteaLogEvent @parameters | Out-Null

        $lines = @(Get-Content -LiteralPath $path)
        $failure = $lines[1] | ConvertFrom-Json

        $lines.Count | Should Be 2
        $failure.ErrorCode | Should Be 'EXTERNAL_PROCESS_FAILED'
        $failure.ErrorSummary | Should Be 'An external process failed.'
    }

    It 'rejects unapproved values without echoing them or writing them to the log' {
        $path = Join-Path $TestDrive 'rejected.jsonl'
        $parameters = New-TestLogEventParameters -Path $path
        $parameters.InstallationId = 'not-a-real-token'
        $failureMessage = $null

        try {
            Write-GiteaLogEvent @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The installation ID is invalid or may contain sensitive data.'
        $failureMessage | Should Not Match 'not-a-real-token'
        (Test-Path -LiteralPath $path) | Should Be $false
    }

    It 'rejects arbitrary error text and requires an approved error code for failures' {
        $path = Join-Path $TestDrive 'invalid-error.jsonl'
        $parameters = New-TestLogEventParameters -Path $path
        $parameters.Result = 'Failed'
        $parameters.ErrorCode = 'arbitrary exception content'
        $failureMessage = $null

        try {
            Write-GiteaLogEvent @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'Invalid error code.'
        $failureMessage | Should Not Match 'arbitrary exception content'
        (Test-Path -LiteralPath $path) | Should Be $false
    }

    It 'reports an unusable destination without exposing its path' {
        $path = Join-Path $TestDrive 'missing-directory\events.jsonl'
        $parameters = New-TestLogEventParameters -Path $path
        $failureMessage = $null

        try {
            Write-GiteaLogEvent @parameters
        }
        catch {
            $failureMessage = $_.Exception.Message
        }

        $failureMessage | Should Be 'The log directory must already exist.'
        $failureMessage | Should Not Match 'missing-directory'
    }

    It 'honors WhatIf without creating or changing the log file' {
        $path = Join-Path $TestDrive 'whatif.jsonl'
        $parameters = New-TestLogEventParameters -Path $path

        $result = Write-GiteaLogEvent @parameters -WhatIf

        $result.Written | Should Be $false
        $result.Planned | Should Be $true
        (Test-Path -LiteralPath $path) | Should Be $false
    }
}

Remove-Module Gitea.Logging
