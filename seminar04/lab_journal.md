# Журнал лаборатории транзакций. Семинар 4

Данилов А.Д., ИУ1-72Б

Опыты проведены в двух независимых сессиях A и B PostgreSQL. Перед каждым вариантом восстановлены исходные лабораторные данные. Для каждой задачи приведены выполненные команды, фактический вывод psql и объяснение результата. Нумерация шагов общая для обеих сессий.

Версия PostgreSQL: 17.11

## Задача 1. Атомарность

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 4 [A]
update lab_stock set qty = qty - 2 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 5 [A]
update lab_stock set qty = qty - 5 where station = 'Восточная' and part_code = '6312';
ERROR:  23514: new row for relation "lab_stock" violates check constraint "lab_stock_qty_check"
DETAIL:  Failing row contains (Восточная, 6312, -1, 1).
SCHEMA NAME:  public
TABLE NAME:  lab_stock
CONSTRAINT NAME:  lab_stock_qty_check
LOCATION:  ExecConstraints, execMain.c:2074
SQLSTATE 23514
Step 6 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
ERROR:  25P02: current transaction is aborted, commands ignored until end of transaction block
LOCATION:  exec_simple_query, postgres.c:1141
SQLSTATE 25P02
Step 7 [A]
commit;
ROLLBACK
SQLSTATE 00000
Step 8 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
  10
(1 row)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
```

Read Committed. Отрицательный остаток нарушает CHECK (23514), после чего транзакция прервана (25P02; в интерактивном приглашении это !). COMMIT отвечает ROLLBACK, поэтому первое списание тоже отменяется. Остаток Северной снова 10.

## Задача 1. Вариант с SAVEPOINT

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 4 [A]
update lab_stock set qty = qty - 2 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 5 [A]
savepoint before_east;
SAVEPOINT
SQLSTATE 00000
Step 6 [A]
update lab_stock set qty = qty - 5 where station = 'Восточная' and part_code = '6312';
ERROR:  23514: new row for relation "lab_stock" violates check constraint "lab_stock_qty_check"
DETAIL:  Failing row contains (Восточная, 6312, -1, 1).
SCHEMA NAME:  public
TABLE NAME:  lab_stock
CONSTRAINT NAME:  lab_stock_qty_check
LOCATION:  ExecConstraints, execMain.c:2074
SQLSTATE 23514
Step 7 [A]
rollback to savepoint before_east;
ROLLBACK
SQLSTATE 00000
Step 8 [A]
update lab_stock set qty = qty - 4 where station = 'Восточная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 9 [A]
commit;
COMMIT
SQLSTATE 00000
Step 10 [A]
select station, qty from lab_stock where part_code = '6312' order by station;
  station  | qty 
-----------+-----
 Восточная |   0
 Северная  |   8
(2 rows)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
```

SAVEPOINT сохраняет первое списание. ROLLBACK TO отменяет только действия после точки сохранения и позволяет продолжить транзакцию. Остатки: Северная 8, Восточная 0.

## Задача 2. Миграция severity в справочник

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
select id, unit_id, quote_literal(severity) as severity from lab_event where severity not in ('info','warning','alarm','unplanned_stop') order by id;
 id | unit_id |  severity  
----+---------+------------
 10 | P-1     | 'warning '
 11 | P-2     | 'Alarm'
(2 rows)

SQLSTATE 00000
Step 4 [A]
begin;
BEGIN
create table lab_severity (
    id int generated always as identity primary key,
    code text not null unique,
    rank int not null unique check (rank between 1 and 4)
);
CREATE TABLE
insert into lab_severity (code, rank) values
    ('info', 1), ('warning', 2), ('alarm', 3), ('unplanned_stop', 4);
