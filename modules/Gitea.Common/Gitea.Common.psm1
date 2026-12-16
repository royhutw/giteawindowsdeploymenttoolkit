Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:MaximumCapturedOutputCharacters = 1048576

function ConvertTo-GiteaArgumentString {
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]]$ArgumentList = @()
    )

    $quotedArguments = foreach ($argument in $ArgumentList) {
        if ($null -eq $argument) {
            throw 'Process arguments cannot contain null values.'
        }

        $builder = New-Object System.Text.StringBuilder
        [void]$builder.Append('"')
        $backslashCount = 0

        foreach ($character in $argument.ToCharArray()) {
            if ($character -eq '\') {
                $backslashCount++
                continue
            }

            if ($character -eq '"') {
                [void]$builder.Append(('\' * (($backslashCount * 2) + 1)))
                [void]$builder.Append('"')
                $backslashCount = 0
                continue
            }

            if ($backslashCount -gt 0) {
                [void]$builder.Append(('\' * $backslashCount))
                $backslashCount = 0
            }

            [void]$builder.Append($character)
        }

        if ($backslashCount -gt 0) {
            [void]$builder.Append(('\' * ($backslashCount * 2)))
        }

        [void]$builder.Append('"')
        $builder.ToString()
    }

    return [string]::Join(' ', [string[]]$quotedArguments)
}

function Resolve-GiteaPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    try {
        return [System.IO.Path]::GetFullPath($Path)
    }
    catch {
        throw "The path '$Path' could not be normalized."
    }
}

function Test-GiteaPathWithinRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Root
    )

    $resolvedPath = Resolve-GiteaPath -Path $Path
    $resolvedRoot = Resolve-GiteaPath -Path $Root
    $comparison = [System.StringComparison]::OrdinalIgnoreCase

    if ([string]::Equals($resolvedPath.TrimEnd('\', '/'), $resolvedRoot.TrimEnd('\', '/'), $comparison)) {
        return $true
    }

    $rootPrefix = $resolvedRoot.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    return $resolvedPath.StartsWith($rootPrefix, $comparison)
}

function New-GiteaDirectory {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $resolvedPath = Resolve-GiteaPath -Path $Path

    if (Test-Path -LiteralPath $resolvedPath) {
        if (-not (Test-Path -LiteralPath $resolvedPath -PathType Container)) {
            throw "A file already exists at the requested directory path '$resolvedPath'."
        }

        return [pscustomobject]@{
            Path = $resolvedPath
            Created = $false
            Planned = $false
        }
    }

    if (-not $PSCmdlet.ShouldProcess($resolvedPath, 'Create directory')) {
        return [pscustomobject]@{
            Path = $resolvedPath
            Created = $false
            Planned = $true
        }
    }

    try {
        [void](New-Item -ItemType Directory -Path $resolvedPath -Force -ErrorAction Stop)
    }
    catch {
        throw "Failed to create directory '$resolvedPath'."
    }

    return [pscustomobject]@{
        Path = $resolvedPath
        Created = $true
        Planned = $false
    }
}

function Invoke-GiteaProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$FilePath,

        [AllowEmptyCollection()]
        [string[]]$ArgumentList = @(),

        [string]$WorkingDirectory = (Get-Location).Path,

        [ValidateRange(1, 2147483)]
        [int]$TimeoutSeconds = 600,

        [switch]$CaptureOutput
    )

    $resolvedFilePath = Resolve-GiteaPath -Path $FilePath
    if (-not (Test-Path -LiteralPath $resolvedFilePath -PathType Leaf)) {
        throw "Executable not found: '$resolvedFilePath'."
    }

    $resolvedWorkingDirectory = Resolve-GiteaPath -Path $WorkingDirectory
    if (-not (Test-Path -LiteralPath $resolvedWorkingDirectory -PathType Container)) {
        throw "Working directory not found: '$resolvedWorkingDirectory'."
    }

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $resolvedFilePath
    $startInfo.Arguments = ConvertTo-GiteaArgumentString -ArgumentList $ArgumentList
    $startInfo.WorkingDirectory = $resolvedWorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo

    try {
        if (-not $process.Start()) {
            throw "The process could not be started: '$resolvedFilePath'."
        }

        $standardOutputTask = $process.StandardOutput.ReadToEndAsync()
        $standardErrorTask = $process.StandardError.ReadToEndAsync()

        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            try {
                $process.Kill()
            }
            catch [System.InvalidOperationException] {
            }

            $process.WaitForExit()
            $standardOutputTask.Wait()
            $standardErrorTask.Wait()
            throw "Process timed out after $TimeoutSeconds seconds: '$resolvedFilePath'."
        }

        $process.WaitForExit()
        $exitCode = $process.ExitCode
        $standardOutputText = $standardOutputTask.Result
        $standardErrorText = $standardErrorTask.Result
    }
    finally {
        $process.Dispose()
    }

    $result = [ordered]@{
        FilePath = $resolvedFilePath
        ExitCode = $exitCode
        Succeeded = ($exitCode -eq 0)
        ErrorSummary = if ($exitCode -eq 0) { $null } else { "External process exited with code $exitCode." }
    }

    if ($CaptureOutput) {
        $result.OutputTruncated = ($standardOutputText.Length -gt $script:MaximumCapturedOutputCharacters)
        $result.ErrorTruncated = ($standardErrorText.Length -gt $script:MaximumCapturedOutputCharacters)
        $result.StandardOutput = $standardOutputText.Substring(
            0,
            [Math]::Min($standardOutputText.Length, $script:MaximumCapturedOutputCharacters)
        )
        $result.StandardError = $standardErrorText.Substring(
            0,
            [Math]::Min($standardErrorText.Length, $script:MaximumCapturedOutputCharacters)
        )
    }

    return [pscustomobject]$result
}

Export-ModuleMember -Function @(
    'Resolve-GiteaPath'
    'Test-GiteaPathWithinRoot'
    'New-GiteaDirectory'
    'Invoke-GiteaProcess'
)
