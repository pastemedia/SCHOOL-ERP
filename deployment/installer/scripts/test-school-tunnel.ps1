# No Windows service, credential or external request is used.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Connect-SchoolTunnel.ps1" -Hostname erp.school.org -FunctionsOnly
$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$null = [IO.Directory]::CreateDirectory($work)
$script:records = @()
$script:tunnels = 0
$script:updates = 0
$script:running = $false
$script:identifier = [guid]::NewGuid().ToString()
function Install-Connector { $script:running = $true }
function Invoke-Cloud([string]$Path,[string]$Method='GET',$Data=$null) {
    if ($Path -eq 'zones?name=school.org&status=active') {
        return @{id=('a'*32);account=@{id=('b'*32)};name='school.org';status='active'}
    }
    if ($Path -like '*/dns_records*') {
        if ($Method -eq 'POST') {
            if (!$script:running -or $Data.name -ne 'erp.school.org' -or !$Data.proxied) { throw 'Unsafe DNS change' }
            $script:records = @($Data)
        }
        return $script:records
    }
    if ($Path.EndsWith('/cfd_tunnel') -and $Method -eq 'POST') {
        $script:tunnels++
        return @{id=$script:identifier}
    }
    if ($Path.EndsWith('/configurations')) {
        if ($Method -eq 'PUT') {
            $rules=$Data.config.ingress
            if ($rules[0].originRequest.noTLSVerify -ne $false -or $rules[0].originRequest.caPool -ne 'trust.pem' -or
                $rules[0].service -ne 'https://127.0.0.1:54800' -or $rules[1].service -ne 'http_status:404') { throw 'Bad ingress' }
            $script:savedRules=$Data
            $script:updates++
        }
        return $script:savedRules
    }
    if ($Path.EndsWith($script:identifier)) { return @{name='omega-erp.school.org';status='healthy'} }
    throw "Unexpected request $Path"
}
try {
    Connect-School erp.school.org $work trust.pem
    Connect-School erp.school.org $work trust.pem
    if ($script:tunnels -ne 1 -or $script:records.Count -ne 1) { throw 'Duplicate resource' }
    $script:records=@(@{type='A';content='192.0.2.1'})
    try { Connect-School erp.school.org $work trust.pem; throw 'Expected rejection' }
    catch { if ($_.Exception.Message -ne 'DNS is already in use') { throw } }
    if ($script:updates -ne 1) { throw 'Unexpected write' }
    Write-Host 'Passed provisioning, TLS configuration, retry and DNS conflict checks.'
} finally {
    [IO.Directory]::Delete($work,$true)
}
