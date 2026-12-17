@{
    RootModule = 'Gitea.Server.psm1'
    ModuleVersion = '0.1.0'
    GUID = 'd40a629f-7bd2-4c64-999c-b2b705b02ccc'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Read-only Gitea server target path preflight utilities.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Test-GiteaServerTargetPaths'
        'Test-GiteaServerTcpPort'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
