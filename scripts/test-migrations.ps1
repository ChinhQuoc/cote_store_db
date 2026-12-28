$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/common.ps1"
$Project = 'dbtest' + [guid]::NewGuid().ToString('N')
$env:POSTGRES_PASSWORD = [guid]::NewGuid().ToString('N')
$probe = Join-Path $Root ".test-$Project"

function Assert-Query($Role, $Sql, $Expected) {
    $actual = Invoke-DbSql $cfg $Role $Sql
    if ("$actual" -cne "$Expected") { throw "Expected $Expected, got $actual ($Role)" }
}

function Test-InvalidMigration($Pattern) {
    # Windows PowerShell wraps native stderr in error records.
    $ErrorActionPreference = 'Continue'
    $lines = @()
    try {
        Invoke-DbFlyway $cfg validate @('-locations=filesystem:/probe') 2>&1 |
            ForEach-Object { $lines += "$_" }
    } catch {
        if (("$lines $_") -match $Pattern) { return }
        throw
    }
    throw "Expected validation error matching $Pattern"
}

try {
    Invoke-ComposeDb --profile test config -q
    Invoke-ComposeDb --profile test up -d --wait sandbox
    foreach ($target in 'qa','dev') {
        $template = Read-DbSettings $target -Template
        $cfg = @{
            DB_NAME = $template.DB_NAME
            DB_HOST = 'sandbox'
            DB_PORT = '5432'
            SSL_MODE = 'disable'
            ADMIN_USER = 'postgres'
            ADMIN_PASSWORD = $env:POSTGRES_PASSWORD
            MIGRATOR_PASSWORD = [guid]::NewGuid().ToString('N')
            APP_PASSWORD = [guid]::NewGuid().ToString('N')
            READONLY_PASSWORD = [guid]::NewGuid().ToString('N')
        }
        Initialize-Db $cfg
        Initialize-Db $cfg
        Assert-Query migrator "SELECT to_regnamespace('app') IS NULL" t
        Invoke-DbFlyway $cfg migrate
        $history = "SELECT installed_on::text || ':' || checksum FROM migration.flyway_schema_history WHERE version::int=1 AND success AND script='V001__create_schemas.sql'"
        $first = @(Invoke-DbSql $cfg migrator $history)
        if ($first.Count -ne 1 -or !$first[0]) { throw 'Missing or duplicate V001' }
        Invoke-DbFlyway $cfg migrate
        Invoke-DbFlyway $cfg validate
        Assert-Query migrator $history $first[0]
        Assert-Query migrator "SELECT count(DISTINCT version::int) FROM migration.flyway_schema_history WHERE success AND version::int BETWEEN 1 AND 8" 8
        Write-Host "PASS $target V001-V008 history, checksum and rerun"
        Invoke-DbSql $cfg app (Get-Content "$Root/scripts/test-commerce.sql" -Raw -Encoding UTF8)
        Write-Host "PASS $target catalog, checkout and cancellation"
        Invoke-DbSql $cfg migrator 'CREATE TABLE app.permission_probe(id serial PRIMARY KEY, val int);'
        Assert-Query app 'INSERT INTO app.permission_probe(val) VALUES(1); UPDATE app.permission_probe SET val=2 RETURNING val;' 2
        Assert-Query readonly 'SELECT val FROM app.permission_probe;' 2
        Assert-Query readonly "SELECT NOT has_table_privilege('app.permission_probe','INSERT,UPDATE,DELETE') AND NOT has_sequence_privilege('app.permission_probe_id_seq','USAGE,UPDATE')" t
        foreach ($role in 'readonly','app') {
            Assert-Query $role "SELECT NOT has_schema_privilege('app','CREATE') AND NOT has_schema_privilege('migration','USAGE') AND NOT has_database_privilege(current_database(),'CREATE')" t
        }
        Assert-Query app 'DELETE FROM app.permission_probe RETURNING val;' 2
        Write-Host "PASS $target role permissions"
    }
    Assert-Query app "SELECT NOT has_database_privilege('ecommerce_qa','CONNECT')" t
    Write-Host 'PASS environment isolation'
    New-Item -ItemType Directory -Path $probe | Out-Null
    Copy-Item "$Root/migrations/*" $probe -Recurse
    $bad = Join-Path $probe 'V999_wrong.sql'
    Set-Content $bad 'SELECT 1;' -Encoding ascii
    Test-InvalidMigration 'naming convention|invalid sql filenames|V999_wrong'
    Write-Host 'PASS invalid naming rejected'
    Rename-Item -LiteralPath $bad -NewName 'ignored.txt'
    Add-Content "$probe/versioned/V001__create_schemas.sql" 'SELECT 1;' -Encoding ascii
    Test-InvalidMigration 'checksum mismatch'
    Write-Host 'PASS altered checksum rejected'
} finally {
    $env:POSTGRES_PASSWORD = $null
    Invoke-ComposeDb --profile test down -v
    if ((Test-Path $probe) -and (Resolve-Path $probe).Path -eq (Join-Path $Root ".test-$Project")) {
        Remove-Item -LiteralPath $probe -Recurse -Force
    }
}
