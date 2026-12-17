@{
    RootModule = 'Gitea.State.psm1'
    ModuleVersion = '0.1.0'
    GUID = '6890aa2c-fce7-4a2d-bff1-01f25b5bb83e'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Maintains integrity-checked deployment state and installation locks.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Get-GiteaConfigurationHash'
        'Get-GiteaInstallationState'
        'Set-GiteaInstallationState'
        'New-GiteaInstallationLock'
        'Test-GiteaInstallationLock'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
