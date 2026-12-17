function Format-EvoNotificationRecipient {
    <#
    .SYNOPSIS
        Describe a notification rule's recipients by name, as one line.

    .DESCRIPTION
        Takes the resolved recipient_lists of a rule from
        GET /v1/notification-type-rules and returns text such as
        "user: Jane Doe <jane@example.com>; group: Helpdesk; email: soc@example.com".
        Recipients that no longer exist (null name) are skipped.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [object]$RecipientLists
    )

    if ($null -eq $RecipientLists) { return '' }

    $parts = [System.Collections.Generic.List[string]]::new()

    foreach ($u in @($RecipientLists.users)) {
        if ($null -eq $u -or ([string]::IsNullOrWhiteSpace($u.name) -and [string]::IsNullOrWhiteSpace($u.email))) { continue }
        $parts.Add($(if ($u.name -and $u.email) { "user: $($u.name) <$($u.email)>" } else { "user: $($u.name)$($u.email)" }))
    }
    foreach ($g in @($RecipientLists.groups)) {
        if ($null -ne $g -and $g.name) { $parts.Add("group: $($g.name)") }
    }
    foreach ($rg in @($RecipientLists.role_groups)) {
        if ($null -ne $rg -and $rg.name) { $parts.Add("role group: $($rg.name)") }
    }
    foreach ($r in @($RecipientLists.roles)) {
        if ($null -eq $r) { continue }
        $roleName = if ($r.display_name) { $r.display_name } else { $r.name }
        if ($roleName) { $parts.Add("role: $roleName") }
    }
    foreach ($e in @($RecipientLists.emails)) {
        if (-not [string]::IsNullOrWhiteSpace($e)) { $parts.Add("email: $e") }
    }

    return ($parts -join '; ')
}