INSERT 0 4
alter table lab_event add column severity_id int references lab_severity(id);
ALTER TABLE
update lab_event e set severity_id = s.id
from lab_severity s
where s.code = e.severity;
UPDATE 24
alter table lab_event alter column severity_id set not null;
psql:/tmp/kbdb_sem04/run.hmCaAc/task2_bad.sql:13: ERROR:  23502: column "severity_id" of relation "lab_event" contains null values
SCHEMA NAME:  public
TABLE NAME:  lab_event
COLUMN NAME:  severity_id
LOCATION:  ATRewriteTable, tablecmds.c:6288
alter table lab_event drop column severity;
psql:/tmp/kbdb_sem04/run.hmCaAc/task2_bad.sql:14: ERROR:  25P02: current transaction is aborted, commands ignored until end of transaction block
LOCATION:  exec_simple_query, postgres.c:1141
commit;
ROLLBACK
SQLSTATE 00000
Step 5 [A]
select to_regclass('public.lab_severity') is null as dictionary_absent;
 dictionary_absent 
-------------------
 t
(1 row)

SQLSTATE 00000
Step 6 [A]
select column_name from information_schema.columns where table_schema='public' and table_name='lab_event' and column_name in ('severity','severity_id');
 column_name 
-------------
 severity
(1 row)

SQLSTATE 00000
Step 7 [A]
begin;
BEGIN
create table lab_severity (
    id int generated always as identity primary key,
    code text not null unique,
    rank int not null unique check (rank between 1 and 4)
);
CREATE TABLE
insert into lab_severity (code, rank) values
    ('info', 1), ('warning', 2), ('alarm', 3), ('unplanned_stop', 4);
INSERT 0 4
alter table lab_event add column severity_id int references lab_severity(id);
ALTER TABLE
update lab_event e set severity_id = s.id
from lab_severity s
where s.code = lower(trim(e.severity));
UPDATE 26
alter table lab_event alter column severity_id set not null;
ALTER TABLE
alter table lab_event drop column severity;
ALTER TABLE
commit;
COMMIT
select s.code, count(*)
from lab_event e join lab_severity s on s.id = e.severity_id
group by s.code, s.rank order by s.rank;
      code      | count 
----------------+-------
 info           |    15
 warning        |     5
 alarm          |     4
 unplanned_stop |     2
(4 rows)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
```

Read Committed. Не сопоставились warning с конечным пробелом и Alarm с заглавной буквой. LOWER(TRIM(...)) нормализует оба значения. В PostgreSQL обычный DDL транзакционен: после отката справочник исчез, старый столбец сохранился. В MySQL и Oracle многие DDL-команды вызывают неявный COMMIT, поэтому такой же откат всей последовательности не гарантируется.

## Задача 3. Потерянное обновление

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 5 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
  10
(1 row)

SQLSTATE 00000
Step 7 [A]
update lab_stock set qty = 8 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 8 [A]
commit;
COMMIT
SQLSTATE 00000
Step 11 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
   8
(1 row)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin;
BEGIN
SQLSTATE 00000
Step 6 [B]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
  10
(1 row)

SQLSTATE 00000
Step 9 [B]
update lab_stock set qty = 8 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 10 [B]
commit;
COMMIT
SQLSTATE 00000
```

Read Committed. Оба кладовщика прочитали 10 и вычислили 8. Второй UPDATE записал устаревший результат поверх уже изменённой строки. Ограничения не нарушены, поэтому ошибки нет. Правильный остаток — 6. Исправления показаны в задаче 4.

## Задача 4а. Атомарный UPDATE

Проверка ожидания: сессия B действительно заблокирована (pg_blocking_pids).

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 5 [A]
update lab_stock set qty = qty - 2 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 7 [A]
commit;
COMMIT
SQLSTATE 00000
Step 9 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
   6
(1 row)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin;
BEGIN
SQLSTATE 00000
Step 6 [B]
update lab_stock set qty = qty - 2 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 8 [B]
commit;
COMMIT
SQLSTATE 00000
```

Read Committed. B ждёт освобождения блокировки строки. После COMMIT в A PostgreSQL применяет выражение qty - 2 к актуальной версии строки: 8 - 2 = 6.

## Задача 4а. Проверка достаточности остатка

Проверка ожидания: сессия B действительно заблокирована (pg_blocking_pids).

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 5 [A]
update lab_stock set qty = qty - 8 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 7 [A]
commit;
COMMIT
SQLSTATE 00000
Step 9 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
   2
(1 row)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin;
BEGIN
SQLSTATE 00000
Step 6 [B]
update lab_stock set qty = qty - 3 where station = 'Северная' and part_code = '6312' and qty >= 3;
UPDATE 0
SQLSTATE 00000
Step 8 [B]
commit;
COMMIT
SQLSTATE 00000
```

