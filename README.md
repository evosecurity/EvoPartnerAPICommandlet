# Evo Partner API PowerShell Module

This repository contains the `EvoPartnerAPICommandlet` PowerShell module, a
namespaced, MSP-friendly wrapper around the Evo Partner API.

The module exposes strongly-typed, verb–noun cmdlets for all routes in the
`evo-partner-api-swagger.json` specification. It is designed to be easy for
non-developers to use while remaining powerful for automation and scripting.

---

## 1. Installation

### 1.1 Local installation

1. Build/clone the repository so the module folder exists somewhere:

   ```text
   C:\EvoPartnerAPICommandlet\
     EvoPartnerAPICommandlet.psd1
     EvoPartnerAPICommandlet.psm1
     Public\*.ps1
     Private\*.ps1
   ```

2. Copy the module folder into a path on `$env:PSModulePath`, for example:

   ```powershell
   $target = "$Env:ProgramFiles\WindowsPowerShell\Modules\EvoPartnerAPICommandlet"
   Copy-Item -Recurse 'g:\Evo\commandlet\EvoPartnerAPICommandlet' $target
   ```

3. Import the module:

   ```powershell
   Import-Module EvoPartnerAPICommandlet
   ```

### 1.2 Install from GitHub Packages

MSPs or technicians can install the module directly from GitHub instead of copying files around if desired.
This makes getting updates significantly easier as well.

> You need a free GitHub account and a personal access token (PAT) with
> `read:packages` permission. The source repository can remain public.

1. **Create a GitHub personal access token (classic)**

   1. Sign in to GitHub.
   2. Go to **Settings → Developer settings → Personal access
      tokens → Tokens (classic)** or open:

      <https://github.com/settings/tokens>

   3. Click **Generate new token (classic)**.
   4. Give it a name like `EvoPartnerAPICommandlet-packages`.
   5. Set an expiration that matches your security policy.
   6. Check the **`read:packages`** scope (you do **not** need full
      `repo` access just to install packages).
   7. Click **Generate token** and **copy the token value** somewhere
      safe. You will not be able to see it again.

2. **Add credentials and install the module**

   Save the following to a Powershell script, replacing the
   placeholders with your own GitHub username and the PAT from step 1.
   Run the script in an elevated terminal. Nuget is required to install the
   module, the script will download it automatically if it is missing:

```powershell
   # --- Config ---
   $owner       = "evosecurity"
   $user        = "<YOUR_GITHUB_USERNAME>"
   $token       = "<PAT_FROM_STEP_1>"
   $packageName = "EvoPartnerAPICommandlet"

   # --- Ensure nuget.exe exists ---
   $nuget = "$env:LOCALAPPDATA\nuget\nuget.exe"
   if (!(Test-Path $nuget)) {
       Invoke-WebRequest "https://dist.nuget.org/win-x86-commandline/latest/nuget.exe" -OutFile $nuget
   }

   # --- Add GitHub Packages feed ---
   $sourceExists = (& $nuget sources List) -match "GitHubPackages"
   if (-not $sourceExists) {
       & $nuget sources Add `
           -Name "GitHubPackages" `
           -Source "https://nuget.pkg.github.com/$owner/index.json" `
           -UserName $user `
           -Password $token `
           -StorePasswordInClearText | Out-Null
   }

   # --- Download package to temp folder ---
   $temp = Join-Path $env:TEMP "psmodule"
   Remove-Item $temp -Recurse -Force -ErrorAction Ignore
   New-Item $temp -ItemType Directory | Out-Null

   & $nuget install $packageName -Source GitHubPackages -OutputDirectory $temp | Out-Null

   # --- Find the downloaded folder ---
   $pkg = Get-ChildItem $temp | Where-Object { $_.Name -like "$($packageName.ToLower())*" }

   # --- Destination (global) ---
   $dest = "C:\Program Files\WindowsPowerShell\Modules\$packageName"

   # Remove old version if it exists
   if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }

   # Copy module to destination
   Copy-Item -Recurse $pkg.FullName $dest

   # --- Import module ---
   Import-Module $dest -Force

   Write-Host "Module installed and imported from $dest" -ForegroundColor Green
