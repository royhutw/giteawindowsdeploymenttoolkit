@{
    RootModule = 'Gitea.Download.psm1'
    ModuleVersion = '0.1.0'
    GUID = '5e9f3239-614f-415b-bbb6-3f264abcfe89'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Validates an authoritative package lock manifest and acquires SHA-256 verified packages.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Import-GiteaPackageManifest'
        'Test-GiteaPackageManifest'
        'Test-GiteaPackageFile'
        'Get-GiteaPackage'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