После ожидания условие qty >= 3 проверено заново. Осталось 2, поэтому B не обновил ни одной строки (UPDATE 0).

## Задача 4б. SELECT FOR UPDATE

Проверка ожидания: сессия B действительно заблокирована (pg_blocking_pids).

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 5 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312' for update;
 qty 
-----
  10
(1 row)

SQLSTATE 00000
Step 7 [A]
update lab_stock set qty = 8 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 8 [A]
commit;
COMMIT
SQLSTATE 00000
Step 11 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
   6
(1 row)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin;
BEGIN
SQLSTATE 00000
Step 6 [B]
select qty from lab_stock where station = 'Северная' and part_code = '6312' for update;
 qty 
-----
   8
(1 row)

SQLSTATE 00000
Step 9 [B]
update lab_stock set qty = 6 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 10 [B]
commit;
COMMIT
SQLSTATE 00000
```

Read Committed. Блокировка берётся уже при чтении, а не при UPDATE. B читает 8 после фиксации A. Подход нужен, когда расчёт или проверка бизнес-правила выполняется между чтением и записью и не сводится к одному UPDATE.

## Задача 4в. Repeatable Read и повтор

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin isolation level repeatable read;
BEGIN
SQLSTATE 00000
Step 5 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
  10
(1 row)

SQLSTATE 00000
Step 7 [A]
update lab_stock set qty = 8 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 8 [A]
commit;
COMMIT
SQLSTATE 00000
Step 15 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
   6
(1 row)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin isolation level repeatable read;
BEGIN
SQLSTATE 00000
Step 6 [B]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
  10
(1 row)

SQLSTATE 00000
Step 9 [B]
update lab_stock set qty = 8 where station = 'Северная' and part_code = '6312';
ERROR:  40001: could not serialize access due to concurrent update
LOCATION:  ExecUpdate, nodeModifyTable.c:2415
SQLSTATE 40001
Step 10 [B]
rollback;
ROLLBACK
SQLSTATE 00000
Step 11 [B]
begin isolation level repeatable read;
BEGIN
SQLSTATE 00000
Step 12 [B]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
   8
(1 row)

SQLSTATE 00000
Step 13 [B]
update lab_stock set qty = 6 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 14 [B]
commit;
COMMIT
SQLSTATE 00000
```

Снимок B устарел, изменение строки вызывает ошибку сериализации 40001. Повторять нужно всю транзакцию, включая чтение и расчёт, иначе приложение снова использует старое значение.

## Задача 5. Неповторяемое чтение (read committed)

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin isolation level read committed;
BEGIN
SQLSTATE 00000
Step 4 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
  10
(1 row)

SQLSTATE 00000
Step 6 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
   7
(1 row)

SQLSTATE 00000
Step 7 [A]
commit;
COMMIT
SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 5 [B]
update lab_stock set qty = 7 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
```

Read Committed: каждое выражение SELECT получает новый снимок, поэтому чтения дают 10 и 7.

## Задача 5. Неповторяемое чтение (repeatable read)

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin isolation level repeatable read;
BEGIN
SQLSTATE 00000
Step 4 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
  10
(1 row)

SQLSTATE 00000
Step 6 [A]
select qty from lab_stock where station = 'Северная' and part_code = '6312';
 qty 
-----
  10
(1 row)

SQLSTATE 00000
Step 7 [A]
commit;
COMMIT
SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 5 [B]
update lab_stock set qty = 7 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
```

Repeatable Read: снимок устанавливается при первом запросе к данным и сохраняется до конца транзакции. Оба чтения дают 10. Это удобно для согласованного отчёта из нескольких запросов.

