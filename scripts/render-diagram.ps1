param(
    [Parameter(Mandatory = $false)]
    [string]$InputFile = ".\diagrams\architecture.mmd",
    [Parameter(Mandatory = $false)]
    [string]$OutputFile = ".\diagrams\architecture.png"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

try {
    $null = Get-Command mmdc -ErrorAction Stop
}
catch {
    Write-Host "Mermaid CLI not found. Install with: npm install -g @mermaid-js/mermaid-cli"
    throw
}

mmdc -i $InputFile -o $OutputFile -t default -b transparent
Write-Host "Rendered: $OutputFile"
