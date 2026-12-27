#Requires -Version 5.1
<#
.SYNOPSIS
  Downloads and verifies third-party Windows binaries listed in bundle-manifest.json
  for building the offline-capable OmegaSchoolERP_Setup.exe installer.
#>
param(
  [string]$ManifestPath = "$PSScriptRoot\..\bundle-manifest.json",
  [string]$OutputRoot = "$PSScriptRoot\..",
  [switch]$IncludeOptional
)

$ErrorActionPreference = "Stop"
$manifest = Get-Content $ManifestPath -Raw | ConvertFrom-Json
$cacheDir = Join-Path $OutputRoot "staged\_downloads"
New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null

foreach ($item in $manifest.artifacts) {
  if ($item.optional -and -not $IncludeOptional) {
    Write-Host "Skipping optional artifact: $($item.id)"
    continue
  }
  $destDir = Join-Path $OutputRoot $item.targetDir
  New-Item -ItemType Directory -Force -Path $destDir | Out-Null
  $fileName = [System.IO.Path]::GetFileName($item.url)
  $downloadPath = Join-Path $cacheDir $fileName

  Write-Host "Fetching $($item.id) ($($item.version))..."
  Invoke-WebRequest -Uri $item.url -OutFile $downloadPath -UseBasicParsing

  $hash = (Get-FileHash $downloadPath -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($item.sha256 -ne "VERIFY_BEFORE_PRODUCTION_RELEASE" -and $hash -ne $item.sha256.ToLowerInvariant()) {
    throw "SHA-256 mismatch for $($item.id): expected $($item.sha256), got $hash"
  }
  Write-Host "  SHA-256: $hash"

  if ($fileName.EndsWith(".zip")) {
    Expand-Archive -Path $downloadPath -DestinationPath $destDir -Force
  } else {
    Copy-Item -Force $downloadPath (Join-Path $destDir $fileName)
  }
}

Write-Host "Offline bundle staging complete."
