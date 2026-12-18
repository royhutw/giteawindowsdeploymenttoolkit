# Integration Tests

Pester integration tests intended for disposable Windows Server VMs only. Do not run service-changing integration tests against a production host.

## Preparing the disposable VM

The helper [New-DisposableGiteaTestVM.ps1](./New-DisposableGiteaTestVM.ps1) creates a Generation 1 Windows Server 2022 test VM using differencing disks based on the read-only parent VHDX files described below. It does not initialize, partition, or format either guest disk. The attached data disk must already contain the intended NTFS test volume; the script only inventories guest disks and volumes.

### Before running

1. Verify Hyper-V is installed and the host meets Microsoft's PowerShell Direct requirements. Run **Windows PowerShell 5.1 as Administrator** on the Hyper-V host.
2. Verify both parent files exist at:
   - `D:\Hyper-V\Virtual Hard Disks\ws22seen_c.vhdx`
   - `D:\Hyper-V\Virtual Hard Disks\disposablevm_d.vhdx`
3. Keep both parent VHDX files read-only, and ensure neither is attached to another VM while preparing this child VM. The script checks the read-only file attribute and refuses to proceed if either parent is attached.
4. Confirm the parent OS image's unattend setup creates/enables the local administrator account whose credentials you will enter. The helper prompts for credentials securely; it never stores a password in the script.
5. Networking is disconnected by default. If a switch is supplied, it must be a Hyper-V **Private** switch. This limits connectivity to VMs on that private switch; it does not isolate those VMs from each other.
6. If copying project files or packages, prepare sanitized staging directories first. Do not copy passwords, tokens, private keys, `.runner` files, production configuration, or an unreviewed Git history into the VM.

The project path and package path are optional. If omitted, no host files are copied. The data parent is already formatted, so the helper deliberately does not run `Initialize-Disk`, `New-Partition`, or `Format-Volume`.

You can inspect the parent files and available switches without changing anything:

```powershell
Get-Item 'D:\Hyper-V\Virtual Hard Disks\ws22seen_c.vhdx',
    'D:\Hyper-V\Virtual Hard Disks\disposablevm_d.vhdx' |
    Select-Object FullName, Attributes, Length

Get-VHD -Path 'D:\Hyper-V\Virtual Hard Disks\ws22seen_c.vhdx',
    'D:\Hyper-V\Virtual Hard Disks\disposablevm_d.vhdx' |
    Select-Object Path, VhdType, Size, FileSize

Get-VMSwitch | Select-Object Name, SwitchType
```

Both VHDX files should show the `ReadOnly` attribute. The script does not create a switch; omit `-PrivateSwitchName` for a disconnected VM.

### Open PowerShell

1. Open Start, search for **Windows PowerShell**, right-click it, and select **Run as administrator**.
2. Change to the repository directory:

   ```powershell
   Set-Location 'D:\source\repos\giteawindowsdeploymenttoolkit'
   ```

3. If your organization's execution policy permits it and the script is blocked, use only a process-scoped policy for this PowerShell window. Do not change LocalMachine or CurrentUser policy:

   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
   ```

   If a Group Policy controls execution policy, follow that policy rather than trying to bypass it.

### Dry run

```powershell
.\tests\Integration\New-DisposableGiteaTestVM.ps1 `
    -LocalProjectPath 'D:\Gitea-Test-Staging\Project' `
    -LocalPackagesPath 'D:\Gitea-Test-Staging\Packages' `
    -WhatIf
```

`-WhatIf` displays the planned operation and makes no VM, disk, guest, or file changes. The process-scoped execution policy lasts only for the current PowerShell window; follow your organization's policy if scripts are already signed/allowed.

### Create the VM

After checking the displayed plan, run the same command without `-WhatIf`. You can optionally add `-PrivateSwitchName 'YourPrivateSwitch'`; the helper rejects External and Internal switches. Leave it omitted if the VM does not need network access.

The helper will:

1. Check parent VHDX read-only attributes and ensure they are not attached to existing VMs.
2. Create unique OS and data differencing VHDX files under `D:\Hyper-V\Virtual Hard Disks\Temp\<VMName>`.
3. Create a Generation 1 VM with 2 vCPUs, 4 GB static memory, automatic checkpoints disabled, and ProductionOnly manual checkpoints.
4. Start the guest and wait up to 15 minutes for PowerShell Direct. It asks for the guest local administrator credential using `Get-Credential`.
5. Create `C:\TestWorkspace`, inspect disks/volumes without altering them, and copy any supplied staging-directory contents.
6. Request a normal guest shutdown (never force power off), wait for the VM to reach Off, then create `Pre-Install-Baseline`.

If PowerShell Direct times out, the VM and child disks are intentionally left for inspection. Open **Hyper-V Manager > select the VM > Connect**, complete any remaining first-boot/unattend prompts, and ensure Windows has finished booting. Then use PowerShell Direct manually:

```powershell
$VMName = 'Use-the-VM-name-reported-by-the-script'
$GuestCredential = Get-Credential -UserName 'Administrator'
$Session = New-PSSession -VMName $VMName -Credential $GuestCredential
Invoke-Command -Session $Session {
    Get-Disk | Select-Object Number, FriendlyName, PartitionStyle, OperationalStatus, IsReadOnly, Size
    Get-Volume | Select-Object DriveLetter, FileSystemLabel, FileSystem, HealthStatus, Size
}
Remove-PSSession -Session $Session
```

To finish preparing the already-created VM after it becomes ready, use the same session pattern to create `C:\TestWorkspace\Project` and `C:\TestWorkspace\Packages`, copy only sanitized staging directories with `Copy-Item -ToSession`, then remove the session. Shut the VM down cleanly with `Stop-VM -Name $VMName`, wait until `(Get-VM -Name $VMName).State` is `Off`, and create the baseline using `Checkpoint-VM -Name $VMName -SnapshotName 'Pre-Install-Baseline'`. Do not initialize or format the data disk.

The helper does not resume or overwrite a partially prepared VM. If you prefer to start over, inspect the existing VM and child disk paths first, remove only those confirmed disposable resources, then run the helper with a fresh VM name. Never delete either parent VHDX.

### Start, revert, and remove

- Start the prepared VM from Hyper-V Manager or with `Start-VM -Name '<VMName>'`.
- To return to the baseline, shut down the guest cleanly, inspect its checkpoints, then use Hyper-V Manager to apply `Pre-Install-Baseline`. Applying a checkpoint discards changes made after that checkpoint in the differencing disks.
- To discard the entire disposable VM, first confirm the exact VM name and its storage paths in Hyper-V Manager. Remove only that VM and its uniquely named `Temp\<VMName>` directory after detaching disks. Never delete either parent VHDX.

The script does not automatically delete partially created resources or remove VMs. Review the VM and paths before any manual cleanup.

### Microsoft references

- [Manage Windows VMs with PowerShell Direct](https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/powershell-direct)
- [New-VHD](https://learn.microsoft.com/en-us/powershell/module/hyper-v/new-vhd?view=windowsserver2022-ps)
- [Set-VM](https://learn.microsoft.com/en-us/powershell/module/hyper-v/set-vm?view=windowsserver2022-ps)
- [Stop-VM](https://learn.microsoft.com/en-us/powershell/module/hyper-v/stop-vm?view=windowsserver2022-ps)
- [Checkpoint-VM](https://learn.microsoft.com/en-us/powershell/module/hyper-v/checkpoint-vm?view=windowsserver2022-ps)