```

After installing, `Import-Module EvoPartnerAPICommandlet` can be used on the machine at any time to start up the module.

---

## 2. Configuration & Authentication

Before calling the API you must configure the base URL and API key.

### 2.1 One-time config per session

```powershell
Set-EvoPartnerApiConfig -ApiKey '<YOUR_API_KEY>'
```

Optional parameters:

- `-BaseUri` (default `https://partner-api.evosecurity.com`)
- `-DefaultPageSize` (for paginated list operations)
- `-RetryOnRateLimit` (enables simple automatic retry for HTTP 429)

View the current configuration (API key is redacted):

```powershell
Get-EvoPartnerApiConfig
```

### 2.2 Environment variables

You can also configure the module via environment variables:

- `EVO_PARTNER_API_URL` – base URI
- `EVO_PARTNER_API_KEY` – API key

When present, these values are loaded when the module is imported.

---

## 3. Error Handling & Rate Limiting

All cmdlets use a shared HTTP helper and:

- Throw terminating errors on HTTP failures (use `try { } catch { }`).
- Surface error messages from the Evo Partner API response.
- Propagate rate-limit details for 429 responses, including headers
  such as `RateLimit-Limit`, `RateLimit-Remaining`, and `RateLimit-Reset`.

Example pattern:

```powershell
try {
    Get-EvoUser -All
}
catch {
    Write-Warning "Evo Partner API call failed: $($_.Exception.Message)"
}
```

If `-RetryOnRateLimit` is enabled via `Set-EvoPartnerApiConfig`, the module
will perform a simple retry for 429 responses based on server hints.

### 3.1 Debugging when scripting cmdlets

When you are writing automation or runbooks, it can be useful to see the
exact JSON being sent to and returned from the Evo Partner API.

- **Verbose HTTP error details**

  The shared HTTP helper writes the raw JSON error body as verbose output
  when the API returns an error. Run any cmdlet with `-Verbose` to see it:

  ```powershell
  try {
      Get-EvoUser -Id 'BAD_ID' -Verbose
  }
  catch {
      # High-level message
      Write-Host $_.Exception.Message -ForegroundColor Red
  }
  ```

  On failure you will see a line similar to:

  ```text
  [Invoke-EvoApiRequest] Raw error body:
  {"code":"ValidationError","message":"Validation failed",...}
  ```

- **Inspect error JSON in scripts**

  If you need to branch logic based on the error code/message, you can
  parse the JSON inside `catch`:

  ```powershell
  try {
      Get-EvoUser -Id 'BAD_ID'
  }
  catch {
      $raw = $_.Exception.InnerException.ErrorDetails.Message
      $errorJson = $null
      if ($raw) {
          $errorJson = $raw | ConvertFrom-Json -ErrorAction SilentlyContinue
      }

      if ($errorJson -and $errorJson.code -eq 'ValidationError') {
          Write-Warning "Validation error from Evo API: $($errorJson.message)"
      }
      else {
          Write-Warning "Evo API call failed: $($_.Exception.Message)"
      }
  }
  ```

- **Seeing bulk request bodies**

  Bulk cmdlets such as `New-EvoUserBulk` log the request body as verbose
  output before calling the API. This is extremely helpful when debugging
  CSV imports:

  ```powershell
  Import-Csv .\users.csv | New-EvoUserBulk -Verbose
  ```

  The verbose output includes a JSON representation of the `users` array
  being posted to `/v1/users/bulk`.

- **Bulk operations and partial failures**

  Bulk endpoints return HTTP 201 even when some items fail. The response
  body includes a `failedItems` array. Bulk cmdlets in this module:

  - Return the full API response object.
  - Emit `Write-Warning` messages when `failedItems` is non-empty.

  Example scripting pattern:

  ```powershell
  $response = Import-Csv .\users.csv | New-EvoUserBulk

  $failed = @($response.data.failedItems)
  if ($failed.Count -gt 0) {
      foreach ($fi in $failed) {
          Write-Host "Failed: $($fi.email) -> $($fi.error)" -ForegroundColor Red
      }

      # Treat partial success as an error if desired
      throw "Bulk user create completed with $($failed.Count) failed item(s)."
  }
  ```

  You can also capture the warnings produced by the bulk cmdlets using
  `-WarningVariable` if you prefer not to throw.

---

## 4. Core Usage by Area

### 4.1 Users

#### List users

