# SharePoint On-Prem to Logic Apps Event-Driven POC

This POC replaces polling-based SharePoint on-prem triggers with an event-driven pattern:

1. SharePoint on-prem event receiver/custom publisher raises item-created/modified events.
2. Publisher sends messages to Azure Service Bus queue.
3. Logic App Standard consumes queue messages with a Service Bus peek-lock trigger.
4. Downstream business processing runs from Logic App actions.

## Why this solves the issue

The original design depended on a polling trigger through the on-prem data gateway. In this model, connector behavior can override the configured polling interval. The result observed in production was hourly polling despite lower configured intervals.

This POC removes that dependency by pushing events immediately from on-prem to Service Bus, giving predictable latency and queue-based resiliency (retry, DLQ, buffering).

## Repository layout

```text
infra/                         # Bicep IaC for Azure resources
logicapp/                      # Logic App Standard files
publisher/                     # C# mock publisher (replace with real SharePoint event receiver)
tests/                         # E2E test scripts
diagrams/                      # Mermaid architecture + optional PNG output
scripts/                       # Deployment helper script
```

## Prerequisites

- Azure CLI logged in (`az login`)
- .NET SDK 8+
- PowerShell 7+ or Windows PowerShell
- RBAC permissions to create resource groups, role assignments, and deploy resources

## 1) Deploy infrastructure

```powershell
cd .\sharepoint-event-driven-poc
.\scripts\deploy.ps1 -Location eastus -EnvironmentName dev01
```

This script creates:

- Resource group
- Log Analytics workspace
- Application Insights
- Service Bus namespace + queue (`sp-events`)
- App Service Plan (Workflow Standard)
- Storage account
- Logic App Standard app
- App settings for Service Bus connection

## 2) Build and run mock publisher

```powershell
dotnet restore .\publisher\SharePointEventPublisherMock\SharePointEventPublisherMock.csproj
dotnet build .\publisher\SharePointEventPublisherMock\SharePointEventPublisherMock.csproj -c Release
```

Set runtime environment variables from deployment output:

```powershell
$env:SERVICEBUS__FULLYQUALIFIEDNAMESPACE="<namespace>.servicebus.windows.net"
$env:SERVICEBUS__QUEUENAME="sp-events"

# Option A (for local test): Azure CLI credential
$env:AUTH__MODE="AzureCli"

# Option B (for app registration + certificate in production)
# $env:AUTH__MODE="ClientCertificate"
# $env:AUTH__TENANTID="<tenant-guid>"
# $env:AUTH__CLIENTID="<app-client-id>"
# $env:AUTH__CERTIFICATEPATH="C:\certs\publisher.pfx"
# $env:AUTH__CERTIFICATEPASSWORD="<password>"

dotnet run --project .\publisher\SharePointEventPublisherMock\SharePointEventPublisherMock.csproj -- --mode mock --count 5 --delaySeconds 2
```

## 3) End-to-end tests

Run:

```powershell
.\tests\run-e2e.ps1 -ResourceGroupName <rg-name> -LogicAppName <logicapp-name> -ServiceBusNamespace <sb-namespace> -QueueName sp-events
```

The script executes:

1. Create event message test
2. Modify event message test
3. Poison/failure test and DLQ check

## 4) Architecture diagram

Mermaid source:

- `.\diagrams\architecture.mmd`

Optional render:

```powershell
.\scripts\render-diagram.ps1
```

If Mermaid CLI is installed, it outputs:

- `.\diagrams\architecture.png`

## Config-driven onboarding for many lists

Use:

- `publisher\SharePointEventPublisherMock\list-onboarding.sample.json`

Pattern:

- Register receiver scope by `list`, `web`, or `listTemplate`.
- Map list/site identities to workflow route metadata.
- Use this config in deployment automation to onboard large list counts without per-list manual setup.

## Production hardening checklist

1. Use Entra app registration + certificate credential for publisher.
2. Assign only `Azure Service Bus Data Sender` to publisher principal.
3. Enable private endpoints for Service Bus and Logic App storage dependencies where feasible.
4. Centralize diagnostics in Log Analytics and enable alert rules for DLQ growth, trigger failures, and processing latency.
5. Add idempotency keys in payload and enforce dedupe in downstream processing.

## Environment caveat observed in this run

If your tenant enforces storage controls such as `publicNetworkAccess=Disabled` and `allowSharedKeyAccess=false`, Logic App Standard runtime may fail to start unless you also implement private networking and supported identity-based storage configuration for runtime/content. In such environments, validate storage/network prerequisites before deployment.