## Задача 6. Фантомное чтение (read committed)

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin isolation level read committed;
BEGIN
SQLSTATE 00000
Step 4 [A]
select count(*) from lab_job where status = 'new';
 count 
-------
     6
(1 row)

SQLSTATE 00000
Step 6 [A]
select count(*) from lab_job where status = 'new';
 count 
-------
     7
(1 row)

SQLSTATE 00000
Step 7 [A]
commit;
COMMIT
SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 5 [B]
insert into lab_job (id, unit_id, task) values (7, 'K-2', 'Проверить муфту');
INSERT 0 1
SQLSTATE 00000
```

Read Committed: число новых заявок изменилось с 6 до 7 — появилась строка, удовлетворяющая тому же условию (фантом).

## Задача 6. Фантомное чтение (repeatable read)

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin isolation level repeatable read;
BEGIN
SQLSTATE 00000
Step 4 [A]
select count(*) from lab_job where status = 'new';
 count 
-------
     6
(1 row)

SQLSTATE 00000
Step 6 [A]
select count(*) from lab_job where status = 'new';
 count 
-------
     6
(1 row)

SQLSTATE 00000
Step 7 [A]
commit;
COMMIT
SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 5 [B]
insert into lab_job (id, unit_id, task) values (7, 'K-2', 'Проверить муфту');
INSERT 0 1
SQLSTATE 00000
```

Стандарт SQL допускает фантомы на Repeatable Read, но PostgreSQL использует стабильный снимок, поэтому оба чтения дают 6.

## Задача 7. Аномалия сериализации (repeatable read)

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin isolation level repeatable read;
BEGIN
SQLSTATE 00000
Step 5 [A]
select count(*) from lab_unit_state where station = 'Северная' and status = 'in_service';
 count 
-------
     2
(1 row)

SQLSTATE 00000
Step 7 [A]
update lab_unit_state set status = 'reserve' where unit_id = 'K-1';
UPDATE 1
SQLSTATE 00000
Step 9 [A]
commit;
COMMIT
SQLSTATE 00000
Step 11 [A]
select unit_id, status from lab_unit_state order by unit_id;
 unit_id | status  
---------+---------
 K-1     | reserve
 K-2     | repair
 K-3     | reserve
 K-4     | reserve
(4 rows)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin isolation level repeatable read;
BEGIN
SQLSTATE 00000
Step 6 [B]
select count(*) from lab_unit_state where station = 'Северная' and status = 'in_service';
 count 
-------
     2
(1 row)

SQLSTATE 00000
Step 8 [B]
update lab_unit_state set status = 'reserve' where unit_id = 'K-3';
UPDATE 1
SQLSTATE 00000
Step 10 [B]
commit;
COMMIT
SQLSTATE 00000
```

Обе транзакции видят два работающих агрегата и изменяют разные строки. Блокировка только изменяемой строки не защищает общее правило: в итоге в работе 0 (write skew).

## Задача 7. Аномалия сериализации (serializable)

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin isolation level serializable;
BEGIN
SQLSTATE 00000
Step 5 [A]
select count(*) from lab_unit_state where station = 'Северная' and status = 'in_service';
 count 
-------
     2
(1 row)

SQLSTATE 00000
Step 7 [A]
update lab_unit_state set status = 'reserve' where unit_id = 'K-1';
UPDATE 1
SQLSTATE 00000
Step 9 [A]
commit;
COMMIT
SQLSTATE 00000
Step 11 [A]
select unit_id, status from lab_unit_state order by unit_id;
 unit_id |   status   
---------+------------
 K-1     | reserve
 K-2     | repair
 K-3     | in_service
 K-4     | reserve
(4 rows)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin isolation level serializable;
BEGIN
SQLSTATE 00000
Step 6 [B]
select count(*) from lab_unit_state where station = 'Северная' and status = 'in_service';
 count 
-------
     2
(1 row)

SQLSTATE 00000
Step 8 [B]
update lab_unit_state set status = 'reserve' where unit_id = 'K-3';
UPDATE 1
SQLSTATE 00000
Step 10 [B]
commit;
ERROR:  40001: could not serialize access due to read/write dependencies among transactions
DETAIL:  Reason code: Canceled on identification as a pivot, during commit attempt.
HINT:  The transaction might succeed if retried.
LOCATION:  PreCommit_CheckForSerializationFailure, predicate.c:4713
SQLSTATE 40001
```

