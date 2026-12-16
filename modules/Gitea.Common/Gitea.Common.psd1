@{
    RootModule = 'Gitea.Common.psm1'
    ModuleVersion = '0.1.0'
    GUID = 'f902dd3e-566c-4c7e-9f42-8e58060d4f10'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Shared path, directory, and safe process execution utilities.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Resolve-GiteaPath'
        'Test-GiteaPathWithinRoot'
        'New-GiteaDirectory'
        'Invoke-GiteaProcess'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
