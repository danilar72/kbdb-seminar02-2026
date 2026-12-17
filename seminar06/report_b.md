## Часть B. Слой данных из кода

### B1. N+1

| Режим | Запросов до | мс до | Запросов после | мс после |
|---|---:|---:|---:|---:|
| Без прокси | 231 | 455.0 | 3 | 13.2 |
| С прокси | 231 | 7424.7 | 3 | 144.6 |

Контрольная сумма: 1237 во всех запусках. selectinload(Order.lines).selectinload(Line.part) загружает заявки, строки и запчасти отдельными пакетными запросами. До исправления SQLAlchemy хранит объекты запчастей в identity map: повторное обращение к той же запчасти не требует нового запроса.

### B2. Пакетная запись

Все четыре способа реально вставляют 20 000 строк (без экстраполяции).

| Способ | Время, мс | Строк |
|---|---:|---:|
| по одной строке с commit | 181009 | 20000 |
| executemany | 22632 | 20000 |
| execute_values | 441 | 20000 |
| COPY | 101 | 20000 |

executemany уменьшает число фиксаций, но выполняет отдельные запросы. execute_values группирует строки в INSERT, COPY передаёт поток данных.

### B3. SQL-инъекция

Исходная проверка только на локальной учебной копии demo_order:

```text
УЯЗВИМО   find("K-2' or '1'='1"): строк в ответе 100, в demo_order было 100, стало 100
УЯЗВИМО   find("x'; delete from demo_order; --"): строк в ответе 0, в demo_order было 100, стало 0
УЯЗВИМО   list('id; delete from demo_order; --'): строк в ответе 0, в demo_order было 100, стало 0
УЯЗВИМО   list('(select count(*) from pg_shadow)'): строк в ответе 5, в demo_order было 100, стало 100
Есть уязвимости.
```

Исправление: значение unit передаётся параметром %s; имя сортировки проверяется по белому списку и экранируется Identifier.

```text
ЗАЩИЩЕНО  find("K-2' or '1'='1"): строк в ответе 0, в demo_order было 100, стало 100
ЗАЩИЩЕНО  find("x'; delete from demo_order; --"): строк в ответе 0, в demo_order было 100, стало 100
ЗАЩИЩЕНО  list('id; delete from demo_order; --'): строк в ответе 0, в demo_order было 100, стало 100, отказ: ValueError
ЗАЩИЩЕНО  list('(select count(*) from pg_shadow)'): строк в ответе 0, в demo_order было 100, стало 100, отказ: ValueError
Все атаки отражены.
```

### B4. Пул соединений

| Режим | Запросов/с | Медиана, мс | 95%, мс |
|---|---:|---:|---:|
| подключение на каждый запрос | 219 | 85.2 | 101.7 |
| пул 2 | 23 | 93.0 | 154.8 |
| пул 5 | 122 | 29.1 | 141.3 |
| пул 10 | 490 | 17.2 | 32.8 |
| пул 20 | 1163 | 12.9 | 34.9 |

Логических процессоров на клиенте: 12. По результатам этого опыта разумный начальный размер пула — 20: минимальный из проверенных размеров, дающий не менее 90% максимальной измеренной пропускной способности. Для сервера размер уточняется по нагрузке, числу ядер сервера и лимиту подключений.

### B5. Роли и политики

