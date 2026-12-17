# Отчёт. Семинар 5–6. Индексы и слой данных

Данилов А.Д., ИУ1-72Б

## Часть A. Оптимизация

Время — минимальное Execution Time из трёх запусков; A8 — одна вставка в каждую пустую копию.

| Задача | До, мс | После, мс | Ускорение | Решение |
|---|---:|---:|---:|---|
| A1 | 50.457 | 0.657 | 76.8× | Составной B-tree + диапазон |
| A2 | 23.973 | 0.088 | 272.4× | Частичный B-tree |
| A3 | 2111.185 | 0.174 | 12133.2× | LATERAL + индекс A1 |
| A4 | 46.180 | 1.665 | 27.7× | GIN pg_trgm |
| A5 | 59.651 | 0.466 | 128.0× | Частичный B-tree |
| A6 | 99.820 | 0.243 | 410.8× | B-tree по выражению |
| A7 | 59.276 | 14.637 | 4.0× | BRIN |

### A1. Составной B-tree + диапазон

Составной B-tree (sensor_id, ts) позволяет найти диапазон времени конкретного датчика. Приведение ts::date мешает использовать временную часть индекса; диапазон полуоткрытый и сохраняет результат.

До:

```text
Gather Merge  (cost=43507.41..43591.88 rows=724 width=14) (actual time=48.219..50.372 rows=1440 loops=1)
Buffers: shared hit=3464 read=16462
->  Sort  (cost=42507.38..42508.29 rows=362 width=14) (actual time=45.531..45.551 rows=480 loops=3)
Sort Method: quicksort  Memory: 39kB
Buffers: shared hit=3464 read=16462
Worker 0:  Sort Method: quicksort  Memory: 42kB
Worker 1:  Sort Method: quicksort  Memory: 38kB
->  Parallel Seq Scan on big_telemetry  (cost=0.00..42492.00 rows=362 width=14) (actual time=35.872..45.273 rows=480 loops=3)
Filter: ((sensor_id = 11) AND ((ts)::date = '2026-09-03'::date))
Rows Removed by Filter: 1036320
Buffers: shared hit=3350 read=16462
Execution Time: 50.457 ms
```


Только индекс, исходный запрос (лучшее время 50.118 мс):

```text
Gather Merge  (cost=26072.84..26157.31 rows=724 width=14) (actual time=47.088..49.962 rows=1440 loops=1)
Buffers: shared hit=16 read=20477 written=2
->  Sort  (cost=25072.81..25073.72 rows=362 width=14) (actual time=43.512..43.532 rows=480 loops=3)
Sort Method: quicksort  Memory: 44kB
Buffers: shared hit=16 read=20477 written=2
Worker 0:  Sort Method: quicksort  Memory: 36kB
Worker 1:  Sort Method: quicksort  Memory: 38kB
->  Parallel Bitmap Heap Scan on big_telemetry  (cost=3979.13..25057.43 rows=362 width=14) (actual time=35.754..43.401 rows=480 loops=3)
Filter: ((ts)::date = '2026-09-03'::date)
Rows Removed by Filter: 57120
Buffers: shared read=20477 written=2
->  Bitmap Index Scan on bt_sensor_ts  (cost=0.00..3978.91 rows=173664 width=0) (actual time=8.238..8.239 rows=172800 loops=1)
Index Cond: (sensor_id = 11)
Buffers: shared read=665
Execution Time: 50.118 ms
```


Диапазон (лучшее время 0.657 мс):

```text
Sort  (cost=4688.81..4692.49 rows=1473 width=14) (actual time=0.493..0.550 rows=1440 loops=1)
Sort Method: quicksort  Memory: 94kB
Buffers: shared hit=174
->  Bitmap Heap Scan on big_telemetry  (cost=43.21..4611.30 rows=1473 width=14) (actual time=0.084..0.329 rows=1440 loops=1)
Buffers: shared hit=174
->  Bitmap Index Scan on bt_sensor_ts  (cost=0.00..42.84 rows=1473 width=0) (actual time=0.064..0.064 rows=1440 loops=1)
Index Cond: ((sensor_id = 11) AND (ts >= '2026-09-03 00:00:00+03'::timestamp with time zone) AND (ts < '2026-09-04 00:00:00+03'::timestamp with time zone))
Buffers: shared hit=8
Execution Time: 0.657 ms
```


Проверка эквивалентности:

```text
differing_rows 
----------------
              0
(1 row)

Time: 76.027 ms
```


### A2. Частичный B-tree

