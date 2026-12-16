@{
    RootModule = 'Gitea.Config.psm1'
    ModuleVersion = '0.1.0'
    GUID = '23f887f4-ea8f-465b-8c3d-1a862b44c093'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Loads, validates, normalizes, and compares Toolkit PSD1 configuration.'
    PowerShellVersion = '5.1'
    RequiredModules = @()
    FunctionsToExport = @(
        'Import-GiteaConfiguration'
        'Test-GiteaConfiguration'
        'Compare-GiteaConfiguration'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
