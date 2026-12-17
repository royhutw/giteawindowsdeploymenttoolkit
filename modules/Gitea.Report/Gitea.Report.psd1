@{
    RootModule = 'Gitea.Report.psm1'
    ModuleVersion = '0.1.0'
    GUID = 'b37456ce-3263-4f21-ae4c-c3d775e361c1'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Generates fixed-schema secret-conscious deployment reports.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'New-GiteaDeploymentReport'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
