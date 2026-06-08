#################################################
# HelloID-Conn-Prov-Target-Compasser-Employee-Update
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
    # Verify if [accountReference] has a value
    if ([string]::IsNullOrEmpty($($actionContext.References.Account))) {
        throw 'The account reference could not be found'
    }

    # Account object is built in fieldMapping and available in actionContext.Data
    # Sets null value's to an empty string. This is used for the comparison later in the script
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

    if ($actionContext.Data.PSObject.Properties.Name -notContains 'project_ids' ) {
        throw "The connector requires a 'project_ids' property in the FieldMapping"
    }
    $actionContext.Data.project_ids = @($projects | Select-Object -Unique)
    $outputContext.Data.project_ids = @($projects | Select-Object -Unique)


    Write-Information 'Verifying if a Compasser-Employee account exists'
    $splatGetUserParams = @{
        Uri         = "$($actionContext.Configuration.BaseUrl)/oauth2/v1/resource/users/$($actionContext.References.Account)"
        Method      = 'GET'
        Headers     = $headers
        ContentType = 'application/json'
    }
    $correlatedAccount = (Invoke-RestMethod @splatGetUserParams).users

    if ($null -ne $correlatedAccount) {
        $outputContext.PreviousData = $correlatedAccount | ConvertTo-HelloIDAccountObject
        # Always compare the account against the current account in target system
        $splatCompareProperties = @{
            ReferenceObject  = @($correlatedAccount.PSObject.Properties)
            DifferenceObject = @(($actionContext.Data | Select-Object * -ExcludeProperty project_ids).PSObject.Properties)
        }

        $splatCompareProjectIds = @{
            ReferenceObject  = @($correlatedAccount.projects.id)
            DifferenceObject = @($actionContext.Data.project_ids)
        }
        if ($null -eq $correlatedAccount.projects.id) {
            $splatCompareProjectIds.ReferenceObject = @()
        }

        if ($null -eq $actionContext.Data.project_ids) {
            $splatCompareProjectIds.DifferenceObject = @()
        }
        $propertiesChanged = $null
        $propertiesChanged = (Compare-Object @splatCompareProperties -PassThru).Where({ $_.SideIndicator -eq '=>' })
        $projectIdsChanged = (Compare-Object @splatCompareProjectIds)

        if ($projectIdsChanged) {
            $propertiesChanged += [PSCustomObject]@{
                name  = 'project_ids'
                value = $actionContext.Data.project_ids
            }
        }

        if ($propertiesChanged) {
            $lifecycleProcess = 'UpdateAccount'
        }
        else {
            $lifecycleProcess = 'NoChanges'
        }
    }
    else {
        $lifecycleProcess = 'NotFound'
    }

    # Process
    switch ($lifecycleProcess) {
        'UpdateAccount' {
            Write-Information "Account property(s) required to update: [$($propertiesChanged.name -join ',')]"
            $body = @{}
            foreach ($property in $propertiesChanged) {
                if ($property.name -eq "project_ids") {
                    $body["$($property.name)"] = @($property.value)
                }
                else {
                    $body["$($property.name)"] = "$($property.value)"
                }
            }

            $splatUpdateParams = @{
                Uri         = "$($actionContext.Configuration.BaseUrl)/oauth2/v1/resource/users/$($actionContext.References.Account)"
                Method      = 'PUT'
                Headers     = $headers
                ContentType = 'application/json'
                Body        = $body | ConvertTo-Json
            }

            if (-not($actionContext.DryRun -eq $true)) {
                Write-Information "Updating Compasser-Employee account with accountReference: [$($actionContext.References.Account)]"
                $responseUpdate = Invoke-RestMethod @splatUpdateParams
                $outputContext.Data = $responseUpdate | ConvertTo-HelloIDAccountObject
            }
            else {
                Write-Information "[DryRun] Update Compasser-Employee account with accountReference: [$($actionContext.References.Account)], will be executed during enforcement"
            }

            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Update account was successful, Account property(s) updated: [$($propertiesChanged.name -join ',')]"
                    IsError = $false
                })
            break
        }

        'NoChanges' {
            Write-Information "No changes to Compasser-Employee account with accountReference: [$($actionContext.References.Account)]"
            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "No changes to Compasser-Employee account with accountReference: [$($actionContext.References.Account)]"
                    IsError = $false
                })
            break
        }

        'NotFound' {
            Write-Information "Compasser-Employee account: [$($actionContext.References.Account)] could not be found, indicating that it may have been deleted"
            $outputContext.Success = $false
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Compasser-Employee account: [$($actionContext.References.Account)] could not be found, indicating that it may have been deleted"
                    IsError = $true
                })
            break
        }
    }
}
catch {
    $outputContext.Success = $false
    $ex = $PSItem
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-Compasser-EmployeeError -ErrorObject $ex
        $auditLogMessage = "Could not update Compasser-Employee account: [$($actionContext.References.Account)]. Error: $($errorObj.FriendlyMessage)"
        Write-Warning "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
    }
    else {
        $auditLogMessage = "Could not update Compasser-Employee account: [$($actionContext.References.Account)]. Error: $($ex.Exception.Message)"
        Write-Warning "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    }
    $outputContext.AuditLogs.Add([PSCustomObject]@{
            Message = $auditLogMessage
            IsError = $true
        })
}
