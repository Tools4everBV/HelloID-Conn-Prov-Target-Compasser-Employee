#################################################
# HelloID-Conn-Prov-Target-Compasser-Employee-Create
# PowerShell V2
#################################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

# Script Mapping
$projectIdsLookupValue = { $_.CostCenter.Name }

$projectMappingTable = @{
    "Standaard kostenplaats '000002'" = 1001
    "Sales"                           = 2001
    "Development"                     = 3001
}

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

function ConvertTo-HelloIDAccountObject {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]
        $InputObject
    )
    process {
        $returnObject = $InputObject | Select-Object -Property $outputContext.Data.PSObject.Properties.Name
        if ($outputContext.Data.PSObject.Properties.Name -contains 'project_ids') {

            if ($null -ne $InputObject.projects.id) {
                $returnObject.project_ids = @($InputObject.projects.id)
            }
        }
        return $returnObject
    }
}
#endregion

try {
    # Initial Assignments
    $outputContext.AccountReference = 'Currently not available'

    # Sets null value's to an empty string for API compatibility
    $actionContext.Data.PSObject.Properties | ForEach-Object { if ($null -eq $_.value) { $_.value = '' } }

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

    [array]$contractsInScope = $personContext.Person.Contracts | Where-Object { $_.Context.InConditions -eq $true -or $actionContext.DryRun -eq $true }
    if ($null -eq $contractsInScope) {
        throw 'No contracts in scope'
    }


    # Validate correlation configuration
    if ($actionContext.CorrelationConfiguration.Enabled) {
        $correlationField = $actionContext.CorrelationConfiguration.AccountField
        $correlationValue = $actionContext.CorrelationConfiguration.PersonFieldValue

        if ([string]::IsNullOrEmpty($($correlationField))) {
            throw 'Correlation is enabled but not configured correctly'
        }
        if ([string]::IsNullOrEmpty($($correlationValue))) {
            throw 'Correlation is enabled but [accountFieldValue] is empty. Please make sure it is correctly mapped'
        }

        # Determine if a user needs to be [created] or [correlated]
        Write-Information "Verifying if a Compasser-Employee account exists where $correlationField is: [$correlationValue]"

        $splatGetUserParams = @{
            Uri         = "$($actionContext.Configuration.BaseUrl)/oauth2/v1/resource/users?filter[remote_id]=$($actionContext.Data.remote_id)"
            Method      = 'GET'
            Headers     = $headers
            ContentType = 'application/json'
        }
        $responseUser = Invoke-RestMethod @splatGetUserParams

        if (($responseUser.users | Measure-Object).Count -eq 1) {
            $correlatedAccount = $responseUser.users | Select-Object -First 1
        }
        elseif (($responseUser.users | Measure-Object).Count -gt 1) {
            throw "Multiple accounts found for person where $correlationField is: [$correlationValue]"
        }
        else {
            $correlatedAccount = $null
        }
    }

    if ($null -eq $correlatedAccount) {
        $lifecycleProcess = 'CreateAccount'

        if ((($contractsInScope | Select-Object $projectIdsLookupValue).$projectIdsLookupValue | Measure-Object).count -ne $contractsInScope.count) {
            Write-Verbose "Not all contracts hold a value with the Contract Property [$projectIdsLookupValue]. Verify the Contract Property or your source mapping." -Verbose
            throw  "Not all contracts hold a value with the Contract Property [$projectIdsLookupValue]. Verify the Contract Property or your source mapping."
        }

        $locationMapping = ($contractsInScope | Select-Object  $projectIdsLookupValue).$projectIdsLookupValue
        $projects = [System.Collections.Generic.List[System.Object]]::new()
        foreach ($project in $locationMapping) {
            if ($null -eq $projectMappingTable[$project]) {
                throw "the contract property [$($projectIdsLookupValue)] with value [$($project)] is not found in the projects mapping"
            }
            $projects.Add($projectMappingTable[$project])
        }
        if ($actionContext.Data.PSObject.Properties.Name -notcontains 'project_ids' ) {
            throw "The connector requires a 'project_ids' property in the FieldMapping"
        }
        $actionContext.Data.project_ids = $projects
    }
    else {
        $lifecycleProcess = 'CorrelateAccount'
    }

    # Process
    switch ($lifecycleProcess) {
        'CreateAccount' {
            $splatCreateParams = @{
                Uri         = "$($actionContext.Configuration.BaseUrl)/oauth2/v1/resource/users"
                Method      = 'POST'
                Headers     = $headers
                Body        = $actionContext.Data | ConvertTo-Json
                ContentType = 'application/json; charset=utf-8'
            }

            if (-not($actionContext.DryRun -eq $true)) {
                Write-Information 'Creating and correlating Compasser-Employee account'
                $createdAccount = Invoke-RestMethod @splatCreateParams

                # Result is an url with at the end the user id, replacing everything before the last slash with nothing results in only the user id.
                $accountReference = $createdAccount.location -replace '.*/'

                if ($outputContext.Data.PSObject.Properties.Name -contains 'id') {
                    $outputContext.Data.id = $accountReference
                }
                $outputContext.AccountReference = $accountReference
            }
            else {
                Write-Information '[DryRun] Create and correlate Compasser-Employee account, will be executed during enforcement'
            }
            $auditLogMessage = "Create account was successful. AccountReference is: [$($outputContext.AccountReference)]"
            break
        }

        'CorrelateAccount' {
            Write-Information 'Correlating Compasser-Employee account'
            $outputContext.Data = $correlatedAccount | ConvertTo-HelloIDAccountObject
            $outputContext.AccountReference = $correlatedAccount.id
            $outputContext.AccountCorrelated = $true
            $auditLogMessage = "Correlated account: [$($outputContext.AccountReference)] on field: [$($correlationField)] with value: [$($correlationValue)]"
            break
        }
    }

    $outputContext.success = $true
    $outputContext.AuditLogs.Add([PSCustomObject]@{
            Action  = $lifecycleProcess
            Message = $auditLogMessage
            IsError = $false
        })
}
catch {
    $outputContext.success = $false
    $ex = $PSItem
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-Compasser-EmployeeError -ErrorObject $ex
        $auditLogMessage = "Could not create or correlate Compasser-Employee account. Error: $($errorObj.FriendlyMessage)"
        Write-Warning "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
    }
    else {
        $auditLogMessage = "Could not create or correlate Compasser-Employee account. Error: $($ex.Exception.Message)"
        Write-Warning "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    }
    $outputContext.AuditLogs.Add([PSCustomObject]@{
            Message = $auditLogMessage
            IsError = $true
        })
}
