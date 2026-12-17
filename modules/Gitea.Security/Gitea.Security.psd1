@{
    RootModule = 'Gitea.Security.psm1'
    ModuleVersion = '0.1.0'
    GUID = '653397a9-616c-4c5f-9f7d-40ac4e8017b9'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Read-only security path preflight utilities.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Test-GiteaPrivateKeyLocation'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
