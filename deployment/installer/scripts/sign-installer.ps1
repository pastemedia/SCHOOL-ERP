# Run on the signing workstation after packaging, before distribution.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{40}$')][string]$Thumbprint,
    [Parameter(Mandatory)][ValidatePattern('^https://')][string]$TimestampUrl
)
$ErrorActionPreference = 'Stop'
$folder = Join-Path $PSScriptRoot '../Output'
$file = Get-Item (Join-Path $folder 'OmegaSchoolERP_Setup.exe')
$cert = Get-Item "Cert:\CurrentUser\My\$Thumbprint"
if (!$cert.HasPrivateKey -or $cert.NotAfter -le (Get-Date)) { throw 'Valid signing certificate required' }
& signtool.exe sign /sha1 $Thumbprint /fd SHA256 /tr $TimestampUrl /td SHA256 $file.FullName
if ($LASTEXITCODE -ne 0) { throw 'Signing failed' }
& signtool.exe verify /pa /all /v $file.FullName
if ($LASTEXITCODE -ne 0) { throw 'Signature verification failed' }
$signature = Get-AuthenticodeSignature $file.FullName
if ($signature.Status -ne 'Valid' -or !$signature.TimeStamperCertificate -or $signature.SignerCertificate.Thumbprint -ne $Thumbprint) {
    throw 'Unexpected signer or missing timestamp'
}
$file.Refresh()
[pscustomobject]@{
    file = $file.Name
    sizeBytes = $file.Length
    sha256 = (Get-FileHash $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
} | ConvertTo-Json | Set-Content (Join-Path $folder 'checksums.json')
