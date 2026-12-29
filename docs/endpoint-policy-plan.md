# Endpoint policy plan

BrightKaka Tech: Intune and Defender endpoint lab
Status: **Applied.** Every policy below is live on the pilot device. Results are recorded in each section and in the [README](../README.md#results).

## How the pieces fit together

| Policy type | Question it answers | Where it lives in Intune |
|---|---|---|
| **Compliance policy** | "Is this device healthy enough to be trusted?" It only *checks* and reports. | Devices → Compliance |
| **Configuration and security policies** | "How should this device be set up?" They *change* settings on the device. | Devices → Configuration, and Endpoint security |
| **Update rings** | "When should this device install Windows updates?" | Devices → Windows → Update rings |
| **Apps** | "What software should this device have?" | Apps → Windows |

**Compliance and Conditional Access work together.** Compliance marks a device as compliant or not compliant. Conditional Access policy CA05 (Project 4) then blocks access from devices that are not compliant. Compliance on its own doesn't block anything.

**Avoid duplicate settings.** If two policies set the same setting differently, Intune shows a **Conflict** and may apply neither. In this lab, each setting has exactly one owner (see the "Source of truth" column below).

## Groups

| Group | Members | Used for |
|---|---|---|
| Intune-Pilot-Users | alice, bob | User-targeted policies, MDM enrolment scope |
| Intune-Pilot-Devices | Dynamic: Autopilot devices with group tag `BK-PILOT` (the lab VM) | Device-targeted policies, Autopilot profile |

## 1. Compliance policy: `CMP01 Windows baseline compliance`

Platform: Windows 10 and later. Assigned to: Intune-Pilot-Devices.

| Setting | Value | Why |
|---|---|---|
| Require BitLocker | Require | A lost laptop must not expose company data |
| Require Secure Boot | Require | Stops malicious code loading before Windows starts |
| Require code integrity | Require | Windows checks that system drivers and files are signed |
| Minimum OS version | 10.0.26100 (Windows 11 24H2) | Older builds stop receiving security updates |
| Require a password | Require | Basic access control. Windows Hello counts. |
| Firewall | Require | Blocks unwanted network connections |
| Trusted Platform Module (TPM) | Require | Needed for BitLocker and Windows Hello |
| Antivirus / Antispyware | Require | Confirms Microsoft Defender (or another registered antivirus) is running |
| Microsoft Defender Antimalware, real-time protection | Require | Malware protection must be switched on, not just installed |

**Actions for non-compliance:** mark the device non-compliant immediately, and email the user after 1 day (needs a notification message template).

**Tenant-wide setting** (Endpoint security → Device compliance → Compliance policy settings): set **"Mark devices with no compliance policy assigned as"** to **Not compliant**. Otherwise a device that receives no policy counts as compliant by default, which is a gap attackers can use. Validity period stays at 30 days.

**Result:** all 12 settings Compliant on BK-W11-60085. The BitLocker check only updated after a restart, because it is read from Device Health Attestation at boot.

## 2. BitLocker policy: `ENC01 BitLocker OS drive`

Endpoint security → Disk encryption → BitLocker. Assigned to: Intune-Pilot-Devices.
**Source of truth for all BitLocker settings** (the security baseline's BitLocker section is left as Not configured to avoid conflicts).

| Setting | Value | Why |
|---|---|---|
| Require device encryption | Enabled | Turns BitLocker on |
| Allow warning for other disk encryption | Disabled | Allows silent encryption, so users are not asked |
| Allow standard user encryption | Enabled | Works even when the user is not a local admin |
| Encryption method for OS drive | XTS-AES 256-bit | Strongest built-in option |
| Save BitLocker recovery information to Microsoft Entra ID | Enabled | IT can recover the drive if the user is locked out |
| Do not enable BitLocker until recovery information is stored | Enabled | Never encrypt a drive whose key could be lost |
| Recovery password rotation | Refresh on for Entra-joined devices | A recovery key that was shown to someone is replaced afterwards |
| Startup authentication | Require TPM. Startup key, PIN, and key and PIN: Do not allow | Silent encryption on a standard user device. A PIN would need user interaction at every boot. |
| Allow BitLocker without a compatible TPM | False | A drive without a TPM protector is not accepted |

**Result:** BitLocker on with XTS-AES 256, recovery key escrowed to Entra ID on 3 Dec 2026. It needed a fix first: Windows had already started its own encryption with XTS-AES 128 and no protector, and the policy does not re-encrypt a drive that is already encrypted. Platform script `FIX01` ([scripts/fixes](../scripts/fixes/Reset-BitLockerWaitingForActivation.ps1)) decrypts the drive only in that exact state, so ENC01 can start again. Its log is in [docs/evidence](evidence/fix01-reset-bitlocker-log.txt).

## 3. Security baseline: `BSL01 Windows security baseline`

Endpoint security → Security baselines → Security Baseline for Windows. Assigned to: Intune-Pilot-Devices.

A baseline is Microsoft's recommended set of several hundred security settings. **Do not accept it blindly.** Before assigning:

1. Read each category and note any setting that could break the lab (for example, remote access or local admin restrictions).
2. Remove anything another policy owns, so each setting has one owner.
3. Record every decision, and why, in the table below.

| Category | Setting | Microsoft default | Lab value | Reason |
|---|---|---|---|---|
| Defender | All attack surface reduction rules | Configured | Not configured | ASR01 owns them, so they can be audited before blocking |
| BitLocker | Deny write access to removable drives not protected by BitLocker | Configured | Kept | ENC01 only covers the OS drive, so there is no overlap. USB drives must be encrypted before data can be written to them. |
| Device Lock | Minimum length 14, history 24 | Configured | Kept | Strong local sign-in. Side effect: Alice had to create a new PIN at the next sign-in. |
| LAPS | Back up the local admin password to Entra ID only | Configured | Kept | Each device gets its own rotated admin password, readable only by authorised admins |
| Device Guard | Virtualization Based Security, Hypervisor Enforced Code Integrity | Configured | Kept | Correct for physical devices. Fails on the lab VM, see the result below. |
| Credential Guard | Enabled | Configured | Kept | Not applicable on the lab VM, which runs Windows 11 Pro. Credential Guard needs Enterprise. |

**Result:** 2 settings fail on the VM, both with error 65000: Enable Virtualization Based Security and Hypervisor Enforced Code Integrity. VBS itself runs in the VM after turning on nested virtualization on the host, but the baseline asks for DMA protection and a UEFI lock, which a Hyper-V guest cannot provide (Kernel DMA Protection: Off). The baseline was not weakened to make the VM pass. In production, VMs would be targeted with an assignment filter and a documented exception.

## 4. Update rings

Devices → Windows → Update rings for Windows 10 and later.

| Setting | `UPD01 Pilot ring` | `UPD02 Broad ring` |
|---|---|---|
| Quality update deferral | 0 days | 7 days |
| Feature update deferral | 0 days | 60 days |
| Deadline for quality updates | 2 days | 5 days |
| Deadline for feature updates | 2 days | 7 days |
| Grace period before forced restart | 1 day | 2 days |
| Microsoft product updates | Allow | Allow |
| Assigned to | Intune-Pilot-Devices | Not assigned in the lab (one VM only) |

**Why two rings?** A small pilot group gets updates first. If an update breaks something, it is caught before it reaches everyone. The broad ring is created to show the design, even though only one VM exists.

**Result:** both rings created with the values above. UPD01 is assigned to Intune-Pilot-Devices, UPD02 is unassigned. Both are in `intune-export/`.

## 5. Defender onboarding: `EDR01 Defender onboarding`

1. Microsoft Defender portal → Settings → Endpoints → Advanced features: turn on the **Microsoft Intune connection**.
2. Intune → Endpoint security → Endpoint detection and response → create a policy. Onboarding package: **Auto from connector**. Assigned to: Intune-Pilot-Devices.
3. Confirm the VM appears in the Defender portal's device inventory.

Also turned on in the Defender portal: **Tamper protection**, so Defender settings cannot be switched off on the device.

**Result:** EDR01 Succeeded. BK-W11-60085 appeared in the Defender device inventory about 90 minutes after the policy was created.

## 6. Attack surface reduction (ASR): `ASR01 ASR rules`

Endpoint security → Attack surface reduction → Attack Surface Reduction Rules.

ASR rules block behaviours that malware commonly uses, such as an Office document starting a script. **Every rule starts in Audit mode:** it logs what *would* have been blocked without blocking it. After reviewing the audit events, rules move to Block.

| Rule | Start | Final, after audit review |
|---|---|---|
| Block abuse of exploited vulnerable signed drivers | Audit | **Block** |
| Block credential stealing from the Windows local security authority subsystem (lsass.exe) | Audit | **Block** |
| Block persistence through WMI event subscription | Audit | **Block** |
| Block executable content from email client and webmail | Audit | **Block** |
| Block all Office applications from creating child processes | Audit | **Block** |
| Block Office applications from creating executable content | Audit | **Block** |
| Block Office applications from injecting code into other processes | Audit | **Block** |
| Block Win32 API calls from Office macros | Audit | **Block** |
| Block JavaScript or VBScript from launching downloaded executable content | Audit | **Block** |
| Block execution of potentially obfuscated scripts | Audit | **Block** |
| Block untrusted and unsigned processes that run from USB | Audit | **Block** |
| Use advanced protection against ransomware | Audit | **Block** |
| Block process creations originating from PSExec and WMI commands | Audit | **Block** |
| Block executable files from running unless they meet a prevalence, age, or trusted list criterion | Audit | **Audit** (noisy, not enough data on one VM) |
| Block Adobe Reader from creating child processes | Audit | **Block** |
| Block Office communication application from creating child processes | Audit | **Block** |
| Block use of copied or impersonated system tools | Audit | **Block** |
| Block rebooting machine in Safe Mode | Audit | **Block** |
| Block Webshell creation for Servers | Not configured | Not configured (servers only) |

18 rules in Audit from 22 Dec 2026. After the review on 26 Dec: 17 in Block, 1 in Audit. ASR01 Succeeded after both changes.

**ASR audit review record**, from Defender Advanced hunting (`DeviceEvents`, `ActionType startswith "Asr"`, 7 days):

| Rule | Audit events seen | Legitimate or suspicious? | Decision |
|---|---|---|---|
| Block credential stealing from lsass.exe | 3 (22, 24 and 25 Dec), all from `svchost.exe -k LocalSystem...` in `C:\Windows\System32` | Legitimate: a Windows service host, not a user tool | Block |
| All other rules | 0 | No hits | Block, except the prevalence rule (Audit) |

**Lab limitation:** a real company reviews audit data for weeks across many devices. This lab reviews 3 to 5 days on one VM, which is enough to show the method.

## 7. Remediations (detection and fix scripts)

See `scripts/remediations/`. Each pair has a **detection** script (exit code 1 = problem found) and a **remediation** script that fixes it.

| ID | Problem | Why it matters |
|---|---|---|
| R01 | Windows Update service disabled | A disabled update service means the device silently stops receiving security patches |
| R02 | Low disk space on C: | Full disks cause update failures, crashes and support tickets |
| R03 | Out-of-date Defender signatures | Antivirus with old signatures misses new threats |

**Licensing note:** Remediations require Windows Enterprise E3/E5 (included in Microsoft 365 E3/E5/F3, or Windows VDA). The tenant's Windows data licence confirmation is turned on in Tenant administration → Connectors and tokens → Windows data.

Each pair runs as SYSTEM, 64-bit, signature check off, every hour, assigned to Intune-Pilot-Devices.

**Result:** all three Active, 1 device without issues: the detection scripts ran and found the device healthy.

**Break test (R01):** platform script `BREAK01` ([scripts/tests](../scripts/tests/Break-WindowsUpdateService.ps1)) stopped and disabled the Windows Update service on 26 Dec at 21:22:41. System event 7040 shows Windows set it back to demand start at 21:26:25, before R01's next run, most likely through the Windows Update Medic Service. R01 stays as a backstop for failures Windows does not repair itself. BREAK01's assignment was removed after the test.

## 8. Win32 apps

APP01 7-Zip (MSI) and APP02 Notepad++ (EXE), both installed on the pilot device. See [docs/win32-apps.md](win32-apps.md).

## 9. Simulated incident

Microsoft's safe test (the EICAR test file, or the evaluation simulations in the Defender portal), run only on the isolated lab VM. The incident is investigated, classified as a test, resolved and written up as a one-page incident report.

**Result:** EICAR test on 22 Dec 2026, quarantined in seconds, case created about a minute later, closed as Benign Positive: Security testing. See [docs/incident-report.md](incident-report.md).

## 10. Access: `CA05 Require compliant Windows device`

Conditional Access, from Project 4. Targets the pilot user on Windows, all resources, grant: require a compliant device. Break-glass accounts excluded.

| Phase | Dates | Result |
|---|---|---|
| Report-only | 22 to 29 Dec 2026 | Compliant device: Report-only Success |
| On | From 29 Dec 2026 | Unmanaged Windows PC blocked (error 53000, CA05 Failure). Compliant VM allowed. |

## 11. Configuration export

[`scripts/Export-IntuneConfig.ps1`](../scripts/Export-IntuneConfig.ps1) exports every policy above to [`intune-export/`](../intune-export) as JSON, with assignments shown by group name. IDs, timestamps, the tenant ID and secret values are removed before anything is written. The final export holds 16 files.