Частичный индекс содержит только аварийные остановы, уже упорядоченные по времени внутри агрегата. Индекс только по unit_id потребовал бы фильтрации и сортировки.

До:

```text
Limit  (cost=15886.57..15888.90 rows=20 width=69) (actual time=20.955..23.925 rows=20 loops=1)
Buffers: shared hit=306 read=11561
->  Gather Merge  (cost=15886.57..15961.47 rows=642 width=69) (actual time=20.954..23.920 rows=20 loops=1)
Buffers: shared hit=306 read=11561
->  Sort  (cost=14886.54..14887.34 rows=321 width=69) (actual time=18.178..18.180 rows=16 loops=3)
Sort Method: top-N heapsort  Memory: 30kB
Buffers: shared hit=306 read=11561
Worker 0:  Sort Method: top-N heapsort  Memory: 30kB
Worker 1:  Sort Method: top-N heapsort  Memory: 30kB
->  Parallel Seq Scan on big_event  (cost=0.00..14878.00 rows=321 width=69) (actual time=0.153..17.915 rows=248 loops=3)
Filter: ((unit_id = 'P-2'::text) AND (severity = 'unplanned_stop'::text))
Rows Removed by Filter: 166418
Buffers: shared hit=192 read=11561
Execution Time: 23.973 ms
```


После (лучшее время 0.088 мс):

```text
Limit  (cost=0.28..77.70 rows=20 width=69) (actual time=0.030..0.050 rows=20 loops=1)
Buffers: shared hit=20 read=2
->  Index Scan using be_stop on big_event  (cost=0.28..2984.69 rows=771 width=69) (actual time=0.029..0.047 rows=20 loops=1)
Index Cond: (unit_id = 'P-2'::text)
Buffers: shared hit=20 read=2
Buffers: shared hit=25 read=1
Execution Time: 0.088 ms
```


### A3. LATERAL + индекс A1

LATERAL выполняет поиск последнего значения для каждого из 18 датчиков. Внутренний LIMIT 1 и обратное чтение индекса исключают сортировку миллионов строк. Число loops видно в плане.

До:

```text
Unique  (cost=513926.94..529478.94 rows=18 width=18) (actual time=1695.280..2103.951 rows=18 loops=1)
Buffers: shared hit=15808 read=4004, temp read=25118 written=25167
->  Sort  (cost=513926.94..521702.94 rows=3110400 width=18) (actual time=1695.278..1957.975 rows=3110400 loops=1)
Sort Method: external merge  Disk: 100504kB
Buffers: shared hit=15808 read=4004, temp read=25118 written=25167
->  Seq Scan on big_telemetry  (cost=0.00..50916.00 rows=3110400 width=18) (actual time=30.438..237.481 rows=3110400 loops=1)
Buffers: shared hit=15808 read=4004
Execution Time: 2111.185 ms
```


После (лучшее время 0.174 мс):

```text
Sort  (cost=18.31..18.35 rows=18 width=18) (actual time=0.106..0.107 rows=18 loops=1)
Sort Method: quicksort  Memory: 25kB
Buffers: shared hit=73
->  Nested Loop  (cost=0.43..17.93 rows=18 width=18) (actual time=0.020..0.097 rows=18 loops=1)
Buffers: shared hit=73
->  Seq Scan on sensor s  (cost=0.00..1.18 rows=18 width=4) (actual time=0.005..0.006 rows=18 loops=1)
Buffers: shared hit=1
->  Limit  (cost=0.43..0.92 rows=1 width=14) (actual time=0.005..0.005 rows=1 loops=18)
Buffers: shared hit=72
->  Index Scan Backward using bt_sensor_ts on big_telemetry  (cost=0.43..84793.69 rows=172800 width=14) (actual time=0.004..0.004 rows=1 loops=18)
Index Cond: (sensor_id = s.id)
Buffers: shared hit=72
Execution Time: 0.174 ms
```


Проверка эквивалентности:

```text
differing_rows 
----------------
              0
(1 row)

Time: 2124.271 ms (00:02.124)
```


### A4. GIN pg_trgm

Начальный % не задаёт префикс B-tree. GIN с pg_trgm находит кандидатов по триграммам и проверяет LIKE.

До:

```text
Gather  (cost=1000.00..15362.17 rows=50 width=76) (actual time=2.048..46.153 rows=50 loops=1)
Buffers: shared hit=308 read=11445 written=2
->  Parallel Seq Scan on big_event  (cost=0.00..14357.17 rows=21 width=76) (actual time=1.524..30.521 rows=17 loops=3)
Filter: (message ~~ '%№ 7771'::text)
Rows Removed by Filter: 166650
Buffers: shared hit=308 read=11445 written=2
Execution Time: 46.180 ms
```


