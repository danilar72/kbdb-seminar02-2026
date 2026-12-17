$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
function Check-Exit { if ($LASTEXITCODE -ne 0) { throw 'Docker or PostgreSQL command failed.' } }

docker compose up -d --wait
Check-Exit
$exists = docker compose exec -T postgres psql -X -U student -d plant -At -v ON_ERROR_STOP=1 -c "SELECT 1 FROM pg_database WHERE datname = 'plant_sem04';"
Check-Exit
if (-not ($exists -contains '1')) {
    docker compose exec -T postgres createdb -U student plant_sem04
    Check-Exit
}
docker compose exec -T postgres mkdir -p /tmp/kbdb_sem04/data
Check-Exit
foreach ($file in @('data/01_schema.sql', 'data/02_data.sql', 'setup.sql', 'seminar04.sql', 'run.sh')) {
    docker compose cp "./seminar04/$file" "postgres:/tmp/kbdb_sem04/$file"
    Check-Exit
}
$initialized = docker compose exec -T postgres psql -X -U student -d plant_sem04 -At -v ON_ERROR_STOP=1 -c "SELECT CASE WHEN to_regclass('public.event') IS NULL THEN 0 ELSE 1 END;"
Check-Exit
if ($initialized -contains '0') {
    docker compose exec -T postgres psql -X -U student -d plant_sem04 -v ON_ERROR_STOP=1 -1 -f /tmp/kbdb_sem04/data/01_schema.sql -f /tmp/kbdb_sem04/data/02_data.sql
    Check-Exit
}
docker compose exec -T postgres psql -X -U student -d plant_sem04 -v ON_ERROR_STOP=1 -1 -f /tmp/kbdb_sem04/setup.sql
Check-Exit
Write-Host 'Seminar 04 database is ready: plant_sem04'
