<#
.SYNOPSIS
    Exports the lab's Intune configuration to JSON, read only and sanitised.

.DESCRIPTION
    Reads compliance policies, settings catalog and endpoint security policies,
    security baselines, device configurations (including update rings), platform
    scripts, remediations, Win32 apps, Autopilot profiles and notification
    templates through Microsoft Graph, with their assignments.

    Before anything is written, the export is sanitised:
      - object IDs, timestamps and version fields are removed
      - assigned group IDs are replaced with the group's display name
      - the tenant ID is replaced with <tenant-id>
      - secret setting values and the Defender onboarding blob are replaced with [REDACTED]

    The script only uses read permissions. It changes nothing in the tenant.

.EXAMPLE
    ./scripts/Export-IntuneConfig.ps1 -OutputPath ./intune-export
#>
[CmdletBinding()]
param(
    [string]$OutputPath = './intune-export'
)

$ErrorActionPreference = 'Stop'

$scopes = @(
    'DeviceManagementConfiguration.Read.All'
    'DeviceManagementApps.Read.All'
    'DeviceManagementServiceConfig.Read.All'
    'DeviceManagementScripts.Read.All'
    'Group.Read.All'
)

if (-not (Get-MgContext)) {
    Connect-MgGraph -Scopes $scopes -NoWelcome
}
$tenantId = (Get-MgContext).TenantId
$base = 'https://graph.microsoft.com/beta'

function Get-GraphAll([string]$Uri) {
    $items = @()
    while ($Uri) {
        $page = Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject
        if ($null -ne $page.value) { $items += $page.value } else { return ,$page }
        $Uri = $page.'@odata.nextLink'
    }
    return ,$items
}

$groupNames = @{}
function Resolve-GroupName([string]$GroupId) {
    if (-not $groupNames.ContainsKey($GroupId)) {
        try {
            $groupNames[$GroupId] = (Invoke-MgGraphRequest -Method GET -Uri "$base/groups/$GroupId`?`$select=displayName" -OutputType PSObject).displayName
        }
        catch { $groupNames[$GroupId] = '<unknown group>' }
    }
    return $groupNames[$GroupId]
}

$dropKeys = 'id', 'sourceId', 'createdDateTime', 'lastModifiedDateTime', 'version', '@odata.context',
            'settingDefinitions', 'supportsScopeTags', 'creationSource', 'priorityMetaData'

function Remove-Noise($Node) {
    if ($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]) {
        return ,@($Node | ForEach-Object { Remove-Noise $_ })
    }
    if ($Node -is [psobject] -and $Node.PSObject.Properties.Count -gt 0 -and $Node -isnot [string] -and $Node -isnot [ValueType]) {
        $clean = [ordered]@{}
        $isSecret = $Node.'@odata.type' -like '*SecretSettingValue'
        foreach ($p in $Node.PSObject.Properties) {
            if ($isSecret -and $p.Name -eq 'value') { $clean['value'] = '[REDACTED]'; continue }
            if ($dropKeys -contains $p.Name) { continue }
            if ($p.Name -eq 'groupId' -and $p.Value) { $clean['groupName'] = Resolve-GroupName $p.Value; continue }
            $clean[$p.Name] = Remove-Noise $p.Value
        }
        return [pscustomobject]$clean
    }
    if ($Node -is [string] -and $Node -match 'onboardingInfo|OrgId|orgIds') { return '[REDACTED]' }
    return $Node
}

function Save-Item([string]$Folder, $Item) {
    $dir = Join-Path $OutputPath $Folder
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $name = ($Item.displayName, $Item.name | Where-Object { $_ } | Select-Object -First 1) -replace '[\\/:*?"<>|]', '_'
    $json = (Remove-Noise $Item) | ConvertTo-Json -Depth 30
    $json = $json -replace [regex]::Escape($tenantId), '<tenant-id>'
    Set-Content -Path (Join-Path $dir "$name.json") -Value $json -Encoding utf8
    Write-Host "  $Folder/$name.json"
}

$collections = @(
    @{ Folder = 'compliance';          Uri = 'deviceManagement/deviceCompliancePolicies?$expand=scheduledActionsForRule($expand=scheduledActionConfigurations)'; Assign = 'deviceManagement/deviceCompliancePolicies/{0}/assignments' }
    @{ Folder = 'configuration-policies'; Uri = 'deviceManagement/configurationPolicies'; Assign = 'deviceManagement/configurationPolicies/{0}/assignments'; Settings = 'deviceManagement/configurationPolicies/{0}/settings' }
    @{ Folder = 'device-configurations'; Uri = 'deviceManagement/deviceConfigurations'; Assign = 'deviceManagement/deviceConfigurations/{0}/assignments' }
    @{ Folder = 'intents';             Uri = 'deviceManagement/intents'; Assign = 'deviceManagement/intents/{0}/assignments'; Settings = 'deviceManagement/intents/{0}/settings' }
    @{ Folder = 'platform-scripts';    Uri = 'deviceManagement/deviceManagementScripts'; Assign = 'deviceManagement/deviceManagementScripts/{0}/assignments'; Detail = 'deviceManagement/deviceManagementScripts/{0}' }
    @{ Folder = 'remediations';        Uri = 'deviceManagement/deviceHealthScripts'; Assign = 'deviceManagement/deviceHealthScripts/{0}/assignments'; Detail = 'deviceManagement/deviceHealthScripts/{0}' }
    @{ Folder = 'win32-apps';          Uri = "deviceAppManagement/mobileApps?`$filter=isof('microsoft.graph.win32LobApp')"; Assign = 'deviceAppManagement/mobileApps/{0}/assignments' }
    @{ Folder = 'autopilot-profiles';  Uri = 'deviceManagement/windowsAutopilotDeploymentProfiles'; Assign = 'deviceManagement/windowsAutopilotDeploymentProfiles/{0}/assignments' }
    @{ Folder = 'notification-templates'; Uri = 'deviceManagement/notificationMessageTemplates?$expand=localizedNotificationMessages' }
)

New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null
foreach ($c in $collections) {
    Write-Host $c.Folder
    try { $items = Get-GraphAll "$base/$($c.Uri)" }
    catch { Write-Warning "  skipped: $($_.Exception.Message)"; continue }
    foreach ($item in $items) {
        if ($item.isGlobalScript -or $item.publisher -eq 'Microsoft') { continue }   # Microsoft's built-in sample scripts
        if ($c.Detail) { $item = Invoke-MgGraphRequest -Method GET -Uri ("$base/" + ($c.Detail -f $item.id)) -OutputType PSObject }
        if ($c.Settings) { $item | Add-Member -NotePropertyName settings -NotePropertyValue (Get-GraphAll ("$base/" + ($c.Settings -f $item.id))) -Force }
        if ($c.Assign) { $item | Add-Member -NotePropertyName assignments -NotePropertyValue (Get-GraphAll ("$base/" + ($c.Assign -f $item.id))) -Force }
        Save-Item $c.Folder $item
    }
}
Write-Host "Done. Review the files before committing: $OutputPath"
