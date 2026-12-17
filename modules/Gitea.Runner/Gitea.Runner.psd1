@{
    RootModule = 'Gitea.Runner.psm1'
    ModuleVersion = '0.1.0'
    GUID = 'E8B5601D-07F0-4EC9-91DC-2C42EF645B2A'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Read-only Gitea Runner target path preflight utilities.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Test-GiteaRunnerTargetPaths'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
