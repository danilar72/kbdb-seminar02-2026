$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
# The shell and psql run inside the existing PostgreSQL container.
docker compose cp ./seminar04/run.sh postgres:/tmp/kbdb_sem04/run.sh
if ($LASTEXITCODE -ne 0) { throw 'Copy failed. Run setup.ps1 first.' }
docker compose cp ./seminar04/seminar04.sql postgres:/tmp/kbdb_sem04/seminar04.sql
if ($LASTEXITCODE -ne 0) { throw 'Copy failed.' }
docker compose exec -T postgres sh -c "tr -d '\r' < /tmp/kbdb_sem04/run.sh > /tmp/kbdb_sem04/run-lf.sh && sh /tmp/kbdb_sem04/run-lf.sh"
if ($LASTEXITCODE -ne 0) { throw 'Laboratory run failed. See the output above.' }
docker compose cp postgres:/tmp/kbdb_sem04/lab_journal.md ./seminar04/lab_journal.md
if ($LASTEXITCODE -ne 0) { throw 'Journal copy failed.' }
Write-Host 'Results saved: seminar04/lab_journal.md'