```powershell
# First page
Get-EvoUser

# All users with auto-pagination
Get-EvoUser -All

# Filter by tenant and directory
Get-EvoUser -TenantId 'TENANT_GUID' -DirectoryId 'DIRECTORY_GUID'

# Search
Get-EvoUser -Query 'alice'
```

#### Create, update, delete user

```powershell
# Create user
$newUser = New-EvoUser `
  -Email 'user@example.com' `
  -FirstName 'Alice' `
  -LastName 'Admin' `
  -IsAdmin $true `
  -DirectoryId 'DIRECTORY_GUID'

# Create user with MFA disabled
$newUser = New-EvoUser `
  -Email 'user@example.com' `
  -FirstName 'Alice' `
  -LastName 'Admin' `
  -IsAdmin $true `
  -DirectoryId 'DIRECTORY_GUID' `
  -MfaEnabled $false

# Create user and send welcome email to alternate address
$newUser = New-EvoUser `
  -Email 'user@example.com' `
  -FirstName 'Alice' `
  -LastName 'Admin' `
  -IsAdmin $true `
  -DirectoryId 'DIRECTORY_GUID' `
  -SendWelcomeEmail `
  -WelcomeEmailAlternate 'manager@example.com'

# Update user
Set-EvoUser -Id $newUser.id -FirstName 'Alicia'

# Update user MFA setting
Set-EvoUser -Id $newUser.id -MfaEnabled $true

# Delete user
Remove-EvoUser -Id $newUser.id -Confirm:$false
```

#### Tenant access and role groups

```powershell
# Grant tenant access to a user
Add-EvoUserTenantAccess -UserId $newUser.id -TenantIdList 'TENANT_GUID'

# Assign role groups
Add-EvoUserRoleGroup -UserId $newUser.id -RoleGroupIdList 'ROLE_GROUP_GUID'
```

#### Bulk users from CSV

```powershell
Import-Csv .\users.csv | New-EvoUserBulk
```

Where `users.csv` has headers like:

```text
Email,FirstName,LastName,IsAdmin,DirectoryId,LicenseIds,RoleGroupIds,SendWelcomeEmail,MfaEnabled,WelcomeEmailAlternate
```

#### Welcome emails

```powershell
# Send welcome emails to users (using their primary email)
Get-EvoUser -Query 'newuser' | Send-EvoUserWelcomeEmail

# Send welcome email to alternate email address
Send-EvoUserWelcomeEmail -UserId 'USER_GUID' -WelcomeEmailAlternate 'alternate@example.com'

# Bulk send with mixed alternate emails
@(
    @{ UserId = 'user-id-1'; WelcomeEmailAlternate = 'alt1@example.com' },
    @{ UserId = 'user-id-2' }
) | Send-EvoUserWelcomeEmail
```

---

### 4.2 Tenants & Directories

#### List and manage tenants

```powershell
# List tenants
Get-EvoTenant

# Get a tenant by Id
Get-EvoTenant -Id 'TENANT_GUID'

# Create tenant
$newTenant = New-EvoTenant -Name 'customer-01'

# Update display name
Set-EvoTenant -Id $newTenant.id -DisplayName 'Customer 01'

# Delete
Remove-EvoTenant -Id $newTenant.id -Confirm:$false
```

#### Bulk tenants

```powershell
@(
  [pscustomobject]@{ Name = 'customer-02' },
  [pscustomobject]@{ Name = 'customer-03' }
) | New-EvoTenantBulk
```

#### Cloud Directories

```powershell
# Create Cloud Directory
New-EvoDirectory -Name 'Dir-Customer-01' -TenantId $newTenant.id

# List directories
Get-EvoDirectory -TenantIdList $newTenant.id

# Delete Cloud Directory (async operation)
$operation = Remove-EvoDirectory -Id 'DIRECTORY_GUID' -Confirm:$false

# Check deletion status
Get-EvoAsyncOperation -Id $operation.operationId
```

#### Azure AD Directories

```powershell
# Initiate Azure AD directory creation flow
$flow = New-EvoAzureAdDirectory `
  -EvoTenantId $newTenant.id `
  -Name 'Contoso Azure AD' `
  -AzurePrimaryDomainNameOrAzureTenantId 'contoso.onmicrosoft.com' `
  -AutoEnableMfa `
  -AutoSendWelcomeEmails

