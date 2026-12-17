@{
    RootModule = 'Gitea.Firewall.psm1'
    ModuleVersion = '0.1.0'
    GUID = 'a85af3d9-f503-4ed8-b882-74566756d93f'
    Author = 'Gitea Windows Deployment Toolkit contributors'
    Description = 'Builds a validated, non-mutating Windows Firewall rule plan.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'New-GiteaFirewallRulePlan'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
