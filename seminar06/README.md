# Семинар 6. Слой данных

Данилов А.Д., ИУ1-72Б

Команды из корня репозитория (PowerShell):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\seminar06\setup.ps1
py -3 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r seminar06/requirements.txt
.\.venv\Scripts\python.exe seminar06/run.py
```

База plant_sem06 независима от предыдущих семинаров. run.py выполняет сравнения B1, B2, B3, B4, B5, B6 и записывает фактический вывод в results.txt, часть B в report_b.md и в общий seminar05/report.md (если он существует). Для B1 и B3 исходные варианты сохранены только для сравнительных экспериментов на локальной учебной базе. B6 запускает два отдельных набора тестов в PostgreSQL 17 через Testcontainers. Необходим Docker, при первом запуске может скачиваться образ postgres:17. Не использовать эти учебные роли и пароли в реальных системах.

Для ручного запуска исправленного B1: `.\.venv\Scripts\python.exe seminar06/b1_n_plus_one.py`. Остальные файлы запускаются аналогично; B3 принимает аргумент `check`, B4 — `connect` или `pool 10`. B5 содержит две намеренные ошибки прав доступа. Задача по проекту выполняется отдельно.
