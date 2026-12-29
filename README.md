# Intune and Defender Endpoint Lab

> **Status: complete.** All six stages are built and tested, Conditional Access CA05 is enforced, and the Intune configuration is exported to this repository as code.

## Summary

BrightKaka Tech is a fictional company used for my labs. This project manages and secures its Windows devices entirely from the cloud with Microsoft Intune and Microsoft Defender:

- **Autopilot** sets up a new device automatically when a user signs in
- **Compliance, BitLocker, a security baseline and update rings** keep the device healthy and protected
- **Win32 apps** are packaged and deployed without touching the device
- **Detection and fix scripts** find and repair common problems
- **Defender** onboarding, **attack surface reduction** rules (audited before blocking), and a **simulated threat** worked as a real incident

It builds on my [Zero Trust identity lab](https://github.com/Brightkakatech/zero-trust-identity-lab): Conditional Access policy CA05 only allows devices that this project marks as compliant.

## Architecture

![Architecture diagram](docs/diagrams/architecture.png)

## What you need

| Item | Detail |
|---|---|
| Licences | Intune, Entra ID P1, Microsoft Defender for Endpoint and Windows Enterprise rights (for Remediations), used through trial licences |
| Lab device | Windows 11 Pro VM on Hyper-V (Generation 2, virtual TPM, Secure Boot), built with [scripts/New-LabVM.ps1](scripts/New-LabVM.ps1) |
| Hyper-V host | Windows 10 or 11 Pro with virtualization-based security running. Hyper-V only gives a VM a virtual TPM when the host has it, and it needs Secure Boot on the host. |
| Tools | Microsoft Win32 Content Prep Tool, PowerShell 7, Microsoft Graph PowerShell SDK |
| Cost | Free (trial licences; Windows 11 runs unactivated in the lab) |

## Policy design

The full plan, with every setting and the reason for it, is in [docs/endpoint-policy-plan.md](docs/endpoint-policy-plan.md).

| Area | Policy |
|---|---|
| Compliance | CMP01 Windows baseline compliance |
| Encryption | ENC01 BitLocker OS drive, with FIX01 for drives Windows had already started encrypting |
| Security baseline | BSL01 Windows security baseline |
| Updates | UPD01 Pilot ring, UPD02 Broad ring |
| Defender | EDR01 Defender onboarding, ASR01 ASR rules |
| Scripts | R01 Windows Update service, R02 Low disk space, R03 Defender signatures |
| Apps | APP01 7-Zip (MSI), APP02 Notepad++ (EXE) |
| Access | CA05 Require compliant Windows device (Conditional Access) |

Every policy is assigned to the pilot group first, the same approach as the Conditional Access rings in Project 4.

## How it was built

### Stage 1: Autopilot enrolment

**Goal:** a new device sets itself up as a company device when the user signs in, with no manual install and no personal account.

![Autopilot enrolment: organisation sign-in, MFA, device setup, PIN, desktop](docs/demos/05-autopilot-enrolment.gif)

1. **Pilot groups.** `Intune-Pilot-Users` (assigned: Alice and Bob) and `Intune-Pilot-Devices` (dynamic: every Autopilot device registered with the group tag `BK-PILOT`, rule `(device.devicePhysicalIds -any (_ -eq "[OrderID]:BK-PILOT"))`).

   ![Dynamic device group rule](docs/screenshots/05-02-intune-pilot-devices-rule.png)

2. **Automatic enrolment** scoped to `Intune-Pilot-Users` only: the same pilot first approach as the Conditional Access rings in Project 4.

   ![Automatic enrolment scoped to the pilot group](docs/screenshots/05-03-auto-enrolment-pilot-scope.png)

3. **Deployment profile:** user-driven, Microsoft Entra joined, licence and privacy screens hidden, the user is a **standard user** (not a local admin), and devices are named `BK-W11-%RAND:5%`. Assigned to `Intune-Pilot-Devices`.

   ![Autopilot deployment profile](docs/screenshots/05-04-autopilot-profile.png)

4. **The VM:** Hyper-V Generation 2 with a virtual TPM and Secure Boot, with a checkpoint taken at the first setup screen so the device can always go back to "new out of the box".

5. **Hardware ID import.** At the setup screen, Shift + F10 opens a command prompt. The VM saved its hardware ID to a CSV with the group tag:

   ```powershell
   Install-Script -Name Get-WindowsAutopilotInfo -Force
   Get-WindowsAutopilotInfo -OutputFile C:\HWID\BK-W11-AP01.csv -GroupTag "BK-PILOT"
   ```

   I imported the CSV in Intune (Devices, Windows, Enrollment, Windows Autopilot devices, Import). The device joined `Intune-Pilot-Devices` on its own because of the tag, and the profile was assigned. The CSV itself is not in the repo, because a hardware hash identifies a real device.

   ![Device imported with the BK-PILOT group tag](docs/screenshots/05-05-autopilot-device-imported.png)

6. **Result:** Alice signed in with MFA (Conditional Access CA01 from Project 4), the device set itself up, she created a Windows Hello PIN, and the device appeared in Intune as `BK-W11-60085`, corporate owned, with Alice as primary user.

   ![The enrolled device in Intune](docs/screenshots/05-10-device-in-intune.png)

### Stage 2: Compliance

**Goal:** Intune decides whether a device is healthy enough to be trusted, and a device nobody has configured is not trusted by default.

1. **Close the default gap.** A device with no compliance policy counts as compliant unless the tenant setting is changed. I changed "Mark devices with no compliance policy assigned as" to **Not compliant**.

   | Before | After |
   |---|---|
   | ![Default: compliant](docs/screenshots/05-11a-compliance-default-before.png) | ![Changed: not compliant](docs/screenshots/05-11b-compliance-default-after.png) |

2. **CMP01 Windows baseline compliance:** BitLocker, Secure Boot, code integrity, minimum OS 10.0.26100, a password, firewall, TPM, antivirus, antispyware and Defender real-time protection. A failing device is marked non-compliant immediately and the user is emailed after 1 day.

   ![CMP01 settings](docs/screenshots/05-12-cmp01-compliance-policy.png)

3. **Result:** all 12 checks Compliant on BK-W11-60085, once BitLocker was fixed in stage 3.

   ![CMP01 all compliant](docs/screenshots/05-22-cmp01-all-compliant.png)

### Stage 3: BitLocker and the security baseline

**Goal:** the drive is encrypted silently with a strong method, the recovery key is stored in Entra ID, and Microsoft's security baseline is applied after review, not blindly.

1. **ENC01 BitLocker OS drive:** XTS-AES 256, TPM only (no PIN, so a standard user is never asked anything), silent encryption, recovery key saved to Entra ID before encryption starts, and recovery password rotation.

   ![ENC01 settings](docs/screenshots/05-15-enc01-bitlocker-policy.png)

2. **The policy succeeded, but the drive was not protected.** Windows had already started its own encryption during setup, with XTS-AES 128 and no protector, so the drive sat at "BitLocker waiting for activation". The encryption report said why: the method differed from the policy and the TPM was not used.

   | On the device | In the encryption report |
   |---|---|
   | ![Waiting for activation](docs/screenshots/05-14-vm-bitlocker-waiting-for-activation.png) | ![Status details](docs/screenshots/05-17-encryption-report-status-details.png) |

3. **FIX01, a targeted platform script.** Intune does not re-encrypt a drive that is already encrypted, so I wrote [Reset-BitLockerWaitingForActivation.ps1](scripts/fixes/Reset-BitLockerWaitingForActivation.ps1). It runs as SYSTEM and decrypts the drive **only** when protection is off and the method is wrong. A properly protected drive is never touched.

   ![FIX01 platform script](docs/screenshots/05-18-fix01-platform-script.png)

   The script's own log shows both cases: the first run decrypted the drive, and a later run on the fixed drive changed nothing ([full log](docs/evidence/fix01-reset-bitlocker-log.txt)):

   ```
   Before: VolumeStatus=FullyEncrypted ProtectionStatus=Off EncryptionMethod=XtsAes128 Protectors=0
   Unprotected volume with XtsAes128, policy requires XtsAes256. Starting decryption.
   ...
   Before: VolumeStatus=FullyEncrypted ProtectionStatus=On EncryptionMethod=XtsAes256 Protectors=2
   Protection is On. The drive is properly protected, so nothing is changed.
   ```

4. **Result:** after decryption and one more blocker (see "What broke"), ENC01 encrypted the drive with XTS-AES 256 and a TPM protector, and the recovery key appeared in Entra ID.

   | On the device | Recovery key in Entra ID |
   |---|---|
   | ![BitLocker on](docs/screenshots/05-20-vm-bitlocker-on.png) | ![Recovery key escrowed](docs/screenshots/05-21-recovery-key-escrowed.png) |

   ![Encryption status: success](docs/screenshots/05-24-encryption-status-success.png)

5. **BSL01 Windows security baseline.** Before assigning it, I removed the attack surface reduction rules (ASR01 owns them) and recorded every other decision in the [policy plan](docs/endpoint-policy-plan.md#3-security-baseline-bsl01-windows-security-baseline). The baseline's 14 character minimum forced Alice to create a new PIN at her next sign-in, which is the kind of user impact worth knowing about before a wider rollout.

   ![BSL01 Defender section](docs/screenshots/05-25-bsl01-security-baseline.png)

6. **Result:** the device view of all 356 settings shows two errors, both on the VM's hardware security features. They are explained in "Known limitations".

   ![BSL01 errors on the VM](docs/screenshots/05-41-bsl01-system-errors.png)

### Stage 4: Defender for Endpoint

**Goal:** the device reports to Defender, risky behaviour is audited before it is blocked, and a threat on the device turns into a case that is investigated and closed.

1. **Connect Defender and Intune.** In the Defender portal I turned on the Microsoft Intune connection and tamper protection, then turned on the Windows connector in Intune.

2. **EDR01 Defender onboarding:** the onboarding package comes straight from the connector, assigned to `Intune-Pilot-Devices`. The device appeared in the Defender inventory without touching it.

   ![Device onboarded in Defender](docs/screenshots/05-30-defender-device-onboarded.png)

3. **ASR01 attack surface reduction rules:** 18 rules in **Audit** first, so they log what they would block without breaking anything.

   ![ASR01 rules in Audit](docs/screenshots/05-29-asr01-audit-review.png)

4. **Audit review, then Block.** After several days I queried the audit events in Defender Advanced hunting:

   ```kusto
   DeviceEvents
   | where Timestamp > ago(7d)
   | where ActionType startswith "Asr"
   | summarize Events = count(), Files = make_set(FileName, 10), LastSeen = max(Timestamp) by ActionType
   | order by Events desc
   ```

   Only one rule fired: the LSASS credential theft rule, 3 events on 22, 24 and 25 Dec. All three came from `svchost.exe -k LocalSystem...` in `C:\Windows\System32`, a Windows service host, not a user tool. I judged them legitimate. No other rule logged anything.

   | Audit summary | LSASS events in detail |
   |---|---|
   | ![ASR audit summary](docs/screenshots/05-47-asr-audit-summary.png) | ![LSASS detail](docs/screenshots/05-48-asr-lsass-detail.png) |

   **Decision:** 17 rules to **Block**. The prevalence, age or trusted list rule stays in **Audit**, because it is known to be noisy and one VM is not enough data to trust it. The Webshell rule stays Not configured, because it is for servers. ASR01 reported Succeeded again after the change.

   ![ASR01 Block review](docs/screenshots/05-49-asr-block-review.png)

5. **Simulated threat.** I saved the EICAR test file on the device as Alice. Defender quarantined it within seconds and a case appeared in the portal about a minute later. I triaged it and closed it as **Benign Positive: Security testing** with a written reason. The full write-up is in [docs/incident-report.md](docs/incident-report.md).

   | Case in the portal | Closed with a reason |
   |---|---|
   | ![Defender case](docs/screenshots/05-32-defender-incident.png) | ![Case closed](docs/screenshots/05-35-incident-closed.png) |

### Stage 5: Apps, updates, remediations and access

1. **Win32 apps.** 7-Zip (MSI, detected by product code) and Notepad++ (EXE, detected by its program file) were packaged with the Win32 Content Prep Tool, with installer signatures and hashes recorded first. Both installed silently as Required apps. Details in [docs/win32-apps.md](docs/win32-apps.md).

   ![APP01 installed](docs/screenshots/05-39-app01-installed.png)

2. **Remediations R01 to R03.** Each pair has a detection script and a fix script, running every hour as SYSTEM. On the healthy pilot device all three report "without issues".

   ![Remediations active](docs/screenshots/05-38-remediations-active.png)

3. **Break test for R01.** A healthy device only proves the detection script runs. To prove the fix, I wrote [Break-WindowsUpdateService.ps1](scripts/tests/Break-WindowsUpdateService.ps1) and deployed it once as platform script **BREAK01**. It stops the Windows Update service, sets it to Disabled and logs both states.

   | BREAK01 assigned | BREAK01 succeeded |
   |---|---|
   | ![BREAK01 review](docs/screenshots/05-45-break01-review.png) | ![BREAK01 succeeded](docs/screenshots/05-50-break01-succeeded.png) |

   The log on the device shows the break worked:

   ```
   2026-12-26T21:22:40 Before: Status=Running StartType=Manual
   2026-12-26T21:22:41 After: Status=Stopped StartType=Disabled. Waiting for R01.
   ```

   ![BREAK01 log on the VM](docs/screenshots/05-46-break01-log-on-vm.png)

   **Windows repaired it before R01 could.** System event 7040 shows the service set to disabled at 21:22:41 and back to demand start at **21:26:25**, 3 minutes 44 seconds later. R01 had not run in between, so this was Windows itself, most likely the Windows Update Medic Service, which exists to undo exactly this kind of change.

   ![Event 7040: disabled, then restored](docs/screenshots/05-51-wuauserv-self-healed.png)

   R01 stays assigned as a backstop for the cases Windows does not repair on its own. BREAK01's assignment was removed after the test, and the script is kept in `scripts/tests/` so the test can be repeated.

4. **Update rings.** UPD01 Pilot ring (no deferral, 2 day deadlines) is assigned to `Intune-Pilot-Devices`. UPD02 Broad ring (7 day quality and 60 day feature deferral) is built but not assigned, because the lab has one device. Settings are in the [policy plan](docs/endpoint-policy-plan.md#4-update-rings).

   | UPD01 Pilot ring | UPD02 Broad ring |
   |---|---|
   | ![UPD01](docs/screenshots/05-43-upd01-pilot-ring-review.png) | ![UPD02](docs/screenshots/05-44-upd02-broad-ring-review.png) |

5. **CA05 Require compliant Windows device**, in **report-only** first. It targets the pilot user on Windows, for all resources, and excludes the break-glass accounts. Alice's first sign-in to Office from the compliant device shows "Report-only: Success": the policy would have let her in.

   ![CA05 report-only result](docs/screenshots/05-28-ca05-report-only-success.png)

6. **CA05 enforced.** After a week in report-only with no unexpected results, I switched CA05 **On**.

   ![CA05 On](docs/screenshots/05-52-ca05-on.png)

   Then the real test. Alice signed in from a Windows PC that is not enrolled in Intune, in a private browser window: **blocked**, error 53000, device state Unregistered. The sign-in log shows why: CA01 (MFA) passed, CA05 failed on RequireCompliantDevice. On the enrolled, compliant VM she went straight in.

   | Unmanaged PC: blocked | Sign-in log |
   |---|---|
   | ![Blocked with error 53000](docs/screenshots/05-53-t7-unmanaged-blocked.png) | ![CA05 Failure](docs/screenshots/05-54-t7-signin-log.png) |

   ![Compliant VM: allowed](docs/screenshots/05-55-t7-compliant-allowed.png)

### Stage 6: Configuration as code

**Goal:** every policy can be reviewed, compared and rebuilt from Git, not only from the portal.

[scripts/Export-IntuneConfig.ps1](scripts/Export-IntuneConfig.ps1) reads the tenant through Microsoft Graph with read-only scopes and writes one JSON file per policy into [intune-export/](intune-export): compliance, configuration and security policies, update rings, platform scripts, remediations with their scripts, Win32 apps, the Autopilot profile and the notification template, each with its assignments.

Before writing, it cleans every file so it is safe to publish:

* IDs, timestamps and version numbers are removed, so a re-export only shows real changes
* group IDs are replaced with group names, so assignments are readable
* the tenant ID is replaced with a placeholder
* secret values and the Defender onboarding blob are replaced with `[REDACTED]`
* Microsoft's built-in sample scripts are skipped

```powershell
./scripts/Export-IntuneConfig.ps1 -OutputPath ./intune-export
```

The final export holds 16 files, one for each policy, script, app and profile in this lab.

## Results

| Test | Expected | Result |
|---|---|---|
| New device set up by Autopilot | Entra joined, enrolled, user is not local admin | Pass |
| Device with no policy | Not compliant | Pass (tenant default changed) |
| CMP01 on the pilot device | Compliant | Pass, 12 of 12 |
| BitLocker | XTS-AES 256, TPM protector, key in Entra ID | Pass, after FIX01 |
| FIX01 on a protected drive | Changes nothing | Pass (second log entry) |
| BSL01 | Applied after review | Applied, 2 settings fail on the VM (known limitation) |
| EDR01 | Device in Defender inventory | Pass |
| ASR01 audit review | Events reviewed before Block | Pass, 3 LSASS events, all from svchost |
| ASR01 | 17 rules in Block, 1 in Audit | Pass, Succeeded after the change |
| EICAR test | Quarantined, case created, case closed | Pass, case in about a minute |
| APP01 and APP02 | Installed silently | Pass |
| R01 to R03 | Run hourly, report healthy device | Pass |
| Break test (BREAK01) | Update service disabled, then repaired | Disabled as planned. Windows repaired it in 3 min 44 s, before R01 ran |
| UPD01 | Pilot ring on the pilot device | Pass |
| CA05 report-only | Compliant device would be allowed | Pass |
| CA05 enforced, unmanaged PC | Blocked | Pass, error 53000 |
| CA05 enforced, compliant VM | Allowed | Pass |
| Configuration export | Every policy in Git, no secrets | Pass, 16 files |

## What broke and what I learned

- **The first host could not give a VM a TPM.** Hyper-V on Windows 10 needs virtualization-based security on the host, which needs Secure Boot, and that laptop's firmware does not offer it. I moved the VM to a desktop that does, instead of skipping the TPM and losing BitLocker and compliance.
- **The online hardware ID upload registered my admin account on the device.** The sign-in used during setup added the account to Windows (`WorkplaceJoined : YES`), which would have confused Autopilot. I rolled back to the clean checkpoint, deleted the stray device from Entra, and switched to the CSV import that hardware suppliers and IT teams use for bulk registration.
- **A device with no compliance policy counts as compliant.** That is the tenant default. Left alone, an unconfigured laptop would pass CA05. I changed it to Not compliant before creating CMP01.
- **Windows encrypted the drive before the policy arrived.** Automatic device encryption left the drive half done, with the wrong method and no protector, and the BitLocker policy reported success while the drive stayed unprotected. The encryption report's status details showed the real cause. FIX01 fixes only that exact state, so it is safe to leave assigned.
- **A mounted ISO stopped BitLocker from starting.** After FIX01 decrypted the drive, encryption still did not begin. The Windows install ISO was still attached to the VM's DVD drive, and BitLocker will not start while bootable media is present. Removing it was enough.
- **Compliance looked wrong until a restart.** CMP01 kept showing BitLocker as not compliant after the drive was encrypted. That check comes from Device Health Attestation, which is only measured at boot. One restart and a sync fixed it.
- **The break test was undone by Windows.** I disabled the Windows Update service to watch R01 fix it, and Windows restored it within four minutes on its own. That is good news for the device and a lesson for testing: a remediation has to be tested against a failure that the operating system does not already repair. I documented the result instead of fighting Windows' own protection.
- **The baseline changed the user's sign-in.** BSL01's 14 character minimum made Alice's old PIN invalid, so she had to create a new one at her next sign-in. In a real rollout, users would be told before the baseline reaches them.

## Known limitations

- **BSL01 on a VM:** 2 settings fail with error 65000, Enable Virtualization Based Security and Hypervisor Enforced Code Integrity. VBS runs in the VM after turning on nested virtualization, but the baseline asks for DMA protection and a UEFI lock, which a Hyper-V guest cannot provide (Kernel DMA Protection: Off). On physical hardware these apply. In production, VMs would get an assignment filter and a documented exception rather than a weaker baseline for every device. Credential Guard is not applicable, because the VM runs Windows 11 Pro.
- **One device:** policies are tested on a single VM. The broad update ring is designed but not assigned.
- **Short ASR review:** a few days of audit data on one device, enough to show the method.
- **R01's fix not seen in action:** the break test showed Windows repairs a disabled update service on its own before R01's next run. R01's fix script would need a failure Windows leaves alone to show its own result.

## Teardown

1. In Conditional Access, set CA05 to Off, so nobody is locked out when the device goes.
2. In Intune, retire and delete BK-W11-60085, then delete its Autopilot registration.
3. Remove the assignments from every policy, app and script, then delete them. The JSON in `intune-export/` keeps a record of each one.
4. In Defender, offboard the device, or let it age out of the inventory once it stops reporting.
5. Delete the Hyper-V VM and its virtual disk on the host.

## Repository layout

```
README.md
docs/
  endpoint-policy-plan.md   every setting and the reason for it
  win32-apps.md             packaging details and results for each app
  incident-report.md        the simulated Defender incident
  evidence/                 logs from scripts that ran on the device
  diagrams/                 architecture diagram
  demos/                    recordings of each stage
  screenshots/              evidence for each stage
scripts/
  New-LabVM.ps1             builds the Hyper-V lab VM with a virtual TPM
  Export-IntuneConfig.ps1   exports every policy to intune-export/ (read only, sanitised)
  fixes/                    one-off fixes deployed as platform scripts
  remediations/             detection and fix script pairs
  tests/                    break scripts used to test the remediations
intune-export/              exported Intune configuration, one JSON file per policy
```

## Author

Bright Amalahu, Systems Administrator
[LinkedIn](https://www.linkedin.com/in/bright-amalahu/) · [Medium](https://medium.com/@brightkakatech) · [GitHub](https://github.com/Brightkakatech)
