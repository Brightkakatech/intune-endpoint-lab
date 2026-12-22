# Incident report: EICAR test file on BK-W11-60085

BrightKaka Tech: Intune and Defender endpoint lab

| Item | Detail |
|---|---|
| Case | Defender case ID 1, "'EICAR_Test_File' malware was prevented" |
| Device | BK-W11-60085 (Windows 11 Pro, Entra joined, Intune managed) |
| User | Alice Murphy, standard user |
| Detection source | Microsoft Defender Antivirus |
| Severity | Informational |
| Classification | Benign Positive: Security testing |
| Status | Closed |
| Date | 22 December 2026 |

## Summary

A planned test was run to prove that the device was onboarded to Microsoft Defender for Endpoint and that a threat on the device reaches the security portal as a case. The EICAR test file is an industry standard string that every antivirus detects. It contains no malicious code. Defender quarantined it within seconds and created a case about a minute later. No user or admin action was needed to contain it.

## Timeline (Dublin time)

| Time | Event |
|---|---|
| 01:07 | EDR01 created: onboarding package taken from the Intune connector |
| 02:33 | Device listed in the Defender device inventory, "Not onboarded" count 0 |
| 03:23:28 | Test file saved to the desktop as Alice. Defender detects and quarantines it. |
| 03:24:35 | Case 1 created in the Defender portal with the alert and the attack graph |
| 03:41 | Case reviewed, assigned, classified and closed |

## Evidence

**On the device:** Windows Security protection history shows "Threat quarantined", severity Severe. Alice is a standard user and cannot release it.

![Threat quarantined on the device](screenshots/05-31-eicar-quarantined.png)

**In the portal:** the case links the device to the file in the attack graph, with first and last activity at 03:23:28.

![Defender case 1](screenshots/05-32-defender-incident.png)

![Alert in the case](screenshots/05-33-defender-alert-detail.png)

## Investigation

1. **Is the device known and managed?** Yes. BK-W11-60085 is Intune managed, compliant with CMP01 and onboarded through EDR01.
2. **What was detected?** One file, `eicar-test.txt`, on Alice's desktop, identified as the EICAR test file.
3. **Was anything executed or spread?** No. The file was quarantined on write. The case contains one alert, one asset and one piece of evidence, with no related cases.
4. **Was this expected?** Yes. It was a planned test, run by the administrator on the isolated lab device.

## Resolution

The case was assigned to the administrator and closed as **Benign Positive: Security testing**, with the tag `planned-test`. Benign positive is the right classification: the detection was real and correct, but the activity was authorised. False positive would have meant Defender was wrong to flag the file.

Severity stayed at **Informational**, as Defender set it. The file was blocked before it could do anything, and severity describes the actual risk, not the importance of the test.

Closing notes recorded in the case:

> Planned EICAR test on pilot device BK-W11-60085 to verify Defender detection and the Intune connection. File quarantined automatically at 03:23. No further action needed.

![Closing the case](screenshots/05-34-incident-close-form.png)

![Closed case](screenshots/05-35-incident-closed.png)

## What this proves

- Onboarding through Intune works without touching the device.
- Real-time protection on the device blocks a known threat by itself.
- Detections reach the portal as a case in about a minute, with the device and file linked.
- The case can be triaged, classified and closed with a written reason, which leaves an audit trail.

## What a real incident would add

For a real detection the same steps would continue: isolate the device from the network in Defender, collect an investigation package, check the user's recent sign-ins in Entra, look for the same file hash on other devices with advanced hunting, and reset the user's credentials if anything suggests they were exposed.
