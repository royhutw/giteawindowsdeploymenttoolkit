@{
    RootModule = 'Gitea.Account.psm1'
    ModuleVersion = '0.1.0'
    GUID = '2e3bc735-ec6f-4bfc-a9de-2fcb7b43a561'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Idempotently provisions and audits local Gitea service groups and accounts.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'New-GiteaLocalServiceAccount'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
