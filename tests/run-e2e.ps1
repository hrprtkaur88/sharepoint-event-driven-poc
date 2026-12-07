param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,
    [Parameter(Mandatory = $true)]
    [string]$LogicAppName,
    [Parameter(Mandatory = $true)]
    [string]$ServiceBusNamespace,
    [Parameter(Mandatory = $false)]
    [string]$QueueName = "sp-events"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$root = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$publisherProj = Join-Path $root "publisher\SharePointEventPublisherMock\SharePointEventPublisherMock.csproj"

Write-Host "=== E2E Test 1: create event ==="
$env:SERVICEBUS__FULLYQUALIFIEDNAMESPACE = "$ServiceBusNamespace.servicebus.windows.net"
$env:SERVICEBUS__QUEUENAME = $QueueName
$env:AUTH__MODE = "AzureCli"
dotnet run --project $publisherProj -- --mode mock --count 1 --delaySeconds 0 | Out-Host
Start-Sleep -Seconds 20

Write-Host "=== E2E Test 2: modify event ==="
dotnet run --project $publisherProj -- --mode mock --count 2 --delaySeconds 1 | Out-Host
Start-Sleep -Seconds 20

Write-Host "=== E2E Test 3: failure path / DLQ ==="
dotnet run --project $publisherProj -- --mode mock --count 1 --invalid true | Out-Host
Start-Sleep -Seconds 45

$runtimeUrl = "https://$LogicAppName.azurewebsites.net"
Write-Host "Logic App endpoint: $runtimeUrl"

$queueMetrics = az servicebus queue show `
  --resource-group $ResourceGroupName `
  --namespace-name $ServiceBusNamespace `
  --name $QueueName `
  --query "{activeMessageCount:countDetails.activeMessageCount,deadLetterMessageCount:countDetails.deadLetterMessageCount}" `
  -o json

Write-Host "Service Bus queue counts:"
Write-Host $queueMetrics

Write-Host "Recent Logic App workflow run status (best-effort):"
az monitor app-insights events show `
  --app $LogicAppName `
  --resource-group $ResourceGroupName `
  --type traces `
  --offset 1h `
  --only-show-errors `
  -o table
