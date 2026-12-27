<#
.SYNOPSIS
    Automated backup integrity check and clean PostgreSQL restore drill for Omega School ERP.
.DESCRIPTION
    Matches docs/operations/BACKUP_RECOVERY_RUNBOOK.md. Verifies a backup bundle SHA-256
    sidecar using OmegaSchool.Recovery.exe and restores a dump into a disposable test database,
    then verifies table counts and drops the disposable database.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$BundlePath,
    [string]$DumpPath = "",
    [string]$RecoveryExe = "$env:ProgramFiles\Omega\SchoolERP\recovery\OmegaSchool.Recovery.exe",
    [string]$PgHost = "127.0.0.1",
    [int]$PgPort = 54832,
    [string]$PgUser = "postgres",
    [string]$TempDatabase = "omega_restore_drill_tmp"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $BundlePath)) {
    throw "Backup bundle not found: $BundlePath"
}

if (Test-Path $RecoveryExe) {
    Write-Host "Verifying sidecar checksum with OmegaSchool.Recovery..." -ForegroundColor Cyan
    & $RecoveryExe --bundle $BundlePath
    if ($LASTEXITCODE -ne 0) {
        throw "Recovery checksum verification failed with exit code $LASTEXITCODE."
    }
} else {
    $sidecar = "$BundlePath.sha256"
    if (-not (Test-Path $sidecar)) { throw "Sidecar checksum missing: $sidecar" }
    $expected = (Get-Content $sidecar -Raw).Split(" ", [StringSplitOptions]::RemoveEmptyEntries)[0]
    $actual = (Get-FileHash $BundlePath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($expected.ToLowerInvariant() -ne $actual) {
        throw "SHA-256 mismatch: expected=$expected actual=$actual"
    }
    Write-Host "SHA-256 verified via PowerShell fallback ($($actual.Substring(0,12))...)." -ForegroundColor Green
}

if ([string]::IsNullOrWhiteSpace($DumpPath)) {
    Write-Host "Checksum drill completed. Supply -DumpPath <file.dump> to execute live pg_restore drill." -ForegroundColor Yellow
    exit 0
}

if (-not (Test-Path $DumpPath)) {
    throw "PostgreSQL dump file not found: $DumpPath"
}

try {
    Write-Host "Creating disposable database '$TempDatabase'..." -ForegroundColor Cyan
    & createdb -h $PgHost -p $PgPort -U $PgUser $TempDatabase
    if ($LASTEXITCODE -ne 0) { throw "createdb failed." }

    Write-Host "Restoring dump into '$TempDatabase'..." -ForegroundColor Cyan
    & pg_restore -h $PgHost -p $PgPort -U $PgUser -d $TempDatabase --no-owner --no-acl $DumpPath
    if ($LASTEXITCODE -ne 0) { throw "pg_restore failed." }

    $tableCount = & psql -h $PgHost -p $PgPort -U $PgUser -d $TempDatabase -tAc "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema NOT IN ('pg_catalog','information_schema');"
    Write-Host "Restored table count: $($tableCount.Trim())" -ForegroundColor Green
    if ([int]$tableCount.Trim() -lt 10) {
        throw "Unexpectedly low table count after restore: $tableCount"
    }
} finally {
    Write-Host "Cleaning up disposable database '$TempDatabase'..." -ForegroundColor Cyan
    & dropdb -h $PgHost -p $PgPort -U $PgUser --if-exists $TempDatabase
}

Write-Host "Restore drill passed cleanly." -ForegroundColor Green
exit 0
