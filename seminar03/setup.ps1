$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

function Check-Exit {
    if ($LASTEXITCODE -ne 0) { throw 'Docker or PostgreSQL command failed.' }
}

docker compose up -d --wait
Check-Exit
$exists = docker compose exec -T postgres psql -X -U student -d plant -At -v ON_ERROR_STOP=1 -c "SELECT 1 FROM pg_database WHERE datname = 'plant_sem03';"
Check-Exit
if (-not ($exists -contains '1')) {
    docker compose exec -T postgres createdb -U student plant_sem03
    Check-Exit
}

docker compose exec -T postgres mkdir -p /tmp/kbdb_sem03/data
Check-Exit
foreach ($file in @('data/01_schema.sql', 'data/02_data.sql', 'setup.sql')) {
    docker compose cp "./seminar03/$file" "postgres:/tmp/kbdb_sem03/$file"
    Check-Exit
}
$initialized = docker compose exec -T postgres psql -X -U student -d plant_sem03 -At -v ON_ERROR_STOP=1 -c "SELECT CASE WHEN to_regclass('public.station') IS NULL THEN 0 ELSE 1 END;"
Check-Exit
if ($initialized -contains '0') {
    docker compose exec -T postgres psql -X -U student -d plant_sem03 -v ON_ERROR_STOP=1 -1 -f /tmp/kbdb_sem03/data/01_schema.sql -f /tmp/kbdb_sem03/data/02_data.sql
    Check-Exit
}

docker compose exec -T postgres psql -X -U student -d plant_sem03 -v ON_ERROR_STOP=1 -1 -f /tmp/kbdb_sem03/setup.sql
Check-Exit
Write-Host 'Seminar 03 database is ready: plant_sem03'
