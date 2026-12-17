@{
    RootModule = 'Gitea.Logging.psm1'
    ModuleVersion = '0.1.0'
    GUID = '1c279289-d8e2-4594-b01e-919e60d53054'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Writes structured, secret-conscious operational and audit events.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Write-GiteaLogEvent'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
