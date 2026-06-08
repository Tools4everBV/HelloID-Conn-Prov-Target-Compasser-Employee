##################################################
# HelloID-Conn-Prov-Target-Compasser-Employee-Disable
# PowerShell V2
##################################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

#region functions
function Resolve-Compasser-EmployeeError {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $ErrorObject
    )
    process {
        $httpErrorObj = [PSCustomObject]@{
            ScriptLineNumber = $ErrorObject.InvocationInfo.ScriptLineNumber
            Line             = $ErrorObject.InvocationInfo.Line
            ErrorDetails     = $ErrorObject.Exception.Message
            FriendlyMessage  = $ErrorObject.Exception.Message
        }
        if (-not [string]::IsNullOrEmpty($ErrorObject.ErrorDetails.Message)) {
            $httpErrorObj.ErrorDetails = $ErrorObject.ErrorDetails.Message
        }
        elseif ($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException') {
            if ($null -ne $ErrorObject.Exception.Response) {
                $streamReaderResponse = [System.IO.StreamReader]::new($ErrorObject.Exception.Response.GetResponseStream()).ReadToEnd()
                if (-not [string]::IsNullOrEmpty($streamReaderResponse)) {
                    $httpErrorObj.ErrorDetails = $streamReaderResponse
                }
            }
        }
        try {
            $errorDetailsObject = ($httpErrorObj.ErrorDetails | ConvertFrom-Json)
            if ($errorDetailsObject.error_description) {
                $httpErrorObj.FriendlyMessage = $errorDetailsObject.error_description
            }
            else {
                $httpErrorObj.FriendlyMessage = $httpErrorObj.ErrorDetails
            }
        }
        catch {
            $httpErrorObj.FriendlyMessage = $httpErrorObj.ErrorDetails
            Write-Warning $_.Exception.Message
        }
        Write-Output $httpErrorObj
    }
}
#endregion

try {
    # Verify if [accountReference] has a value
    if ([string]::IsNullOrEmpty($($actionContext.References.Account))) {
        throw 'The account reference could not be found'
    }

    # Get access token
    $tokenHeaders = @{
        'Content-Type' = 'application/x-www-form-urlencoded'
    }
    $body = "client_secret=$($actionContext.Configuration.clientSecret)&grant_type=client_credentials&client_id=$($actionContext.Configuration.clientId)"
    $tokenResponse = Invoke-RestMethod "$($actionContext.Configuration.baseUrl)/oauth2/token" -Method 'POST' -Headers $tokenHeaders -Body $body

    $headers = @{
        Accept        = 'application/json; charset=utf-8'
        Authorization = 'Bearer ' + $($tokenResponse.access_token)
    }

    Write-Information 'Verifying if a Compasser-Employee account exists'

    $splatGetUserParams = @{
        Uri     = "$($actionContext.Configuration.BaseUrl)/oauth2/v1/resource/users/$($actionContext.References.Account)"
        Method  = 'GET'
        Headers = $headers
    }

    try {
        $correlatedAccount = Invoke-RestMethod @splatGetUserParams
        $lifecycleProcess = 'DisableAccount'
    }
    catch {
        $errorObj = Resolve-Compasser-EmployeeError -ErrorObject $_
        if ($errorObj.FriendlyMessage -match 'not found') {
            $lifecycleProcess = 'NotFound'
        }
        else {
            throw $_
        }
    }

    # Process
    switch ($lifecycleProcess) {
        'DisableAccount' {
            $splatDisableParams = @{
                Uri         = "$($actionContext.Configuration.BaseUrl)/oauth2/v1/resource/users/$($actionContext.References.Account)"
                Method      = 'PUT'
                Headers     = $headers
                ContentType = 'application/json'
                Body        = '{"status": "inactive"}'
            }
            if (-not($actionContext.DryRun -eq $true)) {
                Write-Information "Disabling Compasser-Employee account with accountReference: [$($actionContext.References.Account)]"

                $null = Invoke-RestMethod @splatDisableParams
            }
            else {
                Write-Information "[DryRun] Disable Compasser-Employee account with accountReference: [$($actionContext.References.Account)], will be executed during enforcement"
            }

            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Disable account: [$($actionContext.References.Account)] was successful. Action initiated by: [$($actionContext.Origin)]"
                    IsError = $false
                })
            break
        }

        'NotFound' {
            Write-Information "Compasser-Employee account: [$($actionContext.References.Account)] not found. Possibly already deleted"
            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Compasser-Employee account: [$($actionContext.References.Account)] not found. Possibly already deleted. Action initiated by: [$($actionContext.Origin)]"
                    IsError = $false
                })
            break
        }
    }
}
catch {
    $outputContext.success = $false
    $ex = $PSItem
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-Compasser-EmployeeError -ErrorObject $ex
        $auditLogMessage = "Could not disable Compasser-Employee account: [$($actionContext.References.Account)]. Error: $($errorObj.FriendlyMessage). Action initiated by: [$($actionContext.Origin)]"
        Write-Warning "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
    }
    else {
        $auditLogMessage = "Could not disable Compasser-Employee account: [$($actionContext.References.Account)]. Error: $($_.Exception.Message). Action initiated by: [$($actionContext.Origin)]"
        Write-Warning "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    }
    $outputContext.AuditLogs.Add([PSCustomObject]@{
            Message = $auditLogMessage
            IsError = $true
        })
}