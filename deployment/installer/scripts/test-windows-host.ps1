# Run only on disposable Windows CI machines. No school is bootstrapped.
$ErrorActionPreference = 'Stop'
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy RemoteSigned -File "$PSScriptRoot\test-school-tunnel.ps1"
if ($LASTEXITCODE -ne 0) { throw "Cloudflare automation checks failed" }
$root = Resolve-Path "$PSScriptRoot\..\staged"
$data = Join-Path $env:RUNNER_TEMP "omega-test-$([guid]::NewGuid())"
$helper = Join-Path $root 'helper\OmegaSchool.InstallerHelper.exe'
if (Get-Service -Name OmegaSchoolDB,OmegaSchoolAPI -ErrorAction SilentlyContinue) {
  throw 'Smoke test requires a clean runner.'
}
function Invoke-SchoolHelper([string] $Command) {
  & $helper $Command --data-root $data --install-root $root
  if ($LASTEXITCODE -ne 0) { throw "$Command failed ($LASTEXITCODE)" }
}
try {
  Invoke-SchoolHelper 'install-host'
  $pin = Get-Content "$root\client\school-server.pin" -Raw
  if ($pin -notmatch '^[a-fA-F0-9]{64}$') { throw 'Missing TLS fingerprint.' }
  $tokenHash = (Get-FileHash "$data\config\bootstrap.token").Hash
  Invoke-SchoolHelper 'stop-host'
  Invoke-SchoolHelper 'install-host'
  if ($tokenHash -ne (Get-FileHash "$data\config\bootstrap.token").Hash) { throw 'Reinstall changed the setup token.' }
  if ($pin -ne (Get-Content "$root\client\school-server.pin" -Raw)) { throw 'Reinstall changed the TLS fingerprint.' }
} finally {
  Invoke-SchoolHelper 'remove-host'
  # The disposable server fingerprint must never be distributed.
  if (Test-Path "$root\client\school-server.pin") { Remove-Item -LiteralPath "$root\client\school-server.pin" }
}