# The $flow.redirectUrl should be opened in a browser to complete OAuth

# List Azure AD directories
Get-EvoAzureAdDirectory

# Get a specific Azure AD directory
Get-EvoAzureAdDirectory -Id 'DIRECTORY_GUID'

# Update Azure AD directory settings
Set-EvoAzureAdDirectory -Id 'DIRECTORY_GUID' -AutoEnableMfa $true

# Delete Azure AD directory (async operation)
$operation = Remove-EvoAzureAdDirectory -Id 'DIRECTORY_GUID' -Confirm:$false
Get-EvoAsyncOperation -Id $operation.operationId
```

#### LDAP Directories

```powershell
# Create LDAP directory (connection settings are configured via LDAP agent)
$ldapDir = New-EvoLdapDirectory `
  -TenantId $newTenant.id `
  -Name 'Corp LDAP' `
  -AutoEnableMfa `
  -AutoSendWelcomeEmails

# List LDAP directories
Get-EvoLdapDirectory

# Get a specific LDAP directory
Get-EvoLdapDirectory -Id 'DIRECTORY_GUID'

# Update LDAP directory license assignment settings
Set-EvoLdapDirectory -Id 'DIRECTORY_GUID' -AutoAssignMfaAndSsoLicenses $true

# Delete LDAP directory (async operation)
$operation = Remove-EvoLdapDirectory -Id 'DIRECTORY_GUID' -Confirm:$false
Get-EvoAsyncOperation -Id $operation.operationId
```

#### Async Operations

Directory deletions are processed asynchronously. Use `Get-EvoAsyncOperation` to track progress:

```powershell
# Delete a directory and wait for completion
$operation = Remove-EvoDirectory -Id 'DIRECTORY_GUID' -Confirm:$false

# Poll for completion
do {
    Start-Sleep -Seconds 2
    $status = Get-EvoAsyncOperation -Id $operation.operationId
    Write-Host "Status: $($status.status)"
} while ($status.status -eq 'pending')

if ($status.status -eq 'completed') {
    Write-Host 'Directory deleted successfully'
} else {
    Write-Warning "Deletion failed: $($status.errorMessage)"
}
```

---

### 4.3 Licenses

#### List and inspect licenses

```powershell
Get-EvoLicense       # paged
Get-EvoLicense -Id 'LICENSE_GUID'
```

#### License usage

```powershell
# All tenants in environment
Get-EvoLicenseUsage

# Single tenant
Get-EvoTenantLicenseUsage -TenantId $newTenant.id
```

#### Assign/remove licenses

```powershell
# Assign license to multiple users
Add-EvoLicenseAssignment -LicenseId 'LICENSE_GUID' -UserIdList $userIds

# Remove license from multiple users
Remove-EvoLicenseAssignment -LicenseId 'LICENSE_GUID' -UserIdList $userIds
```

---

### 4.4 Groups, Role Groups & RBAC v2 Roles

```powershell
# Create a group and add members
$newGroup = New-EvoGroup -TenantId $newTenant.id -Name 'Helpdesk'
Add-EvoGroupMember -GroupId $newGroup.id -UserIdList $userIds

# List available roles
Get-EvoRole
Get-EvoRole -Query 'Admin' -Category 'Portal'

# List role groups
Get-EvoRoleGroup -Query 'Help Desk'

# Create a new role group
$roleGroup = New-EvoRoleGroup -Name 'IT Administrators' -RoleIdList @('role-id-1', 'role-id-2')

# Update a role group
Set-EvoRoleGroup -Id $roleGroup.id -Name 'Updated Name' -RoleIdList @('role-id-1')

# Delete a role group
Remove-EvoRoleGroup -Id $roleGroup.id -Confirm:$false

# Assign role groups to a group
Add-EvoGroupRoleGroup -GroupId $newGroup.id -RoleGroupIdList 'ROLE_GROUP_GUID'
```

#### RBAC v2

Environments with the `rbac_v2_enabled` feature flag expose a second, richer
generation of roles. **Both generations ship side by side and the legacy
cmdlets above keep working forever** — on a migrated environment the API
translates them onto the new tables for you, so existing scripts need no
changes.

The two generations use **different id spaces**: a legacy role group id is not
a valid `-RbacRoleId` and vice versa. Group ids here are the group *selector*.

When the flag is off, every RBAC v2 cmdlet fails with `HTTP 409` and a message
pointing at the legacy cmdlets.

```powershell
# Discover the catalog. Categories and permission groups are only visible here.
Get-EvoPermissionCatalog
Get-EvoPermission -Query 'billing' -Limit 100