После (лучшее время 1.665 мс):

```text
Bitmap Heap Scan on big_event  (cost=106.18..297.02 rows=50 width=76) (actual time=1.245..1.539 rows=50 loops=1)
Buffers: shared hit=87
->  Bitmap Index Scan on be_message_trgm  (cost=0.00..106.16 rows=50 width=0) (actual time=1.218..1.219 rows=50 loops=1)
Index Cond: (message ~~ '%№ 7771'::text)
Buffers: shared hit=37
Buffers: shared hit=1
Execution Time: 1.665 ms
```


### A5. Частичный B-tree

GIN по JSONB отбирает неподтверждённые события за весь период. Частичный B-tree (ts, unit_id) содержит только ack=false и ограничивает поиск временем; возможен Index Only Scan.

До:

```text
Finalize GroupAggregate  (cost=15888.98..15892.83 rows=7 width=12) (actual time=53.431..59.585 rows=7 loops=1)
Buffers: shared hit=694 read=11173
->  Gather Merge  (cost=15888.98..15892.69 rows=14 width=12) (actual time=53.416..59.572 rows=21 loops=1)
Buffers: shared hit=694 read=11173
->  Partial GroupAggregate  (cost=14888.95..14891.05 rows=7 width=12) (actual time=39.070..39.103 rows=7 loops=3)
Buffers: shared hit=694 read=11173
->  Sort  (cost=14888.95..14889.63 rows=271 width=4) (actual time=39.057..39.070 rows=229 loops=3)
Sort Method: quicksort  Memory: 25kB
Buffers: shared hit=694 read=11173
Worker 0:  Sort Method: quicksort  Memory: 25kB
Worker 1:  Sort Method: quicksort  Memory: 25kB
->  Parallel Seq Scan on big_event  (cost=0.00..14878.00 rows=271 width=4) (actual time=35.870..38.742 rows=229 loops=3)
Filter: ((attrs @> '{"ack": false}'::jsonb) AND (ts >= '2026-09-21 00:00:00+03'::timestamp with time zone))
Rows Removed by Filter: 166437
Buffers: shared hit=580 read=11173
Execution Time: 59.651 ms
```


Вариант GIN (лучшее время 10.682 мс):

```text
GroupAggregate  (cost=12128.15..12133.10 rows=7 width=12) (actual time=10.464..10.538 rows=7 loops=1)
Buffers: shared hit=6745
->  Sort  (cost=12128.15..12129.78 rows=650 width=4) (actual time=10.441..10.473 rows=688 loops=1)
Sort Method: quicksort  Memory: 25kB
Buffers: shared hit=6745
->  Bitmap Heap Scan on big_event  (cost=137.22..12097.78 rows=650 width=4) (actual time=9.686..10.252 rows=688 loops=1)
Filter: (ts >= '2026-09-21 00:00:00+03'::timestamp with time zone)
Rows Removed by Filter: 9264
Buffers: shared hit=6745
->  Bitmap Index Scan on be_attrs_gin  (cost=0.00..137.06 rows=10033 width=0) (actual time=2.188..2.189 rows=9952 loops=1)
Index Cond: (attrs @> '{"ack": false}'::jsonb)
Buffers: shared hit=6
Buffers: shared hit=1
Execution Time: 10.682 ms
```


Частичный B-tree (лучшее время 0.466 мс):

```text
Sort  (cost=1145.68..1145.70 rows=7 width=12) (actual time=0.427..0.428 rows=7 loops=1)
Sort Method: quicksort  Memory: 25kB
Buffers: shared hit=475
->  HashAggregate  (cost=1145.51..1145.58 rows=7 width=12) (actual time=0.410..0.411 rows=7 loops=1)
Buffers: shared hit=475
->  Index Only Scan using be_unacked on big_event  (cost=0.29..1142.26 rows=650 width=4) (actual time=0.016..0.316 rows=688 loops=1)
Index Cond: (ts >= '2026-09-21 00:00:00+03'::timestamp with time zone)
Heap Fetches: 688
Buffers: shared hit=475
Buffers: shared hit=1
Execution Time: 0.466 ms
```


### A6. B-tree по выражению

Индекс на lower(message) соответствует выражению запроса. text_pattern_ops позволяет применять диапазонный поиск по префиксу LIKE при языковой сортировке.

До:

