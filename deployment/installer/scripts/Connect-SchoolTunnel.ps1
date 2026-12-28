# Windows PowerShell 5.1. Installed only on the Windows school server.
param([Parameter(Mandatory)][string]$Hostname, [switch]$FunctionsOnly)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Invoke-Cloud([string]$Path, [string]$Method='GET', $Data=$null) {
    $params = @{
        Uri = "https://api.cloudflare.com/client/v4/$Path"
        Method = $Method
        Headers = @{ Authorization = "Bearer $script:credential" }
        TimeoutSec = 30
        MaximumRedirection = 0
        UseBasicParsing = $true
    }
    if ($null -ne $Data) {
        $params.ContentType = 'application/json'
        $params.Body = ConvertTo-Json -InputObject $Data -Depth 12 -Compress
    }
    $response = Invoke-RestMethod @params
    if (!$response.success) { throw 'Cloudflare API declined the request' }
    return $response.result
}

function Get-SchoolZone([string]$Name) {
    if ($Name.Length -gt 253 -or $Name -notmatch '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.){2,}[a-z]{2,63}$') { throw 'Invalid address' }
    $candidate = $Name.Substring($Name.IndexOf('.')+1)
    while ($candidate.Contains('.')) {
        $zones = @(Invoke-Cloud "zones?name=$candidate&status=active")
        if ($zones.Count -gt 1) { throw 'Ambiguous zone' }
        if ($zones.Count -eq 1 -and $zones[0].name -eq $candidate -and $zones[0].status -eq 'active') {
            return $zones[0]
        }
        $candidate = $candidate.Substring($candidate.IndexOf('.')+1)
    }
    throw 'Active school zone required'
}

function Test-SchoolRecord([array]$Records, [string]$Id) {
    if ($Records.Count -eq 0) { return $false }
    if (!$Id -or $Records.Count -ne 1 -or $Records[0].type -ne 'CNAME' -or
        $Records[0].content -ne "$Id.cfargotunnel.com" -or !$Records[0].proxied) {
        throw 'DNS is already in use'
    }
    return $true
}

function Get-SchoolConfig([string]$Name, [string]$Pem) {
    return @{config=@{ingress=@(
        @{hostname=$Name;service='https://127.0.0.1:54800';originRequest=@{
            originServerName='localhost'; caPool=$Pem; noTLSVerify=$false
        }},
        @{service='http_status:404'}
    )}}
}

function Install-Connector([string]$Folder, [string]$TunnelPath) {
    $exe = Join-Path $Folder 'cloudflared.exe'
    $tokenFile = Join-Path $Folder 'connector.token'
    $command = '"{0}" tunnel --no-autoupdate run --token-file "{1}"' -f $exe,$tokenFile
    $digest = '6957105acaf646bd45a85f651057bde93738a7124dc41d6324f8abfe530a7264'
    $existing = Get-CimInstance Win32_Service -Filter "Name='Cloudflared'"
    if ($existing -and $existing.PathName -ne $command) { throw 'Existing service' }
    if (!(Test-Path -LiteralPath $exe)) {
        $temp = Join-Path $Folder 'cloudflared.download'
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 180 -OutFile $temp -Uri 'https://github.com/cloudflare/cloudflared/releases/download/2026.12.2/cloudflared-windows-amd64.exe'
        if ((Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ne $digest) { throw 'Digest mismatch' }
        Move-Item -LiteralPath $temp -Destination $exe
    }
    if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne $digest) { throw 'Unexpected connector binary' }
    $connector = Invoke-Cloud "$TunnelPath/token"
    if (!$connector -or $connector -notmatch '^[a-zA-Z0-9+/=_-]+$') { throw 'Invalid connector token' }
    [IO.File]::WriteAllText($tokenFile,$connector,[Text.Encoding]::ASCII)
    if (!$existing) {
        if (![Diagnostics.EventLog]::SourceExists('Cloudflared')) {
            New-EventLog -LogName Application -Source Cloudflared
        }
        New-Service -Name Cloudflared -DisplayName 'Cloudflare Tunnel (Omega School)' -BinaryPathName $command -StartupType Automatic | Out-Null
        & "$env:SystemRoot\System32\sc.exe" failure Cloudflared reset= 86400 actions= restart/10000/restart/30000/restart/60000 | Out-Null
    }
    if (!$existing -or $existing.State -ne 'Running') { Start-Service Cloudflared }
}