# List and inspect roles
Get-EvoRbacRole
$role = Get-EvoRbacRole -Id 'ROLE_SELECTOR_GUID'
$role.grants.permissions

# Create a role. Grants are catalog *keys* in three buckets, not role ids.
$role = New-EvoRbacRole -Name 'Read Only' -PermissionKeyList @('view_dashboard','view_computers')
$role = New-EvoRbacRole -Name 'Billing Admin' -CategoryKeyList @('billing')

# Update. Grants are replaced wholesale; -ClearGrant removes them all.
Set-EvoRbacRole -Id $role.id -Name 'Renamed'
Set-EvoRbacRole -Id $role.id -CategoryKeyList @('billing','dashboard')
Set-EvoRbacRole -Id $role.id -ClearGrant

Remove-EvoRbacRole -Id $role.id -Confirm:$false

# Assign from the assignee side...
Add-EvoUserRbacRole  -UserId  $user.id  -RbacRoleIdList $role.id
Add-EvoGroupRbacRole -GroupId $group.id -RbacRoleIdList $role.id
Get-EvoUserRbacRole  -UserId  $user.id

# ...or from the role side. Both views describe the same assignment.
Add-EvoRbacRoleAssignedUser -RbacRoleId $role.id -UserIdList @($user.id)
Get-EvoRbacRoleAssignedUser -RbacRoleId $role.id
Get-EvoRbacRoleAssignedGroup -RbacRoleId $role.id

# Bulk. Partial success is normal - check the failedItems array on the response.
@(
    [pscustomobject]@{ UserId = $a.id; RbacRoleIds = @($role.id) }
    [pscustomobject]@{ UserId = $b.id; RbacRoleIds = @($role.id) }
) | Add-EvoUserRbacRoleBulk

@(
    [pscustomobject]@{ GroupId = $g.id; RbacRoleIds = @($role.id) }
) | Remove-EvoGroupRbacRoleBulk
```

> Built-in (stock) roles cannot be edited or deleted, but they **can** be
> assigned. `Set-EvoRbacRole` and `Remove-EvoRbacRole` will fail on them.

---

### 4.5 Tenant Accesses (User & Group)

```powershell
# User-based
Add-EvoUserTenantAccess -UserId $userId -TenantIdList $tenantIds
Remove-EvoUserTenantAccess -UserId $userId -TenantIdList $tenantIds

# Group-based
Add-EvoGroupTenantAccess -GroupId $groupId -TenantIdList $tenantIds
Remove-EvoGroupTenantAccess -GroupId $groupId -TenantIdList $tenantIds

# Tenant-centric
Get-EvoTenantAccess -TenantId $newTenant.id
```

---

### 4.6 Access Tokens

```powershell
# List tokens
Get-EvoAccessToken -Type endpoint_agent -Active 'true'

# Create token
$newToken = New-EvoAccessToken -Name 'Endpoint Agent 1' -DirectoryId 'DIRECTORY_GUID' -Type endpoint_agent

# Update / disable token
Set-EvoAccessToken -Id $newToken.id -Active $false

# Delete token
Remove-EvoAccessToken -Id $newToken.id -Confirm:$false
```

---

### 4.7 Elevated Assignments

```powershell
# Create elevated assignment
$elev = New-EvoElevatedAssignment -Name 'Tier 2 Support' -Description 'Technician elevation'

# Add members
Add-EvoElevatedAssignmentUser -ElevatedAssignmentId $elev.id -UserIdList $userIds
Add-EvoElevatedAssignmentGroup -ElevatedAssignmentId $elev.id -GroupIdList $groupIds

# Add domain accounts
Add-EvoElevatedAssignmentDomainAccount -ElevatedAssignmentId $elev.id -DomainAccountIdList $domainAccountIds
```

---

### 4.8 Domain Accounts

```powershell
# List domain accounts
Get-EvoDomainAccount -Type manual -Active 'true'

