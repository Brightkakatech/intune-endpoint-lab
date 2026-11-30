<#
.SYNOPSIS
    Creates the Windows 11 lab VM used for Autopilot testing in Hyper-V.

.DESCRIPTION
    Generation 2 VM with a virtual TPM and Secure Boot, fixed memory and no
    automatic checkpoints. Boots from the Windows 11 ISO for the first install.

    The host needs Hyper-V and virtualization-based security (VBS) running,
    because Hyper-V only gives a VM a virtual TPM when VBS is available. Check with:
      Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard
    VirtualizationBasedSecurityStatus must be 2.

.EXAMPLE
    .\New-LabVM.ps1 -IsoPath C:\Lab-ISOs\Win11_25H2_English_x64_v2.iso -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Name = 'BK-W11-AP01',
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path $_ })]
    [string]$IsoPath,
    [string]$Path = 'C:\Hyper-V',
    [string]$SwitchName = 'Default Switch',
    [int64]$MemoryBytes = 6GB,
    [int64]$DiskBytes = 80GB,
    [int]$ProcessorCount = 4
)

$ErrorActionPreference = 'Stop'

$vbs = Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard
if ($vbs.VirtualizationBasedSecurityStatus -ne 2) {
    throw 'Virtualization-based security is not running on this host, so Hyper-V cannot add a virtual TPM.'
}

if (Get-VM -Name $Name -ErrorAction SilentlyContinue) {
    Write-Warning "A VM named $Name already exists. Nothing changed."
    return
}

$vhdPath = Join-Path $Path "$Name\$Name.vhdx"

if ($PSCmdlet.ShouldProcess($Name, 'Create Generation 2 VM with virtual TPM')) {
    New-VM -Name $Name -Generation 2 -MemoryStartupBytes $MemoryBytes -Path $Path `
        -NewVHDPath $vhdPath -NewVHDSizeBytes $DiskBytes -SwitchName $SwitchName | Out-Null

    Set-VMMemory -VMName $Name -DynamicMemoryEnabled $false
    Set-VMProcessor -VMName $Name -Count $ProcessorCount
    Set-VMKeyProtector -VMName $Name -NewLocalKeyProtector
    Enable-VMTPM -VMName $Name
    Add-VMDvdDrive -VMName $Name -Path $IsoPath
    Set-VMFirmware -VMName $Name -FirstBootDevice (Get-VMDvdDrive -VMName $Name)
    Set-VM -Name $Name -AutomaticCheckpointsEnabled $false

    Get-VMFirmware -VMName $Name | Select-Object VMName, SecureBoot, SecureBootTemplate
    Get-VMSecurity -VMName $Name | Select-Object TpmEnabled
}
