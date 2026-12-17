@{
    RootModule = 'Gitea.WinSW.psm1'
    ModuleVersion = '0.1.0'
    GUID = '9dcd5b71-e177-421f-b45d-2ae2266384af'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Stages manifest-verified WinSW package binaries without invoking WinSW.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Install-GiteaWinSWBinary'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