# Get a specific domain account
Get-EvoDomainAccount -Id 'DOMAIN_ACCOUNT_GUID'

# Create manual domain account
$result = New-EvoDomainAccountManual -Username 'admin' -Password 'SecurePass123!' -TenantId 'TENANT_GUID'
$operation = Get-EvoAsyncOperation -Id $result.operationId
$accountId = $operation.result.domainAccountId

# Create synced domain account from user
$result = New-EvoDomainAccountSynced -UserId 'USER_GUID' -Interval 30
$operation = Get-EvoAsyncOperation -Id $result.operationId
$accountId = $operation.result.domainAccountId

# Update manual domain account password
$result = Set-EvoDomainAccountManual -Id 'ACCOUNT_GUID' -Password 'NewPassword123!'
Get-EvoAsyncOperation -Id $result.operationId

# Update synced domain account interval
$result = Set-EvoDomainAccountSynced -Id 'ACCOUNT_GUID' -Interval 60
Get-EvoAsyncOperation -Id $result.operationId

# Delete domain account
$result = Remove-EvoDomainAccount -Id 'ACCOUNT_GUID'
Get-EvoAsyncOperation -Id $result.operationId

# Bulk update status (enable/disable)
Get-EvoDomainAccount -Type manual | Set-EvoDomainAccountStatusBulk -Active $false

# Bulk delete domain accounts
$result = Remove-EvoDomainAccountBulk -DomainAccountIdList @('ID1', 'ID2')
Get-EvoAsyncOperation -Id $result.operationId
```

---

### 4.9 Computers (Endpoints)

```powershell
# List all computers
Get-EvoComputer -All

# Get a specific computer
Get-EvoComputer -Id 'COMPUTER_GUID'

# Filter by operating system
Get-EvoComputer -Os windows -All

# Filter by tenant
Get-EvoComputer -TenantIdList @('TENANT_GUID') -All

# Search computers by name
Get-EvoComputer -Query 'laptop' -All

# Delete a computer
$result = Remove-EvoComputer -Id 'COMPUTER_GUID'
Get-EvoAsyncOperation -Id $result.operationId

# Delete a computer and remove software if RMM-managed
$result = Remove-EvoComputer -Id 'COMPUTER_GUID' -RemoveSoftware
Get-EvoAsyncOperation -Id $result.operationId

# Bulk delete computers
$result = Get-EvoComputer -Os macos | Remove-EvoComputerBulk
Get-EvoAsyncOperation -Id $result.operationId

# Bulk delete and remove software if RMM-managed
$result = Remove-EvoComputerBulk -ComputerIdList 'id1','id2' -RemoveSoftware
Get-EvoAsyncOperation -Id $result.operationId
```

---

### 4.10 Help Desk Verification (HDV)

```powershell
# Check available HDV methods for a user
Get-EvoUserHdvMethods -UserId 'USER_GUID'

# List all HDV requests
Get-EvoHelpDeskVerification -All

# Filter by status: pending, verified, denied, failed, or expired
# (pending includes reverse/link-based awaiting readback)
Get-EvoHelpDeskVerification -Status pending

# List HDV requests by method
Get-EvoHelpDeskVerification -Method email -All

# List HDV requests for specific users
Get-EvoHelpDeskVerification -UserIdList 'USER_GUID_1', 'USER_GUID_2'

# Create HDV request (mobile app verification)
$hdv = New-EvoHelpDeskVerification -UserId 'USER_GUID' -Method mobile -RequesterId 'REQUESTER_USER_GUID'

# Create HDV request with PSA ticket tracking
$hdv = New-EvoHelpDeskVerification -UserId 'USER_GUID' -Method email -RequesterId 'REQUESTER_USER_GUID' -PsaTicketExternalId 'CW-12345'

# Check async operation status
$operation = Get-EvoAsyncOperation -Id $hdv.operationId
$hdvId = $operation.result.helpDeskVerificationId

# Get HDV request details once operation completes
# Responses include linkBased and reverseCode (for reverse/link-based flows)
$details = Get-EvoHelpDeskVerification -Id $hdvId
if ($details.linkBased -and $details.reverseCode) {
    # User confirmed via link; display reverseCode for the technician to verify verbally
    $details.reverseCode
}

