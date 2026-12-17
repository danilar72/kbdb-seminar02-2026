-- Данилов А.Д., ИУ1-72Б
-- Семинар 5. Индексы и оптимизация.
-- Запуск после setup.sql. Повторный запуск удаляет только индексы этого семинара.
\timing on
set timezone = 'Europe/Moscow';
create extension if not exists pg_trgm;
drop index if exists bt_sensor_ts, be_stop, be_message_trgm, be_attrs_gin, be_unacked, be_lower_prefix, bt_ts_btree, bt_ts_brin;

-- A1. Составной индекс и диапазон вместо приведения ts к date.

\echo @BEGIN A1_before

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts::date = '2026-09-03' order by ts;

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts::date = '2026-09-03' order by ts;

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts::date = '2026-09-03' order by ts;

\echo @END

\echo @BEGIN A1_create
create index bt_sensor_ts on big_telemetry (sensor_id, ts);
\echo @END

\echo @BEGIN A1_index_only

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts::date = '2026-09-03' order by ts;

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts::date = '2026-09-03' order by ts;

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts::date = '2026-09-03' order by ts;

\echo @END

\echo @BEGIN A1_after

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' order by ts;

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' order by ts;

explain (analyze, buffers)
select ts, value from big_telemetry where sensor_id = 11 and ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' order by ts;

\echo @END

-- A2. Частичный индекс только по аварийным остановам.

\echo @BEGIN A2_before

explain (analyze, buffers)
select ts, severity, message from big_event where unit_id = 'P-2' and severity = 'unplanned_stop' order by ts desc limit 20;

explain (analyze, buffers)
select ts, severity, message from big_event where unit_id = 'P-2' and severity = 'unplanned_stop' order by ts desc limit 20;

explain (analyze, buffers)
select ts, severity, message from big_event where unit_id = 'P-2' and severity = 'unplanned_stop' order by ts desc limit 20;

\echo @END

\echo @BEGIN A2_create
create index be_stop on big_event (unit_id, ts desc) where severity = 'unplanned_stop';
\echo @END

\echo @BEGIN A2_after

explain (analyze, buffers)
select ts, severity, message from big_event where unit_id = 'P-2' and severity = 'unplanned_stop' order by ts desc limit 20;

explain (analyze, buffers)
select ts, severity, message from big_event where unit_id = 'P-2' and severity = 'unplanned_stop' order by ts desc limit 20;

explain (analyze, buffers)
select ts, severity, message from big_event where unit_id = 'P-2' and severity = 'unplanned_stop' order by ts desc limit 20;

\echo @END

-- A3. Индекс уже есть; LATERAL читает только последнюю запись каждого датчика.

\echo @BEGIN A3_before

explain (analyze, buffers)
select distinct on (sensor_id) sensor_id, ts, value from big_telemetry order by sensor_id, ts desc;

explain (analyze, buffers)
select distinct on (sensor_id) sensor_id, ts, value from big_telemetry order by sensor_id, ts desc;

explain (analyze, buffers)
select distinct on (sensor_id) sensor_id, ts, value from big_telemetry order by sensor_id, ts desc;

\echo @END

\echo @BEGIN A3_after

explain (analyze, buffers)
select s.id as sensor_id, t.ts, t.value from sensor s cross join lateral (select ts, value from big_telemetry where sensor_id = s.id order by ts desc limit 1) t order by s.id;

explain (analyze, buffers)
select s.id as sensor_id, t.ts, t.value from sensor s cross join lateral (select ts, value from big_telemetry where sensor_id = s.id order by ts desc limit 1) t order by s.id;

explain (analyze, buffers)
select s.id as sensor_id, t.ts, t.value from sensor s cross join lateral (select ts, value from big_telemetry where sensor_id = s.id order by ts desc limit 1) t order by s.id;

\echo @END

-- A4. Триграммный GIN для поиска с ведущим %.

\echo @BEGIN A4_before

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where message like '%№ 7771';

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where message like '%№ 7771';

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where message like '%№ 7771';

\echo @END

\echo @BEGIN A4_create
create index be_message_trgm on big_event using gin (message gin_trgm_ops);
\echo @END

\echo @BEGIN A4_after

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where message like '%№ 7771';

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where message like '%№ 7771';

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where message like '%№ 7771';

\echo @END

-- A5. Сравнение общего GIN и частичного B-tree.

\echo @BEGIN A5_before

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

\echo @END

\echo @BEGIN A5_gin_create
create index be_attrs_gin on big_event using gin (attrs jsonb_path_ops);
\echo @END

\echo @BEGIN A5_gin

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

\echo @END

\echo @BEGIN A5_create
create index be_unacked on big_event (ts, unit_id) where attrs @> '{"ack": false}';
\echo @END

\echo @BEGIN A5_after

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

