$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Project = 'ecommerce-db'
$OutputEncoding = [Text.UTF8Encoding]::new($false)

function Invoke-ComposeDb {
    docker compose -p $Project -f "$Root/docker-compose.yml" @args
    if ($LASTEXITCODE) { throw "Docker Compose failed ($LASTEXITCODE)." }
}

function Read-DbSettings($Environment, [switch]$Template) {
    $name = $Environment.ToLowerInvariant()
    $file = "$Root/config/$name.env"
    if ($Template) { $file += '.example' }
    if (!(Test-Path -LiteralPath $file)) { throw "Copy $file.example to $file and configure it." }
    $settings = @{}
    foreach ($line in Get-Content -LiteralPath $file -Encoding UTF8) {
        if ($line -match '^\s*(#|$)') { continue }
        if ($line -notmatch '^([A-Z_]+)=(.*)$' -or $settings.ContainsKey($Matches[1])) { throw 'Invalid or repeated setting.' }
        $settings[$Matches[1]] = $Matches[2]
    }
    if ($settings.DB_NAME -cne "ecommerce_$name" -or $settings.DB_HOST -notmatch '^[a-z0-9.-]+$' -or
        $settings.DB_PORT -notmatch '^[0-9]{1,5}$' -or [int]$settings.DB_PORT -lt 1 -or [int]$settings.DB_PORT -gt 65535 -or
        $settings.SSL_MODE -cnotin @('disable','require','verify-full')) { throw 'Invalid database target or SSL mode.' }
    return $settings
}

function Invoke-DbSql($Config, $Role, $Sql, $Database = $Config.DB_NAME) {
    $db = $Config.DB_NAME
    $env:PGHOST = $Config.DB_HOST
    $env:PGPORT = $Config.DB_PORT
    $env:PGSSLMODE = $Config.SSL_MODE
    $env:PGDATABASE = $Database
    $env:PGUSER = if ($Role -eq 'admin') { $Config.ADMIN_USER } else { "$db" + "_$Role" }
    $env:PGPASSWORD = $Config["$Role" + '_PASSWORD']
    if (!$env:PGPASSWORD -or !$env:PGUSER) { throw "Missing $Role credentials." }
    # Keep Compose independent of the VS Code terminal's console handles.
    $client = [System.Diagnostics.Process]::new()
    try {
        $start = $client.StartInfo
        $start.FileName = 'docker'
        $start.WorkingDirectory = $Root
        $start.Arguments = "compose -p $Project -f docker-compose.yml run --rm -T client"
        $start.UseShellExecute = $false
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.StandardOutputEncoding = [Text.Encoding]::UTF8
        [void]$client.Start()
        $outputTask = $client.StandardOutput.ReadToEndAsync()
        $errorTask = $client.StandardError.ReadToEndAsync()
        $bytes = [Text.Encoding]::UTF8.GetBytes($Sql + "`n")
        $client.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $client.StandardInput.Close()
        $client.WaitForExit()
        $diagnostics = $errorTask.Result.Trim()
        if ($client.ExitCode) { throw "SQL failed for $Role. $diagnostics" }
        if ($diagnostics) { Write-Warning $diagnostics }
        $outputTask.Result -split '\r?\n' | Where-Object { $_.Length -gt 0 }
    } finally {
        $client.Dispose()
        $env:PGPASSWORD = $null
    }
}

function Initialize-Db($Config) {
    $db = $Config.DB_NAME
    $roles = 'migrator','app','readonly'
    foreach ($role in $roles) {
        if (!$Config["$role" + '_PASSWORD']) { throw "Missing $role password." }
    }
    $state = Invoke-DbSql $Config admin -Database postgres -Sql @"
SELECT (SELECT count(*) FROM pg_roles WHERE rolname IN ('$($db)_migrator','$($db)_app','$($db)_readonly'))
    || ':' || (SELECT count(*) FROM pg_database WHERE datname = '$db');
"@
    if ($state -eq '0:0') {
        try {
            foreach ($role in $roles) {
                [Environment]::SetEnvironmentVariable("ROLE_$($role.ToUpperInvariant())", $Config["$role" + '_PASSWORD'])
            }
            Invoke-DbSql $Config admin -Database postgres -Sql @"
\getenv mig ROLE_MIGRATOR
\getenv app ROLE_APP
\getenv ro ROLE_READONLY
BEGIN;
CREATE ROLE $($db)_migrator LOGIN PASSWORD :'mig';
CREATE ROLE $($db)_app LOGIN PASSWORD :'app';
CREATE ROLE $($db)_readonly LOGIN PASSWORD :'ro';
COMMIT;
CREATE DATABASE $db;
REVOKE ALL ON DATABASE $db FROM PUBLIC;
GRANT CONNECT ON DATABASE $db TO $($db)_app, $($db)_readonly;
GRANT CONNECT, CREATE ON DATABASE $db TO $($db)_migrator;
"@
        } finally {
            $env:ROLE_MIGRATOR = $env:ROLE_APP = $env:ROLE_READONLY = $null
        }
        Invoke-DbSql $Config admin 'REVOKE CREATE ON SCHEMA public FROM PUBLIC;'
        Invoke-DbSql $Config migrator "CREATE SCHEMA migration; COMMENT ON SCHEMA migration IS 'ecommerce-bootstrap-v1:$db';"
    } elseif ($state -ne '3:1') { throw 'Partial database or role collision. Inspect manually.' }
    $marker = Invoke-DbSql $Config migrator "SELECT obj_description(oid,'pg_namespace') FROM pg_namespace WHERE nspname='migration' AND nspowner=current_user::regrole;"
    if ($marker -ne "ecommerce-bootstrap-v1:$db") { throw 'Unmanaged database. Refusing to continue.' }
    Write-Host "Bootstrap verified for $db"
}

function Invoke-DbFlyway($Config, $Action, $Extra = @()) {
    $env:FLYWAY_URL = "jdbc:postgresql://$($Config.DB_HOST):$($Config.DB_PORT)/$($Config.DB_NAME)?sslmode=$($Config.SSL_MODE)"
    $env:FLYWAY_USER = "$($Config.DB_NAME)_migrator"
    $env:FLYWAY_PASSWORD = $Config.MIGRATOR_PASSWORD
    if (!$env:FLYWAY_PASSWORD) { throw 'Missing migrator password.' }
    $mount = @()
    if ($Extra.Count) { $mount = @('-v', "${probe}:/probe:ro") }
    try { Invoke-ComposeDb run --rm -T @mount flyway '-configFiles=/project/flyway.toml' @Extra $Action }
    finally { $env:FLYWAY_PASSWORD = $null }
}

function Start-DbAction($Environment, $Action) {
    $cfg = Read-DbSettings $Environment
    Invoke-ComposeDb config -q
    docker info --format '{{.ServerVersion}}' | Out-Null
    if ($LASTEXITCODE) { throw 'Start Docker Desktop first.' }
    switch ($Action) {
        'bootstrap' { Initialize-Db $cfg }
        'seed' {
            $files = Get-ChildItem "$Root/seeds/$Environment" -Filter '*.sql' -File | Sort-Object Name
            if (!$files) { Write-Host 'No seed files.' }
            foreach ($file in $files) {
                Invoke-DbSql $cfg app (Get-Content $file.FullName -Raw -Encoding UTF8)
            }
        }
        default { Invoke-DbFlyway $cfg $Action }
    }
}
