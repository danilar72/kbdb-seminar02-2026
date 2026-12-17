# Windows PowerShell / PowerShell 7. Запуск из корня репозитория.
param([switch]$Reset)
$ErrorActionPreference = 'Stop'
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$env:PGCLIENTENCODING = 'UTF8'
$dir = Join-Path $PSScriptRoot '..\seminar02\migrations'
function Invoke-Db([string]$Sql) {
    $result = & docker compose exec -T postgres psql -U student -d plant -v ON_ERROR_STOP=1 -q -tA -c $Sql
    if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL command failed.' }
    return $result
}
if ($Reset) { Invoke-Db 'drop schema if exists project cascade;' | Out-Null }
Invoke-Db 'create schema if not exists project; create table if not exists project.schema_migration (version int primary key, name text not null, applied_at timestamptz not null default now());' | Out-Null
$files = @(Get-ChildItem -LiteralPath $dir -File -Filter 'V*__*.sql' | Sort-Object { [int]($_.BaseName -replace '^V(\d+)__.*$', '$1') })
if ($files.Count -eq 0) { throw 'No migrations found.' }
foreach ($file in $files) {
    if ($file.BaseName -notmatch '^V([0-9]+)__([a-zA-Z0-9_]+)$') { throw "Invalid migration name: $($file.Name)" }
    $ver = [int]$Matches[1]; $name = $Matches[2]
    $applied = Invoke-Db "select 1 from project.schema_migration where version = $ver;"
    if ($applied -eq '1') { Write-Host "= V$ver $name (already applied)"; continue }
    Write-Host "+ V$ver $name"
    $sql = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
    $batch = "begin;`n$sql`ninsert into project.schema_migration(version, name) values ($ver, '$name');`ncommit;"
    $batch | & docker compose exec -T postgres psql -U student -d plant -v ON_ERROR_STOP=1 -q
    if ($LASTEXITCODE -ne 0) { throw "Migration V$ver failed (rolled back)." }
}
Write-Host 'done.'
