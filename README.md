# Intune and Defender Endpoint Lab

> **Status: in progress.** Stage 1, Autopilot enrolment, is complete. This README is filled in as each stage is built.

## Summary

BrightKaka Tech is a fictional company used for my labs. This project manages and secures its Windows devices entirely from the cloud with Microsoft Intune and Microsoft Defender:

- **Autopilot** sets up a new device automatically when a user signs in
- **Compliance, BitLocker, a security baseline and update rings** keep the device healthy and protected
- **Win32 apps** are packaged and deployed without touching the device
- **Detection and fix scripts** find and repair common problems
- **Defender** onboarding, **attack surface reduction** rules (audited before blocking), and a **simulated threat** worked as a real incident

It builds on my [Zero Trust identity lab](https://github.com/Brightkakatech/zero-trust-identity-lab): Conditional Access policy CA05 there only allows devices that this project marks as compliant.

## Architecture

![Architecture diagram](docs/diagrams/architecture.png)

## What you need

| Item | Detail |
|---|---|
| Licences | Intune, Entra ID P1 and Microsoft Defender, used through trial licences |
| Lab device | Windows 11 Pro VM on Hyper-V (Generation 2, virtual TPM, Secure Boot), built with [scripts/New-LabVM.ps1](scripts/New-LabVM.ps1) |
| Hyper-V host | Windows 10 or 11 Pro with virtualization-based security running. Hyper-V only gives a VM a virtual TPM when the host has it, and it needs Secure Boot on the host. |
| Tools | Microsoft Win32 Content Prep Tool, PowerShell 7, Microsoft Graph PowerShell SDK |
| Cost | Free (trial licences; Windows 11 runs unactivated in the lab) |

## Policy design

The full plan, with every setting and the reason for it, is in [docs/endpoint-policy-plan.md](docs/endpoint-policy-plan.md).

| Area | Policy |
|---|---|
| Compliance | CMP01 Windows baseline compliance |
| Encryption | ENC01 BitLocker OS drive |
| Security baseline | BSL01 Windows security baseline |
| Updates | UPD01 Pilot ring, UPD02 Broad ring |
| Defender | EDR01 Defender onboarding, ASR01 ASR rules |
| Scripts | R01 Windows Update service, R02 Low disk space, R03 Defender signatures |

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

## Results

_Screenshots and results, added during testing._

## What broke and what I learned

- **The first host could not give a VM a TPM.** Hyper-V on Windows 10 needs virtualization-based security on the host, which needs Secure Boot, and that laptop's firmware does not offer it. I moved the VM to a desktop that does, instead of skipping the TPM and losing BitLocker and compliance.
- **The online hardware ID upload registered my admin account on the device.** The sign-in used during setup added the account to Windows (`WorkplaceJoined : YES`), which would have confused Autopilot. I rolled back to the clean checkpoint, deleted the stray device from Entra, and switched to the CSV import that hardware suppliers and IT teams use for bulk registration.
- **A device with no compliance policy counts as compliant.** That is the tenant default. Left alone, an unconfigured laptop would pass CA05. The compliance stage changes it to Not compliant.

## Known limitations

- **Remediations licensing:** Remediations require Windows Enterprise E3/E5 (or equivalent). Business Premium is not on Microsoft's list, so the scripts may be deployed as Platform scripts instead.
- **One device:** policies are tested on a single VM. The broad update ring is designed but not assigned.
- **Short ASR review:** 3 to 5 days of audit data on one device, enough to show the method.

## Teardown

_Added at the end._

## Repository layout

```
README.md
docs/
  endpoint-policy-plan.md   every setting and the reason for it
  win32-apps.md             packaging details for each app
  incident-report.md        the simulated Defender incident
  diagrams/                 architecture diagram
  demos/                    recordings of each stage
  screenshots/              evidence for each stage
scripts/
  New-LabVM.ps1             builds the Hyper-V lab VM with a virtual TPM
  remediations/             detection and fix script pairs
intune-export/              exported Intune configuration (sanitised)
```

## Author

Bright Amalahu, Systems Administrator
[LinkedIn](https://www.linkedin.com/in/bright-amalahu/) · [Medium](https://medium.com/@brightkakatech) · [GitHub](https://github.com/Brightkakatech)
