$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    $serverName = if ($env:AIRAR_HOST) { $env:AIRAR_HOST } else { 'remote.airar.co' }
    if ($serverName -notmatch '^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$') {
        throw 'Invalid hostname'
    }
    if (!(Test-Path -LiteralPath data/id_ed25519 -PathType Leaf)) { throw 'Missing data/id_ed25519' }
    if ((docker info --format '{{.OSType}}') -ne 'linux') { throw 'Start Docker Desktop in Linux containers mode' }
    $publicKey = (Resolve-Path -LiteralPath ../../config/airar_ed25519_public_key).Path
    docker run --rm --network none --read-only --workdir /check `
        --mount "type=bind,source=$PSScriptRoot/data/id_ed25519,target=/check/data/id_ed25519,readonly" `
        --mount "type=bind,source=$publicKey,target=/check/config/airar_ed25519_public_key,readonly" `
        --mount "type=bind,source=$PSScriptRoot/verify.cjs,target=/check/verify.cjs,readonly" `
        node:24-alpine node verify.cjs
    if ($LASTEXITCODE) { throw 'Key check failed' }
    Write-Host "Using AIRAR server $serverName"
    Set-Content -LiteralPath .env -Encoding ascii -Value "AIRAR_HOST=$serverName"
    docker compose config -q
    if ($LASTEXITCODE) { throw 'Invalid Compose configuration' }
    docker compose up -d
    if ($LASTEXITCODE) { throw 'Server startup failed' }
    docker compose ps
    docker compose logs --tail 40 hbbs hbbr
} finally {
    Pop-Location
}