```text
-- =====================================================================
--  Семинар 5–6, задача B5 · Роли и политики защиты строк. Ваши решения.
--  ФИО: Данилов А.Д.   Группа: ИУ1-72Б
--
--  Перед началом:   make setup SEM=06
--  Прогнать файл:   make run SEM=06     (файл можно запускать много раз — в начале всё удаляется)
-- =====================================================================
-- ---------- уборка от прошлого запуска (не менять)
drop policy if exists station_only on work_order;
psql:/tmp/kbdb_sem06/seminar06.sql:10: NOTICE:  policy "station_only" for relation "work_order" does not exist, skipping
DROP POLICY
drop policy if exists app_access on work_order;
psql:/tmp/kbdb_sem06/seminar06.sql:11: NOTICE:  policy "app_access" for relation "work_order" does not exist, skipping
DROP POLICY
alter table work_order disable row level security;
ALTER TABLE
drop table if exists app_user_station;
psql:/tmp/kbdb_sem06/seminar06.sql:13: NOTICE:  table "app_user_station" does not exist, skipping
DROP TABLE
do $$ begin
  if exists (select from pg_roles where rolname = 'plant_app') then
    execute 'drop owned by plant_app'; execute 'drop role plant_app'; end if;
  if exists (select from pg_roles where rolname = 'dispatcher_north') then
    execute 'drop owned by dispatcher_north'; execute 'drop role dispatcher_north'; end if;
end $$;
DO
-- =====================================================================
--  B5.1 · Роль приложения plant_app (принцип минимальных привилегий)
--  Права: читать unit, part, station; читать, добавлять и изменять work_order и work_order_line.
--  Ни удалять, ни менять схему plant_app не может.
--  Ожидается: в проверке ниже insert проходит, delete — ERROR: permission denied for table work_order
-- =====================================================================
create role plant_app login password 'app';
CREATE ROLE
grant usage on schema public to plant_app;
GRANT
grant select on unit, part, station to plant_app;
GRANT
grant select, insert, update on work_order, work_order_line to plant_app;
GRANT
grant usage, select on sequence work_order_id_seq to plant_app;
GRANT
-- проверка (каждое действие — в транзакции с откатом: данные не меняются)
set role plant_app;
SET
begin; insert into work_order (unit_id, created_at, status, title) values ('K-1', now(), 'new', 'Проверка прав'); rollback;
BEGIN
INSERT 0 1
ROLLBACK
begin; delete from work_order where id = 1; rollback;
BEGIN
psql:/tmp/kbdb_sem06/seminar06.sql:39: ERROR:  permission denied for table work_order
ROLLBACK
reset role;
RESET
-- =====================================================================
--  B5.2 · Политика защиты строк: диспетчер видит только свою площадку
--  Таблица app_user_station: какая роль за какую площадку отвечает.
--  Напишите политику station_only на work_order и включите защиту строк.
--  Ожидается: под dispatcher_north — 11 360 заявок, только K-1…K-4;
--             вставка заявки для 'P-1' — ERROR: new row violates row-level security policy;
--             update заявок 'P-1' — UPDATE 0
-- =====================================================================
create table app_user_station (role_name text primary key, station_id int not null references station (id));
CREATE TABLE
insert into app_user_station values ('dispatcher_north', 1);
INSERT 0 1
create role dispatcher_north login password 'north';
CREATE ROLE
grant select, insert, update on work_order to dispatcher_north;
GRANT
grant select on unit, app_user_station to dispatcher_north;
GRANT
grant usage on schema public to dispatcher_north;
GRANT
grant usage, select on sequence work_order_id_seq to dispatcher_north;
GRANT
alter table work_order enable row level security;
ALTER TABLE
create policy app_access on work_order for all to plant_app using (true) with check (true);
CREATE POLICY
create policy station_only on work_order for all to dispatcher_north
using (exists (select 1 from unit u join app_user_station a on a.station_id = u.station_id
               where u.id = work_order.unit_id and a.role_name = current_user))
with check (exists (select 1 from unit u join app_user_station a on a.station_id = u.station_id
                    where u.id = work_order.unit_id and a.role_name = current_user));
CREATE POLICY
-- проверка
set role dispatcher_north;
SET
select count(*) as visible_orders from work_order;
 visible_orders 
----------------
          11360
(1 row)

select unit_id, count(*) from work_order group by unit_id order by unit_id;
 unit_id | count 
---------+-------
 K-1     |  2802
 K-2     |  2830
 K-3     |  2928
 K-4     |  2800
(4 rows)

begin; insert into work_order (unit_id, created_at, status, title) values ('P-1', now(), 'new', 'Чужая площадка'); rollback;
BEGIN
psql:/tmp/kbdb_sem06/seminar06.sql:73: ERROR:  new row violates row-level security policy for table "work_order"
ROLLBACK
begin; update work_order set status = 'cancelled' where unit_id = 'P-1'; rollback;
BEGIN
UPDATE 0
ROLLBACK
reset role;
RESET
select count(*) as all_orders from work_order;           -- student — суперпользователь: политика его не ограничивает
 all_orders 
------------
      20000
(1 row)

-- уборка, чтобы политика не мешала задачам B1–B4 (не менять)
drop policy if exists station_only on work_order;
DROP POLICY
drop policy if exists app_access on work_order;
DROP POLICY
alter table work_order disable row level security;
ALTER TABLE
```