```text
Gather  (cost=1000.00..16128.00 rows=2500 width=76) (actual time=4.046..99.789 rows=93 loops=1)
Buffers: shared hit=7220 read=4533
->  Parallel Seq Scan on big_event  (cost=0.00..14878.00 rows=1042 width=76) (actual time=2.531..83.238 rows=31 loops=3)
Filter: (lower(message) ~~ 'срабатывание защиты по вибрации № 512%'::text)
Rows Removed by Filter: 166636
Buffers: shared hit=7220 read=4533
Execution Time: 99.820 ms
```


Локаль БД:

```text
datcollate |  datctype  
------------+------------
 en_US.utf8 | en_US.utf8
(1 row)

Time: 0.689 ms
```


После (лучшее время 0.243 мс):

```text
Bitmap Heap Scan on big_event  (cost=54.05..6158.45 rows=2500 width=76) (actual time=0.045..0.175 rows=93 loops=1)
Filter: (lower(message) ~~ 'срабатывание защиты по вибрации № 512%'::text)
Buffers: shared hit=54
->  Bitmap Index Scan on be_lower_prefix  (cost=0.00..53.42 rows=2500 width=0) (actual time=0.027..0.028 rows=93 loops=1)
Index Cond: ((lower(message) ~>=~ 'срабатывание защиты по вибрации № 512'::text) AND (lower(message) ~<~ 'срабатывание защиты по вибрации № 513'::text))
Buffers: shared hit=3
Execution Time: 0.243 ms
```


### A7. BRIN

B-tree хранит каждое значение ts; BRIN хранит границы диапазонов страниц, эффективен при физическом порядке по времени. Нужно обработать 25 920 измерений и вычислить 432 средних. Для дальнейшего ускорения — заранее агрегированные почасовые данные.

До:

```text
Finalize GroupAggregate  (cost=41017.30..44493.87 rows=25396 width=44) (actual time=54.283..59.144 rows=432 loops=1)
Buffers: shared hit=5635 read=14305 written=3
->  Gather Merge  (cost=41017.30..43829.60 rows=21984 width=44) (actual time=54.269..58.711 rows=630 loops=1)
Buffers: shared hit=5635 read=14305 written=3
->  Partial GroupAggregate  (cost=40017.27..40292.07 rows=10992 width=44) (actual time=42.335..43.638 rows=210 loops=3)
Buffers: shared hit=5635 read=14305 written=3
->  Sort  (cost=40017.27..40044.75 rows=10992 width=18) (actual time=42.319..42.679 rows=8640 loops=3)
Sort Method: quicksort  Memory: 777kB
Buffers: shared hit=5635 read=14305 written=3
Worker 0:  Sort Method: quicksort  Memory: 710kB
Worker 1:  Sort Method: quicksort  Memory: 487kB
->  Parallel Seq Scan on big_telemetry  (cost=0.00..39279.48 rows=10992 width=18) (actual time=30.323..40.565 rows=8640 loops=3)
Filter: ((ts >= '2026-09-03 00:00:00+03'::timestamp with time zone) AND (ts < '2026-09-04 00:00:00+03'::timestamp with time zone))
Rows Removed by Filter: 1028160
Buffers: shared hit=5507 read=14305 written=3
Execution Time: 59.276 ms
```


Создание B-tree:

```text
CREATE INDEX
Time: 851.089 ms
```


План B-tree (лучшее время 11.549 мс):

```text
Sort  (cost=3374.27..3437.76 rows=25396 width=44) (actual time=11.083..11.101 rows=432 loops=1)
Sort Method: quicksort  Memory: 41kB
Buffers: shared hit=195
->  HashAggregate  (cost=1071.83..1516.26 rows=25396 width=44) (actual time=10.734..10.968 rows=432 loops=1)
Buffers: shared hit=195
->  Index Scan using bt_ts_btree on big_telemetry  (cost=0.43..873.98 rows=26380 width=18) (actual time=0.027..6.238 rows=25920 loops=1)
Index Cond: ((ts >= '2026-09-03 00:00:00+03'::timestamp with time zone) AND (ts < '2026-09-04 00:00:00+03'::timestamp with time zone))
Buffers: shared hit=195
Execution Time: 11.549 ms
```


Размер B-tree:

```text
size  
-------
 24 MB
(1 row)

Time: 0.740 ms
```


Создание BRIN:

```text
CREATE INDEX
Time: 198.529 ms
```


План BRIN (лучшее время 14.637 мс):