Serializable выявляет цикл зависимостей чтения и записи: одна транзакция отклонена с 40001. В работе остаётся один агрегат. Приложение должно повторить всю отклонённую транзакцию и снова проверить правило; при одном работающем агрегате выводить его нельзя.

## Задача 8. Взаимоблокировка

Проверка ожидания: сессия A действительно заблокирована (pg_blocking_pids).

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 5 [A]
update lab_stock set qty = qty - 1 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 7 [A]
update lab_stock set qty = qty + 1 where station = 'Восточная' and part_code = '6312';
ERROR:  40P01: deadlock detected
DETAIL:  Process 6831 waits for ShareLock on transaction 988; blocked by process 6832.
Process 6832 waits for ShareLock on transaction 987; blocked by process 6831.
HINT:  See server log for query details.
CONTEXT:  while updating tuple (0,2) in relation "lab_stock"
LOCATION:  DeadLockReport, deadlock.c:1130
SQLSTATE 40P01
Step 9 [A]
commit;
ROLLBACK
SQLSTATE 00000
Step 11 [A]
select station, qty from lab_stock where part_code = '6312' order by station;
  station  | qty 
-----------+-----
 Восточная |   3
 Северная  |  11
(2 rows)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin;
BEGIN
SQLSTATE 00000
Step 6 [B]
update lab_stock set qty = qty - 1 where station = 'Восточная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 8 [B]
update lab_stock set qty = qty + 1 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 10 [B]
commit;
COMMIT
SQLSTATE 00000
```

Read Committed. Ошибка 40P01 в сессии A. A удерживала Северную и ждала Восточную, B — наоборот. Получился цикл ожиданий. Сервер прервал одну транзакцию, вторая завершилась.

## Задача 8. Единый порядок захвата

Проверка ожидания: сессия B действительно заблокирована (pg_blocking_pids).

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 5 [A]
select station, qty from lab_stock where part_code = '6312' order by station for update;
  station  | qty 
-----------+-----
 Восточная |   4
 Северная  |  10
(2 rows)

SQLSTATE 00000
Step 7 [A]
update lab_stock set qty = qty - 1 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 8 [A]
update lab_stock set qty = qty + 1 where station = 'Восточная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 9 [A]
commit;
COMMIT
SQLSTATE 00000
Step 13 [A]
select station, qty from lab_stock where part_code = '6312' order by station;
  station  | qty 
-----------+-----
 Восточная |   4
 Северная  |  10
(2 rows)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin;
BEGIN
SQLSTATE 00000
Step 6 [B]
select station, qty from lab_stock where part_code = '6312' order by station for update;
  station  | qty 
-----------+-----
 Восточная |   5
 Северная  |   9
(2 rows)

SQLSTATE 00000
Step 10 [B]
update lab_stock set qty = qty - 1 where station = 'Восточная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 11 [B]
update lab_stock set qty = qty + 1 where station = 'Северная' and part_code = '6312';
UPDATE 1
SQLSTATE 00000
Step 12 [B]
commit;
COMMIT
SQLSTATE 00000
```

Обе транзакции сначала блокируют две строки в порядке station. B ждёт, не удерживая строку, нужную A, поэтому цикл невозможен в данном сценарии. Оба переноса успешны; остатки 10 и 4, всего 14.

## Задача 9. Очередь: FOR UPDATE

Проверка ожидания: сессия B действительно заблокирована (pg_blocking_pids).

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 5 [A]
select id, task from lab_job where status = 'new' order by id limit 1 for update;
 id |         task          
----+-----------------------
  1 | Заменить подшипник №3
(1 row)

