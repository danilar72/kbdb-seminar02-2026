# Семинар 5. Индексы и оптимизация

Данилов А.Д., ИУ1-72Б

Из корня репозитория в PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\seminar05\setup.ps1
py -3 seminar05/run.py
```

База plant_sem05 изолирована от предыдущих семинаров. setup.ps1 загружает исходные данные преподавателя и большие таблицы. run.py выполняет seminar05.sql и записывает планы в plans.txt, а лучшие времена и объяснения — в report.md. Повторный запуск пересоздаёт только индексы этого семинара. A9* не входит в работу.

Для ручной демонстрации: `docker compose exec postgres psql -U student -d plant_sem05`, затем `SET timezone = 'Europe/Moscow';` и запросы из seminar05.sql. Для измерения до создания индексов следует сначала повторно выполнить setup.ps1 (это удаляет только большие учебные таблицы семинара 5).