explain (analyze, buffers)
select unit_id, count(*) from big_event where attrs @> '{"ack": false}' and ts >= '2026-09-21 00:00+03' group by unit_id order by unit_id;

\echo @END

-- A6. Индекс по выражению с text_pattern_ops для префикса LIKE.

\echo @BEGIN A6_collation
select datcollate, datctype from pg_database where datname = current_database();
\echo @END

\echo @BEGIN A6_before

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where lower(message) like 'срабатывание защиты по вибрации № 512%';

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where lower(message) like 'срабатывание защиты по вибрации № 512%';

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where lower(message) like 'срабатывание защиты по вибрации № 512%';

\echo @END

\echo @BEGIN A6_create
create index be_lower_prefix on big_event (lower(message) text_pattern_ops);
\echo @END

\echo @BEGIN A6_after

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where lower(message) like 'срабатывание защиты по вибрации № 512%';

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where lower(message) like 'срабатывание защиты по вибрации № 512%';

explain (analyze, buffers)
select id, ts, unit_id, message from big_event where lower(message) like 'срабатывание защиты по вибрации № 512%';

\echo @END

-- A7. Сравнение B-tree и BRIN по времени. Оставляем компактный BRIN.

\echo @BEGIN A7_before

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

\echo @END

\echo @BEGIN A7_btree_create
create index bt_ts_btree on big_telemetry (ts);
\echo @END

\echo @BEGIN A7_btree

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

\echo @END

\echo @BEGIN A7_btree_size
select pg_size_pretty(pg_relation_size('bt_ts_btree')) as size;
\echo @END

drop index bt_ts_btree;

\echo @BEGIN A7_brin_create
create index bt_ts_brin on big_telemetry using brin (ts) with (pages_per_range = 32);
\echo @END

\echo @BEGIN A7_brin

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

explain (analyze, buffers)
select date_trunc('hour', ts) as hour, sensor_id, round(avg(value), 2) as avg_value from big_telemetry where ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' group by 1, 2 order by 1, 2;

\echo @END

\echo @BEGIN A7_brin_size
select pg_size_pretty(pg_relation_size('bt_ts_brin')) as size;
\echo @END

-- Проверка эквивалентности переписанных запросов (пустая разность).

\echo @BEGIN A1_equivalence
with old_q as (select ts, value from big_telemetry where sensor_id = 11 and ts::date = '2026-09-03' order by ts), new_q as (select ts, value from big_telemetry where sensor_id = 11 and ts >= '2026-09-03 00:00+03' and ts < '2026-09-04 00:00+03' order by ts) select (select count(*) from ((select * from old_q) except all (select * from new_q)) x) + (select count(*) from ((select * from new_q) except all (select * from old_q)) y) as differing_rows;
\echo @END

\echo @BEGIN A3_equivalence
with old_q as (select distinct on (sensor_id) sensor_id, ts, value from big_telemetry order by sensor_id, ts desc), new_q as (select s.id as sensor_id, t.ts, t.value from sensor s cross join lateral (select ts, value from big_telemetry where sensor_id = s.id order by ts desc limit 1) t order by s.id) select (select count(*) from ((select * from old_q) except all (select * from new_q)) x) + (select count(*) from ((select * from new_q) except all (select * from old_q)) y) as differing_rows;
\echo @END

-- A8. Цена индексов: одинаковые данные, две копии.

drop table if exists ev_bare, ev_indexed;
create table ev_bare (like big_event);
create table ev_indexed (like big_event including all);

\echo @BEGIN A8_bare

explain (analyze, buffers)
insert into ev_bare select * from big_event where id <= 100000;

\echo @END

\echo @BEGIN A8_indexed

explain (analyze, buffers)
insert into ev_indexed overriding system value select * from big_event where id <= 100000;

\echo @END

\echo @BEGIN A8_counts
select (select count(*) from ev_bare) as bare, (select count(*) from ev_indexed) as indexed;
\echo @END

\echo @BEGIN A8_sizes
select relname, pg_size_pretty(pg_table_size(oid)) as table_size, pg_size_pretty(pg_indexes_size(oid)) as indexes_size from pg_class where relnamespace = 'public'::regnamespace and relname in ('ev_bare','ev_indexed','big_event','big_telemetry') order by relname;
\echo @END

select pg_stat_force_next_flush();
select pg_stat_clear_snapshot();

\echo @BEGIN A8_stats
select relname, indexrelname, idx_scan, pg_size_pretty(pg_relation_size(indexrelid)) as size, pg_relation_size(indexrelid) as bytes from pg_stat_user_indexes where relname in ('big_event','big_telemetry') order by bytes desc, indexrelname;
\echo @END

\echo @BEGIN A8_copy_stats
select indexrelname, pg_size_pretty(pg_relation_size(indexrelid)) as size from pg_stat_user_indexes where relname = 'ev_indexed' order by pg_relation_size(indexrelid) desc;
\echo @END

drop table ev_bare, ev_indexed;
