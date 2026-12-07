param(
    [Parameter(Mandatory = $true)]
    [string]$ServiceBusNamespace,
    [Parameter(Mandatory = $false)]
    [string]$QueueName = "sp-events",
    [Parameter(Mandatory = $false)]
    [ValidateSet("ItemCreated", "ItemModified")]
    [string]$EventType = "ItemCreated",
    [Parameter(Mandatory = $false)]
    [int]$ItemId = 1
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$proj = Join-Path $root "publisher\SharePointEventPublisherMock\SharePointEventPublisherMock.csproj"

$env:SERVICEBUS__FULLYQUALIFIEDNAMESPACE = "$ServiceBusNamespace.servicebus.windows.net"
$env:SERVICEBUS__QUEUENAME = $QueueName
$env:AUTH__MODE = "AzureCli"

dotnet run --project $proj -- --mode mock --count 1 --delaySeconds 0 | Out-Host
