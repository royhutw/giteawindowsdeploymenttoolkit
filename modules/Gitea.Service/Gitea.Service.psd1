@{
    RootModule = 'Gitea.Service.psm1'
    ModuleVersion = '0.1.0'
    GUID = '5ac7eaf0-42ba-48cf-9c3e-01b56b08df17'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Read-only Windows service status inspection utilities.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Get-GiteaServiceStatus'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