# Verify email HDV with code (forward OTP flow only; not for link-based reverse HDV)
Confirm-EvoHelpDeskVerificationEmail -Id 'HDV_GUID' -Code '123456'

# Verify SMS HDV with code (forward OTP flow only)
Confirm-EvoHelpDeskVerificationSms -Id 'HDV_GUID' -Code '654321'
```

---

### 4.11 Webhooks

```powershell
# Register a webhook subscription (secret is returned once — store it securely)
$webhook = New-EvoWebhook -Url 'https://partner.example.com/webhooks/hdv' `
    -Events 'hdv.challenge_sent','hdv.confirmed','hdv.denied','hdv.expired','hdv.code_matched','hdv.code_mismatch'
$webhook.secret   # save this; it cannot be retrieved again

# List subscriptions, or get one (secrets are never included)
Get-EvoWebhook
Get-EvoWebhook -Id $webhook.id

# Change the URL or events, or disable / re-enable
Set-EvoWebhook -Id $webhook.id -Url 'https://partner.example.com/webhooks/v2' -Events 'hdv.confirmed','hdv.denied'
Set-EvoWebhook -Id $webhook.id -Enabled $false
Set-EvoWebhook -Id $webhook.id -Enabled $true

# Send a signed test delivery and see the result
Test-EvoWebhook -Id $webhook.id

# Inspect the delivery log (last 30 days)
Get-EvoWebhookDelivery -WebhookId $webhook.id -Status failed -All

# Delete a subscription and its delivery log
Remove-EvoWebhook -Id $webhook.id
```

Every delivery carries these headers:

- `X-Evo-Event`: the event type
- `X-Evo-Delivery`: the delivery ID, the same on every retry
- `X-Evo-Timestamp`: Unix seconds when the attempt was signed
- `X-Evo-Signature-V2`: `sha256=<HMAC-SHA256 hex of "<timestamp>.<raw body>">`. Verify this one, and reject stale timestamps.
- `X-Evo-Signature`: `sha256=<HMAC-SHA256 hex of raw body>`, kept for existing integrations

Elevation request events need `canManageWebhook`:

- `elevation_request.created`: a request is waiting for someone to approve or deny it
- `elevation_request.resolved`: approved or denied, by a person, a rule, training mode or a category filter
- `elevation_request.cancelled`: cancelled because the endpoint has no EUE license

Their payload carries `elevationRequestId` and `tenantId`, which `Approve-EvoElevationRequest` and `Deny-EvoElevationRequest` take. Delivery is at-least-once, so deduplicate on `elevationRequestId` plus `event`.

```powershell
New-EvoWebhook -Url 'https://partner.example.com/webhooks/eue' `
    -Events 'elevation_request.created','elevation_request.resolved','elevation_request.cancelled'
```

Responses of 5xx, 408 or 429, timeouts and network errors are retried up to 6 attempts over about 10 hours. For reverse HDV, `hdv.challenge_sent` may include `reverseCode` when the user reaches the reverse readback step.

The webhook cmdlets need an API key with `canManageWebhook`. A key with only `canManageHelpDeskVerification` can manage `hdv.*` subscriptions.

---

### 4.12 Directory Users

```powershell
# List all users in a directory
Get-EvoDirectoryUser -DirectoryId 'DIRECTORY_GUID' -All

# Filter by user type
Get-EvoDirectoryUser -DirectoryId 'DIRECTORY_GUID' -Type synced

# Search users in directory
Get-EvoDirectoryUser -DirectoryId 'DIRECTORY_GUID' -Query 'john'
```

---

### 4.13 Local Admin Accounts

```powershell
# List all local admin accounts
Get-EvoLocalAdminAccount

# Get a specific local admin account
Get-EvoLocalAdminAccount -Id 'ACCOUNT_GUID'

# Filter by tenant and search
Get-EvoLocalAdminAccount -TenantIdList @('TENANT_GUID') -Query 'admin'

# Filter by computer IDs
Get-EvoLocalAdminAccount -ComputerIdList @('COMPUTER_GUID')

# Filter by enabled status
Get-EvoLocalAdminAccount -Enabled $true
```

#### Password Rotation Configuration

```powershell
# Create a scheduled password rotation config (rotates every 7 days)
New-EvoLocalAdminAccountPasswordRotationConfig -LocalAdminAccountId 'ACCOUNT_GUID' -RotationFrequency 7

