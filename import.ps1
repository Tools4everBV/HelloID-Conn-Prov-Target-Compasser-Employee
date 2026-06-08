#################################################
# HelloID-Conn-Prov-Target-Compasser-Employee-Import
# PowerShell V2
#################################################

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

function ConvertTo-HelloIDImportAccountObject {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]
        $InputObject
    )
    process {
        $returnObject = $InputObject | Select-Object -Property $actionContext.ImportFields
        if ($actionContext.ImportFields -contains 'project_ids') {

            if ($null -ne $InputObject.projects.id) {
                $returnObject.project_ids = @($InputObject.projects.id)
            }
        }
        return $returnObject
    }
}
#endregion

try {
    Write-Information 'Starting Compasser-Employee account entitlement import'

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

    $pageSize = 100
    $pageNumber = 1  # Not sure what the start index is. Assuming it's 1, but it could be 0. (Also check while condition when it needs to be changed to 1)
    do {
        $splatImportAccountParams = @{
            Uri     = "$($actionContext.Configuration.BaseUrl)/oauth2/v1/resource/users?page=$($pageNumber)&page_size=$($pageSize)"
            Method  = 'GET'
            Headers = $headers
        }
        $response = Invoke-RestMethod @splatImportAccountParams
        foreach ($importedAccount in $response.Users) {
            $data = $importedAccount | ConvertTo-HelloIDImportAccountObject

            # Make sure the displayName has a value
            $displayName = "$($importedAccount.firstname) $($importedAccount.lastname)".trim()
            if ([string]::IsNullOrEmpty($displayName)) {
                $displayName = $importedAccount.id
            }

            # Set Enabled based on importedAccount status
            $isEnabled = $false
            if ($importedAccount.status -eq 'Active') {
                $isEnabled = $true
            }

            # Make sure the userName has a value
            $username = "$($importedAccount.remindoconnect_code)"
            if ([string]::IsNullOrWhiteSpace($importedAccount.remindoconnect_code)) {
                $username = "$($importedAccount.id)"
            }

            Write-Output @{
                AccountReference = $importedAccount.id
                DisplayName      = $displayName
                UserName         = $username
                Enabled          = $isEnabled
                Data             = $data
            }
        }
        $pageNumber++
    } while ($pageNumber -le $response.total_pages)
    Write-Information 'Compasser-Employee account entitlement import completed'
}
catch {
    $ex = $PSItem
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-Compasser-EmployeeError -ErrorObject $ex
        Write-Warning "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
        Write-Error "Could not import Compasser-Employee account entitlements. Error: $($errorObj.FriendlyMessage)"
    }
    else {
        Write-Warning "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
        Write-Error "Could not import Compasser-Employee account entitlements. Error: $($ex.Exception.Message)"
    }
}
