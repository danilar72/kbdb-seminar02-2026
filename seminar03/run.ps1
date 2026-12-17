$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
docker compose cp ./seminar03/seminar03.sql postgres:/tmp/kbdb_sem03/seminar03.sql
if ($LASTEXITCODE -ne 0) { throw 'Copy failed. Run setup.ps1 first.' }
docker compose exec -T postgres psql -X -U student -d plant_sem03 -v ON_ERROR_STOP=1 -P pager=off -a -f /tmp/kbdb_sem03/seminar03.sql
if ($LASTEXITCODE -ne 0) { throw 'SQL execution failed.' }
