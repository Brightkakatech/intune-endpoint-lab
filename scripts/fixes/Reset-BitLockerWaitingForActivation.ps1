<#
.SYNOPSIS
    Clears an unprotected BitLocker volume left by Windows automatic device
    encryption, so the Intune BitLocker policy can encrypt it again with the
    required method.

.DESCRIPTION
    Windows 11 can start encrypting the OS drive by itself during setup, before
    the company's BitLocker policy arrives. That leaves the drive "waiting for
    activation": encrypted with the default method (XTS-AES 128) and a clear key,
    with no TPM protector and no recovery key. The Intune policy then reports
    "Encryption method of OS volume is different than that set by policy" and
    cannot fix it, because it does not re-encrypt a drive that is already encrypted.

    This script decrypts the drive ONLY in that state:
      - protection is Off (no active protector), and
      - the encryption method is not the one the policy requires.
    A properly protected drive is never touched. After decryption, the Intune
    policy encrypts the drive again with XTS-AES 256, a TPM protector and a
    recovery key escrowed to Entra ID.

    Deployed as an Intune platform script, run as SYSTEM, 64-bit.
    Log: C:\ProgramData\BrightKaka\Logs\Reset-BitLockerWaitingForActivation.log
#>
[CmdletBinding()]
param(
    [string]$MountPoint = 'C:',
    [string]$RequiredMethod = 'XtsAes256'
)

$logDir = 'C:\ProgramData\BrightKaka\Logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$log = Join-Path $logDir 'Reset-BitLockerWaitingForActivation.log'

function Write-Log([string]$Message) {
    "$(Get-Date -Format 's') $Message" | Add-Content -Path $log
}

try {
    $volume = Get-BitLockerVolume -MountPoint $MountPoint -ErrorAction Stop
    Write-Log "Before: VolumeStatus=$($volume.VolumeStatus) ProtectionStatus=$($volume.ProtectionStatus) EncryptionMethod=$($volume.EncryptionMethod) Protectors=$(@($volume.KeyProtector).Count)"

    if ($volume.ProtectionStatus -eq 'On') {
        Write-Log 'Protection is On. The drive is properly protected, so nothing is changed.'
        exit 0
    }
    if ($volume.VolumeStatus -eq 'FullyDecrypted') {
        Write-Log 'The drive is not encrypted. The Intune policy will encrypt it, so nothing is changed.'
        exit 0
    }
    if ($volume.EncryptionMethod -eq $RequiredMethod) {
        Write-Log "Encryption method already $RequiredMethod. Nothing is changed."
        exit 0
    }

    Write-Log "Unprotected volume with $($volume.EncryptionMethod), policy requires $RequiredMethod. Starting decryption."
    Disable-BitLocker -MountPoint $MountPoint -ErrorAction Stop | Out-Null
    Write-Log 'Decryption started. The Intune BitLocker policy will encrypt the drive again on a later check-in.'
    exit 0
}
catch {
    Write-Log "Error: $($_.Exception.Message)"
    exit 1
}
