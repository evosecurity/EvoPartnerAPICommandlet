function ConvertTo-EvoNotificationRuleInput {
    <#
    .SYNOPSIS
        Add a writable recipient_spec to a notification rule returned by the API.

    .DESCRIPTION
        GET /v1/notification-type-rules returns recipients resolved
        (recipient_lists), while PATCH takes recipient_spec with the same
        public ids. This adds recipient_spec to the rule so it can be sent
        back unchanged.

        The GET still lists recipients and tenants that no longer exist, and
        the PATCH rejects them with 400 "Not found in this environment", so
        they are left out:
        - users, groups and roles whose id is null (deleted)
        - role groups whose name is null (deleted; the uuid is still shown)
        - tenants that are null (deleted) or not in -ActiveTenantIds (deactivated)

        A rule left with no recipients, or scoped to tenants that are all
        gone, notifies nobody and cannot be saved (saas-api requires at least
        one of each), so nothing is returned for it. The reason is added to
        -Dropped (and written to the verbose stream) so the caller can report
        all of a type's dropped rules in one warning.

        Also adds two display-only fields, recipients and tenants, with names
        instead of ids, and makes them the rule's default display. They are
        not sent back by Set-EvoNotificationTypeRule.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Rule,

        # Ids of the environment's active tenants. When omitted, only null tenant ids are removed.
        [System.Collections.Generic.HashSet[string]]$ActiveTenantIds,

        # Tenant id -> name, for the tenants display field. Ids without a name are shown as the id.
        [hashtable]$TenantNames = @{},

        # Receives one reason per dropped rule.
        [System.Collections.Generic.List[string]]$Dropped
    )

    # The leading comma keeps one-item and empty lists as arrays; the API rejects a bare string.
    $nonNull = { param($values) , @($values | Where-Object { $null -ne $_ -and "$_" -ne '' }) }
    $label = "Notification rule '$($Rule.delivery_channel)' of '$($Rule.notification_type_key)'"

    $lists = $Rule.recipient_lists
    if ($null -ne $lists -and -not $Rule.PSObject.Properties['recipient_spec']) {
        $spec = [ordered]@{
            user_ids         = & $nonNull @($lists.users | ForEach-Object { $_.id })
            group_uuids      = & $nonNull @($lists.groups | ForEach-Object { $_.id })
            role_group_uuids = & $nonNull @($lists.role_groups | Where-Object { $null -ne $_.name } | ForEach-Object { $_.uuid })
            role_ids         = & $nonNull @($lists.roles | ForEach-Object { $_.id })
            emails           = & $nonNull @($lists.emails)
        }

        if (-not ($spec.Values | Where-Object { $_.Count -gt 0 })) {
            $reason = 'every recipient it had has been deleted'
            Write-Verbose "$label was left out: $reason."
            if ($null -ne $Dropped) { $Dropped.Add("$($Rule.delivery_channel): $reason") }
            return
        }

        $Rule | Add-Member -NotePropertyName 'recipient_spec' -NotePropertyValue ([pscustomobject]$spec)
    }

    $scope = $Rule.tenant_scope
    if ($null -ne $scope -and $scope.PSObject.Properties['tenant_ids'] -and $null -ne $scope.tenant_ids) {
        $tenantIds = & $nonNull @($scope.tenant_ids)
        if ($null -ne $ActiveTenantIds) {
            $tenantIds = @($tenantIds | Where-Object { $ActiveTenantIds.Contains("$_") })
        }

        if ($tenantIds.Count -eq 0) {
            $reason = 'every tenant it was scoped to has been deleted or deactivated'
            Write-Verbose "$label was left out: $reason."
            if ($null -ne $Dropped) { $Dropped.Add("$($Rule.delivery_channel): $reason") }
            return
        }

        $scope.tenant_ids = $tenantIds
    }

    # Display only: names instead of ids. The ids stay in recipient_spec and tenant_scope.
    $tenantText = if ($null -ne $scope -and $scope.all_tenants) { 'All tenants' }
    elseif ($null -ne $scope -and $scope.PSObject.Properties['tenant_ids']) {
        (@($scope.tenant_ids) | ForEach-Object { if ($TenantNames.ContainsKey("$_")) { $TenantNames["$_"] } else { "$_" } }) -join ', '
    }
    else { '' }
    $Rule | Add-Member -NotePropertyName 'tenants' -NotePropertyValue $tenantText -Force
    $Rule | Add-Member -NotePropertyName 'recipients' -NotePropertyValue (Format-EvoNotificationRecipient -RecipientLists $lists) -Force

    $displaySet = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('delivery_channel', 'enabled', 'tenants', 'recipients'))
    $Rule | Add-Member -MemberType MemberSet -Name 'PSStandardMembers' -Value ([System.Management.Automation.PSMemberInfo[]]@($displaySet)) -Force

    return $Rule
}
