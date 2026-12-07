param(
    [Parameter(Mandatory = $false)]
    [string]$Location = "eastus",

    [Parameter(Mandatory = $false)]
    [string]$EnvironmentName = "dev01",

    [Parameter(Mandatory = $false)]
    [string]$ServiceBusQueueName = "sp-events",

    [Parameter(Mandatory = $false)]
    [string]$PublisherPrincipalObjectId = ""
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$root = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
Set-Location $root

$subscriptionId = az account show --query id -o tsv
if (-not $subscriptionId) {
    throw "Azure CLI is not logged in. Run: az login"
}

$rgName = "rg-sp-evpoc-$EnvironmentName"
Write-Host "Creating resource group $rgName in $Location"
az group create --name $rgName --location $Location --only-show-errors | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Failed to create resource group." }

$deploymentName = "dep-$(Get-Date -Format 'yyyyMMddHHmmss')"
Write-Host "Deploying infrastructure ($deploymentName)"
$deploymentResult = az deployment group create `
    --name $deploymentName `
    --resource-group $rgName `
    --template-file ".\infra\main.bicep" `
    --parameters environmentName=$EnvironmentName location=$Location serviceBusQueueName=$ServiceBusQueueName publisherPrincipalObjectId=$PublisherPrincipalObjectId `
    --query properties.outputs `
    --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or -not $deploymentResult) { throw "Infrastructure deployment failed." }

$logicAppName = $deploymentResult.logicAppName.value
$serviceBusNamespace = $deploymentResult.serviceBusNamespaceName.value
$queueName = $deploymentResult.serviceBusQueueName.value

Write-Host "Reading Service Bus connection string from namespace authorization rule"
$sbConnectionString = az servicebus namespace authorization-rule keys list `
    --resource-group $rgName `
    --namespace-name $serviceBusNamespace `
    --name RootManageSharedAccessKey `
    --query primaryConnectionString -o tsv
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($sbConnectionString)) { throw "Failed to resolve Service Bus connection string." }

Write-Host "Setting Logic App application settings"
az webapp config appsettings set `
    --resource-group $rgName `
    --name $logicAppName `
    --settings ServiceBusConnectionString="$sbConnectionString" ServiceBusQueueName="$queueName" `
    --only-show-errors | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Failed to apply Logic App settings." }

$zipPath = Join-Path $env:TEMP "logicapp-$logicAppName.zip"
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Compress-Archive -Path ".\logicapp\*" -DestinationPath $zipPath -Force

Write-Host "Deploying Logic App workflow package"
az webapp deployment source config-zip `
    --resource-group $rgName `
    --name $logicAppName `
    --src $zipPath `
    --only-show-errors | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Failed to deploy Logic App package." }

Write-Host "Deployment complete."
Write-Host "Resource Group: $rgName"
Write-Host "Logic App:      $logicAppName"
Write-Host "Service Bus:    $serviceBusNamespace"
Write-Host "Queue:          $queueName"