SQLSTATE 00000
Step 7 [A]
update lab_job set status = 'in_progress', worker = 'A', taken_at = now() where id = 1;
UPDATE 1
SQLSTATE 00000
Step 8 [A]
commit;
COMMIT
SQLSTATE 00000
Step 10 [A]
select id, status, worker from lab_job order by id;
 id |   status    | worker 
----+-------------+--------
  1 | in_progress | A
  2 | new         | 
  3 | new         | 
  4 | new         | 
  5 | new         | 
  6 | new         | 
(6 rows)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin;
BEGIN
SQLSTATE 00000
Step 6 [B]
select id, task from lab_job where status = 'new' order by id limit 1 for update;
 id |           task           
----+--------------------------
  2 | Проверить систему смазки
(1 row)

SQLSTATE 00000
Step 9 [B]
commit;
COMMIT
SQLSTATE 00000
```

Read Committed. B ждёт блокировку заявки 1; после COMMIT в A она уже не new, поэтому B получает заявку 2.

## Задача 9. Очередь: FOR UPDATE skip locked

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
begin;
BEGIN
SQLSTATE 00000
Step 5 [A]
select id, task from lab_job where status = 'new' order by id limit 1 for update skip locked;
 id |         task          
----+-----------------------
  1 | Заменить подшипник №3
(1 row)

SQLSTATE 00000
Step 7 [A]
update lab_job set status = 'in_progress', worker = 'A', taken_at = now() where id = 1;
UPDATE 1
SQLSTATE 00000
Step 8 [A]
commit;
COMMIT
SQLSTATE 00000
Step 10 [A]
select id, status, worker from lab_job order by id;
 id |   status    | worker 
----+-------------+--------
  1 | in_progress | A
  2 | new         | 
  3 | new         | 
  4 | new         | 
  5 | new         | 
  6 | new         | 
(6 rows)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
begin;
BEGIN
SQLSTATE 00000
Step 6 [B]
select id, task from lab_job where status = 'new' order by id limit 1 for update skip locked;
 id |           task           
----+--------------------------
  2 | Проверить систему смазки
(1 row)

SQLSTATE 00000
Step 9 [B]
commit;
COMMIT
SQLSTATE 00000
```

SKIP LOCKED пропускает заблокированную заявку 1 и сразу возвращает 2, до COMMIT в A. Если A завершится аварийно до COMMIT, его изменение откатится, заявка снова будет доступна. ORDER BY id задаёт порядок выбора свободных заявок. В опыте B только читает и блокирует заявку, но не отмечает её взятой.

## Задача 10. Оптимистическая блокировка

Сессия A (вывод psql):

```text
Step 1 [A]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 3 [A]
select qty, version from lab_stock where station = 'Северная' and part_code = '6312';
 qty | version 
-----+---------
  10 |       1
(1 row)

SQLSTATE 00000
Step 5 [A]
update lab_stock set qty = 8, version = version + 1 where station = 'Северная' and part_code = '6312' and version = 1;
UPDATE 1
SQLSTATE 00000
Step 7 [A]
select qty, version from lab_stock where station = 'Северная' and part_code = '6312';
 qty | version 
-----+---------
   8 |       2
(1 row)

SQLSTATE 00000
```

Сессия B (вывод psql):

```text
Step 2 [B]
set statement_timeout = '30s';
SET
set lock_timeout = 0;
SET
set default_transaction_isolation = 'read committed';
SET
SQLSTATE 00000
Step 4 [B]
select qty, version from lab_stock where station = 'Северная' and part_code = '6312';
 qty | version 
-----+---------
  10 |       1
(1 row)

SQLSTATE 00000
Step 6 [B]
update lab_stock set qty = 8, version = version + 1 where station = 'Северная' and part_code = '6312' and version = 1;
UPDATE 0
SQLSTATE 00000
```

Read Committed, автофиксация. A изменил версию с 1 на 2, B не нашёл строку с версией 1 (UPDATE 0). Нужно прочитать актуальные данные, пересчитать изменение и повторить с новой версией либо сообщить о конфликте. Оптимистическая блокировка удобна при редких конфликтах и длительном расчёте вне транзакции: не удерживает блокировку между чтением и записью.
