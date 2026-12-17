@{
    RootModule = 'Gitea.Database.psm1'
    ModuleVersion = '0.1.0'
    GUID = '742d8c6a-6894-4717-90d5-556eeed51917'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Database path preflight utilities for Gitea deployments.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Test-GiteaSQLiteDatabasePath'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
