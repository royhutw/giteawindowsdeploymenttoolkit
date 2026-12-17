@{
    RootModule = 'Gitea.Backup.psm1'
    ModuleVersion = '0.1.0'
    GUID = '94B227AC-7DE3-4DFB-B3E8-776B5777A6F5'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Read-only Gitea backup target path preflight utilities.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Test-GiteaBackupTargetPaths'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
