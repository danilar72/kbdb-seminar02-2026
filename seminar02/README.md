# Семинар 2 · Проектирование схемы ветропарка

**Команда:** Данилов А.Д., Емельянов А.О., Мухаметзянов А.А. (состав из README первого семинара; уточнить перед сдачей).
**Объект наблюдения:** ветроэнергетическая установка (ВЭУ).
**Схема:** `project` в базе `plant`. Учебный датасет находится в `public`.
Задание — [seminar02.pdf](seminar02.pdf).

## 1. Сущности и естественные ключи

12 таблиц, включая таблицу связи. Во всех самостоятельных сущностях `id` — суррогатный PK; таблица связи имеет составной PK. Естественные ключи объявлены UNIQUE, если не являются PK.

| Сущность | Естественный ключ | Основные атрибуты (кроме id) |
|---|---|---|
| `wind_farm` — площадка | code | code, name, region |
| `turbine` — ВЭУ | code | code, model, rated_power_kw, commissioned_at |
| `turbine_location` — размещение | turbine_id + valid_from | turbine_id, farm_id, valid_from, valid_to |
| `sensor` — датчик | tag | turbine_id, tag, kind, unit_of_measure, installed_at |
| `telemetry` — измерение | sensor_id + ts | sensor_id, ts, value |
| `event` — событие | нет | turbine_id, ts, severity, message |
| `engineer` — инженер | tab_no | tab_no, full_name, team |
| `part` — запчасть | code | code, name, manufacturer |
| `maintenance` — обслуживание | нет | turbine_id, engineer_id, performed_at, work_type, notes |
| `maintenance_part` — расход | maintenance_id + part_id (PK) | maintenance_id, part_id, qty |
| `document` — документ | uri | turbine_id, uri, doc_type, title |
| `sensor_threshold` — пороги | sensor_id + valid_from | sensor_id, engineer_id, valid_from, valid_to, warning_value, alarm_value, changed_at |

У порогов больше пяти полей, поскольку нужно хранить период действия, две величины и автора/момент изменения. Коды площадок, турбин, датчиков, инженеров и деталей считаем уникальными во всём проекте. Одна URI обозначает один документ одной ВЭУ. Типы событий, датчиков, работ и документов ограничены CHECK. Модель ВЭУ обозначает текстовую маркировку, а мощность — паспортную мощность конкретной установки (может различаться после модернизации). Единица измерения канала неизменна; смена единиц требует заведения нового канала с новым tag. Храним верхние пороги, для которых alarm_value > warning_value.

## Связи

| A → B | Кардинальность | Обязательность |
|---|---|---|
| wind_farm → turbine_location | 1:N | каждая запись размещения ссылается на площадку |
| turbine → turbine_location | 1:N | каждая запись размещения ссылается на ВЭУ |
| turbine → sensor | 1:N | у датчика есть ВЭУ |
| sensor → telemetry | 1:N | каждое измерение имеет датчик |
| turbine → event | 1:N | событие относится к ВЭУ |
| turbine → maintenance | 1:N | работа относится к ВЭУ |
| engineer → maintenance | 1:N | у работы один ответственный инженер |
| maintenance → maintenance_part | 1:N | запись расхода относится к работе |
| part → maintenance_part | 1:N | запись расхода ссылается на запчасть |
| turbine → document | 1:N | документ относится к ВЭУ |
| sensor → sensor_threshold | 1:N | пороги относятся к датчику |
| engineer → sensor_threshold | 1:N | указано, кто изменил порог |

В каждой связи родитель может иметь 0..N дочерних записей; у дочерней записи ровно один родитель. `maintenance` ↔ `part` — M:N, атрибут связи `qty`. Историческая связь площадки и ВЭУ реализована через `turbine_location`; каждый её период относится к одной площадке и ВЭУ. FK не гарантируют наличие хотя бы одной дочерней строки; регистрацию начального размещения обеспечивает приложение/оператор.

## Что меняется во времени