function Connect-School([string]$Name,[string]$Folder,[string]$Pem) {
    Write-Host 'Checking zone and DNS ownership...'
    $script:stage = 11
    $zone = Get-SchoolZone $Name
    $account = $zone.account.id
    if ($account -notmatch '^[0-9a-f]{32}$' -or $zone.id -notmatch '^[0-9a-f]{32}$') { throw 'Missing account' }
    $base = "accounts/$account/cfd_tunnel"
    $dns = "zones/$($zone.id)/dns_records"
    $stateFile = Join-Path $Folder 'school.json'
    $script:stage = 12
    $id = ''
    if (Test-Path -LiteralPath $stateFile) {
        $state = Get-Content -Raw -LiteralPath $stateFile | ConvertFrom-Json
        if ($state.hostname -ne $Name -or $state.account -ne $account) { throw 'Different school' }
        $id = ([guid]$state.id).ToString()
    }
    $exists = Test-SchoolRecord @(Invoke-Cloud "$dns`?name=$Name") $id
    $script:stage = 13
    $label = "omega-$Name"
    $fresh = !$id
    if ($fresh) {
        $tunnel = Invoke-Cloud $base POST @{name=$label; config_src='cloudflare'}
        $id = ([guid]$tunnel.id).ToString()
        @{account=$account;hostname=$Name;id=$id} | ConvertTo-Json | Set-Content -LiteralPath $stateFile -Encoding ASCII
    }
    $path = "$base/$id"
    $details = Invoke-Cloud $path
    if ($details.name -ne $label -or $details.deleted_at) { throw 'Unexpected tunnel' }
    $current = $null
    if (!$fresh) { $current = Invoke-Cloud "$path/configurations" }
    $rules = @($current.config.ingress | Where-Object { $_ })
    foreach ($rule in $rules) {
        if (!$rule.hostname -and $rule.service -eq 'http_status:404') { continue }
        if ($rule.hostname -ne $Name -or $rule.service -ne 'https://127.0.0.1:54800' -or $rule.path) { throw 'Custom tunnel rules' }
    }
    if ($current.config.'warp-routing'.enabled) { throw 'Shared tunnel' }
    if (!$rules.Count -or ($rules.Count -eq 1 -and !$rules[0].hostname)) {
        $null = Invoke-Cloud "$path/configurations" PUT (Get-SchoolConfig $Name $Pem)
    } elseif ($rules.Count -ne 2 -or $rules[0].originRequest.noTLSVerify -or
              $rules[0].originRequest.caPool -ne $Pem -or $rules[0].originRequest.originServerName -ne 'localhost') {
        throw 'Custom TLS settings'
    }
    Write-Host 'Installing the verified connector and starting its service...'
    $script:stage = 14
    Install-Connector $Folder $path
    Write-Host 'Checking Cloudflare connector health...'
    $script:stage = 15
    for ($i=0; $i -lt 20; $i++) {
        if ((Invoke-Cloud $path).status -eq 'healthy') { break }
        Start-Sleep -Seconds 3
    }
    if ($i -eq 20) { throw 'Connector offline' }
    Write-Host 'Publishing and checking the proxied DNS record...'
    $script:stage = 16
    if (!$exists) {
        $null = Invoke-Cloud $dns POST @{type='CNAME';name=$Name;content="$id.cfargotunnel.com";proxied=$true;ttl=1}
    }
    if (!(Test-SchoolRecord @(Invoke-Cloud "$dns`?name=$Name") $id)) { throw 'DNS pending' }
}

if ($FunctionsOnly) { return }
$script:stage = 10
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $pem = Join-Path $env:ProgramData 'Omega\SchoolERP\config\cloudflare-origin.pem'
    if (!(Test-Path -LiteralPath $pem) -or (Get-Service OmegaSchoolAPI).Status -ne 'Running') { throw 'Missing server' }
    $folder = Join-Path $PSScriptRoot 'connector'
    $null = [IO.Directory]::CreateDirectory($folder)
    if ((Get-Item -LiteralPath $folder).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsupported location' }
    & "$env:SystemRoot\System32\icacls.exe" $folder /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Cannot protect connector' }
    $service = Get-CimInstance Win32_Service -Filter "Name='Cloudflared'"
    if ($service -and (!(Test-Path (Join-Path $folder 'school.json')) -or !$service.PathName.StartsWith(('"' + $folder + '\cloudflared.exe"')))) {
        exit 12
    }
    Write-Host "Publish school ERP login at https://$Hostname using Cloudflare Tunnel."
    Write-Host 'Enter a scoped Cloudflare API token. It will not be saved.'
    $secret = Read-Host 'Cloudflare API token' -AsSecureString
    if (!$secret.Length) { exit 11 }
    $script:credential = [Net.NetworkCredential]::new('', $secret).Password.Trim()
    Connect-School $Hostname $folder $pem
    $script:stage = 0
} catch {
    # Never echo exception bodies, HTTP headers or provider credentials.
    Write-Host "Setup stopped at stage $script:stage. See the ERP wizard."
} finally {
    $script:credential = $null
    if ($secret) { $secret.Dispose() }
}
exit $script:stage