# Create a disabled config
New-EvoLocalAdminAccountPasswordRotationConfig -LocalAdminAccountId 'ACCOUNT_GUID' -RotationFrequency 14 -Enabled $false

# Update rotation frequency
Set-EvoLocalAdminAccountPasswordRotationConfig -LocalAdminAccountId 'ACCOUNT_GUID' -RotationFrequency 14

# Disable password rotation
Set-EvoLocalAdminAccountPasswordRotationConfig -LocalAdminAccountId 'ACCOUNT_GUID' -Enabled $false
```

#### Immediate Password Rotation

```powershell
# Trigger immediate password rotation for one or more accounts
$rotation = New-EvoLocalAdminAccountPasswordRotation -LocalAdminAccountIdList @('ACCOUNT_GUID_1', 'ACCOUNT_GUID_2')

# Check async operation status
$operation = Get-EvoAsyncOperation -Id $rotation.operationId
$rotations = $operation.result.passwordRotations

# Get details of a specific password rotation
Get-EvoLocalAdminAccountPasswordRotation -Id $rotations[0].id
```

---

### 4.14 Health Check

```powershell
Test-EvoPartnerApiHealth
```

---

### 4.15 Notification Delivery Rules

These cmdlets need an API key with the **Manage Notification Configuration** permission.

```powershell
# Notification types you can configure, with the channels each allows
Get-EvoNotificationType -All

# Current rules for one type, or for every type
Get-EvoNotificationTypeRule -Key 'elevation.request_pending'
Get-EvoNotificationType -All | Get-EvoNotificationTypeRule

# Replace the rules: the list you send becomes the full list
$operation = Set-EvoNotificationTypeRule -Key 'elevation.request_pending' -Rule @(
    @{
        delivery_channel = 'email'
        recipient_spec   = @{ emails = @('soc@partner.example.com'); group_uuids = @('GROUP_ID') }
        tenant_scope     = @{ all_tenants = $true }
    }
)
Get-EvoAsyncOperation -Id $operation.operationId

# Turn a type off but keep its rules: read, change, pipe back
$current = Get-EvoNotificationTypeRule -Key 'elevation.request_pending'
$current.enabled = $false
$current | Set-EvoNotificationTypeRule

# Remove every rule
Set-EvoNotificationTypeRule -Key 'elevation.request_pending' -ClearRules
```

- Sending no rules deletes them all, so `Set-EvoNotificationTypeRule` requires `-Rule` or `-ClearRules`.
- Changes are applied asynchronously. Poll the returned operation with `Get-EvoAsyncOperation`, then read the result with `Get-EvoNotificationTypeRule`. The last request processed wins.
- Recipients use the same ids as the rest of the API: user, group and role ids, role group ids, and tenant ids in `tenant_scope.tenant_ids`.
- `Get-EvoNotificationTypeRule` leaves out recipients and tenants that were deleted or deactivated since a rule was saved, because the API refuses them on save. A rule with none left can't be saved and notifies nobody, so it is left out with a warning.

---

## 5. MSP Scenario Examples

### 5.1 Onboard a new tenant end-to-end

1. **Create tenant**

   ```powershell
   $tenant = New-EvoTenant -Name 'customer-01'
   ```

2. **Create Evo Cloud Directory** (Only if you are not using AzureAD, LDAP, Google Workspace directory)

   ```powershell
   $dir = New-EvoDirectory -Name 'Customer-01-Directory' -TenantId $tenant.id
   ```

3. **Import users from CSV & create them**

   ```powershell
   Import-Csv .\customer01-users.csv | New-EvoUserBulk
   ```

4. **Assign licenses (per tenant or globally)**

   ```powershell
   $license = Get-EvoLicense -Id 'LICENSE_GUID'
   $userIds = Get-EvoUser -All | Where-Object { $_.directory.id -eq $dir.id } | Select-Object -ExpandProperty id
   Add-EvoLicenseAssignment -LicenseId $license.id -UserIdList $userIds
   ```

5. **Grant tenant access**

   ```powershell
   Add-EvoTenantAccess -TenantId $tenant.id -UserIdList $userIds
   ```

6. **Send welcome emails**

   ```powershell
   $userIds | Send-EvoUserWelcomeEmail
   ```

---