- Размещение ВЭУ: `turbine_location` с `valid_from` и `valid_to`. Текущая площадка вычисляется по интервалу, не дублируется в `turbine`.
- Пороги датчика: `sensor_threshold` с интервалом, `engineer_id` и `changed_at`. История исполнителей фактического обслуживания содержится в `maintenance`.
- Интервалы полуоткрытые `[начало, конец)`: смежные периоды разрешены, NULL — бессрочно. V2 запрещает пересечения даже для двух закрытых периодов. Пробелы между периодами допустимы.
- Телеметрия и события имеют `timestamptz`, исторические записи не перезаписываются при перемещении.
- Историю паспортных характеристик и калибровок в этом упрощённом варианте отдельно не ведём; это ограничение проекта.

## 2. ER-диаграмма

PK — первичный ключ, FK — внешний, UK — уникальный. Составные UNIQUE для `telemetry`, `turbine_location`, `sensor_threshold` перечислены в таблице сущностей, а не отмечены UK на каждом столбце, чтобы не создавать впечатление об их отдельной уникальности.

```mermaid
erDiagram
    wind_farm ||--o{ turbine_location : "площадка"
    turbine ||--o{ turbine_location : "размещалась"
    turbine ||--o{ sensor : "имеет"
    sensor ||--o{ telemetry : "измеряет"
    turbine ||--o{ event : "события"
    turbine ||--o{ maintenance : "обслуживается"
    engineer ||--o{ maintenance : "выполняет"
    maintenance ||--o{ maintenance_part : "расход"
    part ||--o{ maintenance_part : "используется"
    turbine ||--o{ document : "описана"
    sensor ||--o{ sensor_threshold : "пороги"
    engineer ||--o{ sensor_threshold : "изменяет"
    wind_farm {
        int id PK
        text code UK
        text name
        text region
    }
    turbine {
        int id PK
        text code UK
        text model
        numeric rated_power_kw
        timestamptz commissioned_at
    }
    turbine_location {
        int id PK
        int turbine_id FK
        int farm_id FK
        timestamptz valid_from
        timestamptz valid_to
    }
    sensor {
        int id PK
        int turbine_id FK
        text tag UK
        text kind
        text unit_of_measure
        timestamptz installed_at
    }
    telemetry {
        bigint id PK
        int sensor_id FK
        timestamptz ts
        numeric value
    }
    event {
        int id PK
        int turbine_id FK
        timestamptz ts
        text severity
        text message
    }
    engineer {
        int id PK
        text tab_no UK
        text full_name
        text team
    }
    part {
        int id PK
        text code UK
        text name
        text manufacturer
    }
    maintenance {
        int id PK
        int turbine_id FK
        int engineer_id FK
        timestamptz performed_at
        text work_type
        text notes
    }
    maintenance_part {
        int maintenance_id PK, FK
        int part_id PK, FK
        int qty
    }
    document {
        int id PK
        int turbine_id FK
        text uri UK
        text doc_type
        text title
    }
    sensor_threshold {
        int id PK
        int sensor_id FK
        int engineer_id FK
        timestamptz valid_from
        timestamptz valid_to
        numeric warning_value
        numeric alarm_value
        timestamptz changed_at
    }
```

## 3 и 5. Миграции

- `migrations/V1__init.sql` — создание 12 таблиц, ограничений, комментариев и пяти тестовых INSERT.
- `migrations/V2__protect_history.sql` — EXCLUDE для непересечения интервалов размещения и порогов; дополнительные тестовые записи для истории порогов. V1 остаётся неизменной.
- `project.schema_migration` — служебный журнал мигратора (не предметная сущность).

```bash
make up
make migrate
make migrate       # второй запуск: миграции уже применены
make psql
```

В Windows PowerShell, если make или bash не установлены:

```powershell
docker compose up -d
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\migrate.ps1
```

Для учебного пересоздания только схемы project: `make migrate-reset` либо `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\migrate.ps1 -Reset`. Это удаляет старые проектные таблицы и данные; public и том Docker остаются.

## 4. Взаимная проверка

[review.md](review.md) — предварительная самопроверка и два исправления в V2. Взаимное ревью другой команды необходимо получить отдельно, а также проверить чужую схему по шаблону преподавателя. Факт внешней проверки пока не подтверждён.

## Домашние упражнения

[exercises.md](exercises.md) — три решения с обоснованиями.