plant_app имеет SELECT, INSERT, UPDATE, но не DELETE. RLS ограничивает dispatcher_north по station_id. student является суперпользователем и обходит RLS.

### B6. Интеграционные тесты

До исправления:

```text
============================= test session starts =============================
platform win32 -- Python 3.14.2, pytest-9.2.0, pluggy-1.7.0 -- C:\Games\sem1\kbdb-seminar01-2026\.venv\Scripts\python.exe
cachedir: .pytest_cache
rootdir: C:\Games\sem1\kbdb-seminar01-2026
collecting ... collected 3 items

seminar06/tests/test_data_layer.py::test_schema_loaded PASSED            [ 33%]
seminar06/tests/test_data_layer.py::test_orders_page_has_no_n_plus_1 FAILED [ 66%]
seminar06/tests/test_data_layer.py::test_negative_qty_rejected PASSED    [100%]

================================== FAILURES ===================================
______________________ test_orders_page_has_no_n_plus_1 _______________________
seminar06\tests\test_data_layer.py:73: in test_orders_page_has_no_n_plus_1
    assert q.count <= 3, f"страница делает {q.count} запросов — проблема N+1"
E   AssertionError: страница делает 231 запросов — проблема N+1
E   assert 231 <= 3
E    +  where 231 = <db.count_queries.<locals>.Result object at 0x000001E3BA5AEE40>.count
============================== warnings summary ===============================
seminar06/tests/test_data_layer.py::test_schema_loaded
  C:\Games\sem1\kbdb-seminar01-2026\seminar06\tests\test_data_layer.py:54: DeprecationWarning: testcontainers.postgres is deprecated, use testcontainers.community.postgres instead
    from testcontainers.postgres import PostgresContainer

-- Docs: https://docs.pytest.org/en/stable/how-to/capture-warnings.html
=========================== short test summary info ===========================
FAILED seminar06/tests/test_data_layer.py::test_orders_page_has_no_n_plus_1
============== 1 failed, 2 passed, 1 warning in 83.00s (0:01:23) ==============
```

После исправления:

```text
============================= test session starts =============================
platform win32 -- Python 3.14.2, pytest-9.2.0, pluggy-1.7.0 -- C:\Games\sem1\kbdb-seminar01-2026\.venv\Scripts\python.exe
cachedir: .pytest_cache
rootdir: C:\Games\sem1\kbdb-seminar01-2026
collecting ... collected 3 items

seminar06/tests/test_data_layer.py::test_schema_loaded PASSED            [ 33%]
seminar06/tests/test_data_layer.py::test_orders_page_has_no_n_plus_1 PASSED [ 66%]
seminar06/tests/test_data_layer.py::test_negative_qty_rejected PASSED    [100%]

============================== warnings summary ===============================
seminar06/tests/test_data_layer.py::test_schema_loaded
  C:\Games\sem1\kbdb-seminar01-2026\seminar06\tests\test_data_layer.py:54: DeprecationWarning: testcontainers.postgres is deprecated, use testcontainers.community.postgres instead
    from testcontainers.postgres import PostgresContainer

-- Docs: https://docs.pytest.org/en/stable/how-to/capture-warnings.html
======================== 3 passed, 1 warning in 6.07s =========================
```
