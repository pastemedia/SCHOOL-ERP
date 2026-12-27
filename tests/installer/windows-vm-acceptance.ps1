<#
.SYNOPSIS
    Clean Windows 11 VM acceptance verifier for Omega School ERP Server installation.
.DESCRIPTION
    Checks Windows service states (OmegaSchoolDB, OmegaSchoolAPI), confirms PostgreSQL is
    bound strictly to loopback (127.0.0.1 / ::1), verifies API readiness health probe,
    checks Windows Firewall rules, and optionally validates post-uninstall data retention.
#>
[CmdletBinding()]
param(
    [string]$ApiBaseUrl = "http://127.0.0.1:54800",
    [int]$DbPort = 54832,
    [string]$DataRoot = "$env:ProgramData\Omega\SchoolERP",
    [switch]$PostUninstallCheck
)

$ErrorActionPreference = "Stop"
$failures = @()

function Assert-Check {
    param([string]$Name, [bool]$Condition, [string]$Detail)
    if ($Condition) {
        Write-Host "[PASS] $Name - $Detail" -ForegroundColor Green
    } else {
        Write-Host "[FAIL] $Name - $Detail" -ForegroundColor Red
        $script:failures += "$Name: $Detail"
    }
}

if ($PostUninstallCheck) {
    $dbDir = Join-Path $DataRoot "db"
    $filesDir = Join-Path $DataRoot "files"
    Assert-Check "DataRootPreserved" (Test-Path $DataRoot) "Path=$DataRoot"
    Assert-Check "DatabaseDirPreserved" (Test-Path $dbDir) "Path=$dbDir"
    Assert-Check "FilesDirPreserved" (Test-Path $filesDir) "Path=$filesDir"
} else {
    # 1. Windows service state
    foreach ($svcName in @("OmegaSchoolDB", "OmegaSchoolAPI")) {
        $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
        Assert-Check "Service:$svcName" ($null -ne $svc -and $svc.Status -eq "Running") (
            if ($null -eq $svc) { "Service not installed" } else { "Status=$($svc.Status), StartType=$($svc.StartType)" }
        )
    }

    # 2. PostgreSQL loopback-only binding check (never 0.0.0.0 / ::)
    $pgListeners = Get-NetTCPConnection -State Listen -LocalPort $DbPort -ErrorAction SilentlyContinue
    $hasPgListener = $null -ne $pgListeners -and $pgListeners.Count -gt 0
    $exposedAddrs = @($pgListeners | Where-Object { $_.LocalAddress -notin @("127.0.0.1", "::1") })
    Assert-Check "PostgresLoopbackOnly" ($hasPgListener -and $exposedAddrs.Count -eq 0) (
        if (-not $hasPgListener) { "No listener on port $DbPort" }
        elseif ($exposedAddrs.Count -gt 0) { "Exposed on: $($exposedAddrs.LocalAddress -join ', ')" }
        else { "Bound exclusively to loopback on port $DbPort" }
    )

    # 3. API readiness probe
    try {
        $resp = Invoke-RestMethod -Uri "$ApiBaseUrl/api/v1/health/ready" -TimeoutSec 10
        Assert-Check "ApiHealthReady" ($resp.status -eq "ready" -and $resp.database -eq "up") "status=$($resp.status), db=$($resp.database)"
    } catch {
        Assert-Check "ApiHealthReady" $false $_.Exception.Message
    }

    # 4. Windows Firewall rule exists and scopes API (never PostgreSQL)
    $fwApi = Get-NetFirewallRule -DisplayName "*OmegaSchool*" -ErrorAction SilentlyContinue
    Assert-Check "FirewallRulePresent" ($null -ne $fwApi) "Count=$(@($fwApi).Count)"
    $fwDbLeak = Get-NetFirewallPortFilter -Protocol TCP -ErrorAction SilentlyContinue |
        Where-Object { $_.LocalPort -eq "$DbPort" }
    Assert-Check "NoPostgresFirewallRule" ($null -eq $fwDbLeak -or @($fwDbLeak).Count -eq 0) "DB port $DbPort must not have inbound firewall rules"

    # 5. Data root exists
    Assert-Check "DataRootExists" (Test-Path $DataRoot) "Path=$DataRoot"
}

if ($failures.Count -gt 0) {
    Write-Error "Windows VM acceptance failed ($($failures.Count) checks)."
    exit 1
}

Write-Host "All Windows VM acceptance checks passed." -ForegroundColor Cyan
exit 0
