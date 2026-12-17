@{
    RootModule = 'Gitea.Restore.psm1'
    ModuleVersion = '0.1.0'
    GUID = 'B29889DC-E55B-411D-B6A2-FBF90A735510'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Read-only Gitea restore target path preflight utilities.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Test-GiteaRestoreTargetPaths'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