```text
GroupAggregate  (cost=23220.38..23928.61 rows=25396 width=44) (actual time=10.702..14.466 rows=432 loops=1)
Buffers: shared hit=174 read=57
->  Sort  (cost=23220.38..23286.33 rows=26380 width=18) (actual time=10.678..11.682 rows=25920 loops=1)
Sort Method: quicksort  Memory: 1781kB
Buffers: shared hit=174 read=57
->  Bitmap Heap Scan on big_telemetry  (cost=26.64..21283.15 rows=26380 width=18) (actual time=0.480..5.807 rows=25920 loops=1)
Rows Removed by Index Recheck: 9248
Buffers: shared hit=174 read=57
->  Bitmap Index Scan on bt_ts_brin  (cost=0.00..20.05 rows=30101 width=0) (actual time=0.103..0.104 rows=2240 loops=1)
Index Cond: ((ts >= '2026-09-03 00:00:00+03'::timestamp with time zone) AND (ts < '2026-09-04 00:00:00+03'::timestamp with time zone))
Buffers: shared hit=7
Buffers: shared hit=21
Execution Time: 14.637 ms
```


Размер BRIN:

```text
size  
-------
 40 kB
(1 row)

Time: 0.634 ms
```


### A8. Цена индексов

Вставка без индексов: 155.583 мс; с индексами: 4219.993 мс; отношение: 27.1×.

A8_bare:

```text
Insert on ev_bare  (cost=0.42..5276.16 rows=0 width=0) (actual time=155.488..155.489 rows=0 loops=1)
Buffers: shared hit=105034 read=2624 dirtied=2351 written=2353
->  Index Scan using big_event_pkey on big_event  (cost=0.42..5276.16 rows=101227 width=153) (actual time=0.054..26.545 rows=100000 loops=1)
Index Cond: (id <= 100000)
Buffers: shared hit=114 read=2624
Buffers: shared hit=13 read=1 dirtied=1
Execution Time: 155.583 ms
```


A8_indexed:

```text
Insert on ev_indexed  (cost=0.42..5276.16 rows=0 width=0) (actual time=4219.914..4219.915 rows=0 loops=1)
Buffers: shared hit=1106861 read=6 dirtied=5356 written=5353
->  Index Scan using big_event_pkey on big_event  (cost=0.42..5276.16 rows=101227 width=153) (actual time=0.018..25.224 rows=100000 loops=1)
Index Cond: (id <= 100000)
Buffers: shared hit=2736 read=2
Execution Time: 4219.993 ms
```


A8_counts:

```text
bare  | indexed 
--------+---------
 100000 |  100000
(1 row)

Time: 20.163 ms
```


A8_sizes:

```text
relname    | table_size | indexes_size 
---------------+------------+--------------
 big_event     | 92 MB      | 45 MB
 big_telemetry | 155 MB     | 94 MB
 ev_bare       | 18 MB      | 0 bytes
 ev_indexed    | 18 MB      | 24 MB
(4 rows)

Time: 3.578 ms
```


A8_stats:

```text
relname    |  indexrelname   | idx_scan |   size   |  bytes   
---------------+-----------------+----------+----------+----------
 big_telemetry | bt_sensor_ts    |       80 | 94 MB    | 98131968
 big_event     | be_message_trgm |        3 | 23 MB    | 24240128
 big_event     | big_event_pkey  |        2 | 11 MB    | 11255808
 big_event     | be_lower_prefix |        3 | 10032 kB | 10272768
 big_event     | be_attrs_gin    |        3 | 1256 kB  |  1286144
 big_event     | be_unacked      |        3 | 328 kB   |   335872
 big_event     | be_stop         |        3 | 176 kB   |   180224
 big_telemetry | bt_ts_brin      |        3 | 40 kB    |    40960
(8 rows)

Time: 4.943 ms
```


A8_copy_stats:

```text
indexrelname        |  size   
---------------------------+---------
 ev_indexed_message_idx    | 11 MB
 ev_indexed_lower_idx      | 6744 kB
 ev_indexed_attrs_idx      | 3984 kB
 ev_indexed_pkey           | 2208 kB
 ev_indexed_ts_unit_id_idx | 80 kB
 ev_indexed_unit_id_ts_idx | 56 kB
(6 rows)

Time: 1.364 ms
```


Каждая вставка обновляет все индексы. GIN может быть особенно дорогим по записи: одна строка соответствует множеству ключей; итог зависит также от pending list. Наибольший индекс по размеру — первая строка статистики (сортировка по bytes), не обязательно самый дорогой по времени. idx_scan = 0 означает отсутствие зарегистрированных сканирований за период наблюдения, а не бесполезность индекса.

Наибольший индекс: bt_sensor_ts (94 MB).

Индексы с idx_scan = 0: нет.
