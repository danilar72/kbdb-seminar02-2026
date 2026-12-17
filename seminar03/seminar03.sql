-- Семинар 3. Аналитический практикум по SQL
-- Данилов А.Д., ИУ1-72Б
set search_path = public;
set timezone = 'Europe/Moscow';

-- Блок A. Соединения

-- Задача 1. Одна строка на площадку.
select st.name as station, count(distinct u.id) as units,
       count(s.id) as sensors
from station st
left join unit u on u.station_id = st.id
left join sensor s on s.unit_id = u.id
group by st.id, st.name
order by st.name;

-- Задача 2. Одна строка на агрегат, включая агрегаты без событий.
select u.id as unit_id, count(e.id) as serious_events
from unit u
left join event e on e.unit_id = u.id
    and lower(trim(e.severity)) in ('warning', 'alarm', 'unplanned_stop')
group by u.id
order by u.id;

-- Задача 3. Листья дерева.
select id, name, kind
from component
where id not in (select parent_id from component)
order by id;

select c.id, c.name, c.kind
from component c
where not exists (select 1 from component child where child.parent_id = c.id)
order by c.id;
-- NOT IN возвращает 0 строк: в parent_id корней есть NULL,
-- поэтому для листьев результат сравнения UNKNOWN, а не TRUE.
-- NOT EXISTS проверяет отсутствие дочерней записи и находит 40 листьев.

-- Задача 4. Последнее серьёзное событие на каждом агрегате.
select u.id as unit_id, e.ts, e.severity, e.message
from unit u
left join lateral (
    select ts, lower(trim(severity)) as severity, message
    from event
    where unit_id = u.id
      and lower(trim(severity)) in ('warning', 'alarm', 'unplanned_stop')
    order by ts desc, id desc
    limit 1
) e on true
order by u.id;

-- Блок B. Группировка

-- Задача 5. Количество событий по уровням для каждого агрегата.
select u.id as unit_id,
       count(e.id) filter (where lower(trim(e.severity)) = 'info') as info,
       count(e.id) filter (where lower(trim(e.severity)) = 'warning') as warning,
       count(e.id) filter (where lower(trim(e.severity)) = 'alarm') as alarm,
       count(e.id) filter (where lower(trim(e.severity)) = 'unplanned_stop') as unplanned_stop,
       count(e.id) as total
from unit u
left join event e on e.unit_id = u.id
group by u.id
order by u.id;

-- Задача 6. Число измерений, подытоги по площадкам и общий итог.
select coalesce(st.name, 'ВСЕГО') as station,
       coalesce(s.kind, 'ИТОГО') as sensor_kind,
       count(*) as measurements
from telemetry t
join sensor s on s.id = t.sensor_id
join unit u on u.id = s.unit_id
join station st on st.id = u.station_id
group by rollup (st.name, s.kind)
order by grouping(st.name), st.name, grouping(s.kind), s.kind;

-- Задача 7. Статистика датчиков температуры с измерениями.
select s.tag,
       round(avg(t.value), 1) as mean,
       round((percentile_cont(0.5) within group (order by t.value))::numeric, 1) as median,
       round((percentile_cont(0.95) within group (order by t.value))::numeric, 1) as p95,
       round(stddev(t.value), 1) as stddev
from sensor s
join telemetry t on t.sensor_id = s.id
where s.kind = 'temp'
group by s.id, s.tag
order by stddev desc, s.tag;
-- Наибольший разброс у TE-302: нагрев перед остановкой и последующее охлаждение.
-- TE-999 не включён, поскольку у него нет измерений.

-- Блок C. Подзапросы, WITH, календарь

-- Задача 8. Непрерывные интервалы отсутствующих измерений VT-103.
with calendar as (
    select generate_series('2026-09-02 00:00+03'::timestamptz,
                           '2026-09-02 23:59+03'::timestamptz,
                           interval '1 minute') as ts
), missing as (
    select c.ts
    from calendar c
    left join telemetry t on t.ts = c.ts
        and t.sensor_id = (select id from sensor where tag = 'VT-103')
    where t.sensor_id is null
), numbered as (
    select ts, ts - row_number() over (order by ts) * interval '1 minute' as grp
    from missing
)
select min(ts) as gap_start, max(ts) as gap_end, count(*) as missing_minutes
from numbered
group by grp
order by gap_start;
-- В журнале событий потеря связи в 02:00, восстановление в 02:35.

-- Задача 9. Средние температуры по часам, три датчика в столбцах.
with hourly as (
    select date_trunc('hour', t.ts) as hour, s.tag, avg(t.value) as avg_temp
    from telemetry t
    join sensor s on s.id = t.sensor_id
    where s.tag in ('TE-301', 'TE-302', 'TE-303')
    group by date_trunc('hour', t.ts), s.tag
)
select hour,
       round(avg(avg_temp) filter (where tag = 'TE-301'), 1) as "K-1",
       round(avg(avg_temp) filter (where tag = 'TE-302'), 1) as "K-2",
       round(avg(avg_temp) filter (where tag = 'TE-303'), 1) as "K-3"
from hourly
group by hour
order by hour;

-- Блок D. Оконные функции

-- Задача 10. Последняя запись об обслуживании каждого агрегата.
with ranked as (
    select m.*, row_number() over (partition by unit_id order by performed_at desc, id desc) as rn
    from maintenance m
)
select u.id as unit_id, r.performed_at, r.work_type, r.notes
from unit u
left join ranked r on r.unit_id = u.id and r.rn = 1
order by u.id;

-- Задача 11. Пять самых коротких интервалов между событиями одного агрегата.
with intervals as (
    select id, unit_id, ts, lower(trim(severity)) as severity,
           ts - lag(ts) over (partition by unit_id order by ts, id) as elapsed
    from event
)
select unit_id, ts, severity, elapsed
from intervals
where elapsed is not null
order by elapsed, ts, id
limit 5;

-- Задача 12. Первые превышения 80 градусов: исходные данные и среднее за 15 минут.
with moving as (
    select t.ts, t.value,
           avg(t.value) over (order by t.ts range between interval '14 minutes' preceding
                             and current row) as moving_avg
    from telemetry t
    join sensor s on s.id = t.sensor_id
    where s.tag = 'TE-302'
)
select min(ts) filter (where value > 80) as first_raw_above_80,
       min(ts) filter (where moving_avg > 80) as first_avg_above_80
from moving;

-- Задача 13. Серьёзные события Северной площадки с накопительным итогом.
select e.ts, u.id as unit_id, lower(trim(e.severity)) as severity, e.message,
       count(*) over (order by e.ts, e.id rows between unbounded preceding and current row) as running_total
from event e
join unit u on u.id = e.unit_id
join station st on st.id = u.station_id
where st.name = 'Северная'
  and e.ts >= '2026-09-02 00:00+03'::timestamptz
  and e.ts < '2026-09-03 00:00+03'::timestamptz
  and lower(trim(e.severity)) in ('warning', 'alarm', 'unplanned_stop')
order by e.ts, e.id;

-- Блок E. Рекурсивные запросы

-- Задача 14. Дерево состава K-2, родитель перед потомками.
with recursive tree as (
    select id, parent_id, name, kind, 0 as depth, array[id] as path
    from component
    where unit_id = 'K-2' and parent_id is null
    union all
    select c.id, c.parent_id, c.name, c.kind, t.depth + 1, t.path || c.id
    from component c
    join tree t on c.parent_id = t.id
)
select repeat('  ', depth) || name as component, kind, depth
from tree
order by path;

-- Задача 15. Подъём от места установки датчика до корня дерева.
with recursive up as (
    select sm.sensor_id, c.id, c.parent_id, c.unit_id
    from sensor_mount sm
    join component c on c.id = sm.component_id
    union all
    select up.sensor_id, p.id, p.parent_id, p.unit_id
    from up
    join component p on p.id = up.parent_id
)
select s.tag, s.unit_id as sensor_unit, up.unit_id as tree_unit,
       s.unit_id = up.unit_id as matches
from up
join sensor s on s.id = up.sensor_id
where up.parent_id is null
order by s.id;

-- Задача 16. Глубина и число деталей и сборочных узлов каждого агрегата.
with recursive tree as (
    select id, unit_id, kind, 0 as depth
    from component
    where parent_id is null
    union all
    select c.id, t.unit_id, c.kind, t.depth + 1
    from component c
    join tree t on c.parent_id = t.id
)
select unit_id, max(depth) as max_depth,
       count(*) filter (where kind = 'part') as parts,
       count(*) filter (where kind = 'assembly') as assemblies
from tree
group by unit_id
order by unit_id;

-- Блок F. JSONB

-- Задача 17. Извлечение характеристик; поиск подшипника заданного типа.
select unit_id, specs ->> 'manufacturer' as manufacturer,
       (specs ->> 'power_kw')::numeric as power_kw,
       coalesce(jsonb_array_length(specs -> 'bearings'), 0) as bearings_count,
       coalesce(specs #>> '{limits,temp,warning}', 'нет') as temp_warning
from unit_spec
order by unit_id;

select unit_id
from unit_spec
where specs @> '{"bearings":[{"type":"6312"}]}'::jsonb
order by unit_id;

-- Дополнительные задачи

-- Задача 18*. Непрерывные интервалы превышения 80 градусов.
with above as (
    select t.ts, lag(t.ts) over (order by t.ts) as prev_ts
    from telemetry t
    join sensor s on s.id = t.sensor_id
    where s.tag = 'TE-302' and t.value > 80
), marked as (
    select ts, case when ts - prev_ts = interval '1 minute' then 0 else 1 end as start_flag
    from above
), numbered as (
    select ts, sum(start_flag) over (order by ts) as grp
    from marked
)
select min(ts) as start_ts, max(ts) as end_ts, count(*) as minutes
from numbered
group by grp
order by start_ts;
-- Разрыв появляется, если отдельное измерение не превышает порог.
-- Для подавления одиночного провала можно объединять интервалы с разрывом
-- в одну минуту (условие ts - prev_ts <= interval '2 minutes'),
-- но тогда длительность интервала и число минут выше порога различаются.

-- Задача 19*. Достижимые агрегаты ниже P-1; защита от цикла.
with recursive flow as (
    select 'P-1'::text as unit_id, 0 as steps, array['P-1']::text[] as path
    union all
    select f.to_unit, r.steps + 1, r.path || f.to_unit
    from flow r
    join flow_link f on f.from_unit = r.unit_id
    where f.to_unit <> all(r.path)
)
select unit_id, min(steps) as min_steps
from flow
where steps > 0
group by unit_id
order by min_steps, unit_id;
-- Обратный переход COOL-1 -> P-1 отсекается, так как P-1 уже в пути.

-- Задача 20*. Первое превышение порога, минуты и доля суток.
-- Сутки: 1440 минут. Точка 03.09 00:00 относится к следующим суткам.
with thresholds as (
    select s.id, s.tag, s.unit_id,
           (us.specs #>> '{limits,temp,warning}')::numeric as warning
    from sensor s
    left join unit_spec us on us.unit_id = s.unit_id
    where s.kind = 'temp'
)
select s.unit_id, s.tag, s.warning,
       min(t.ts) filter (where t.value > s.warning) as first_exceedance,
       case when s.warning is not null and count(t.ts) > 0
            then count(t.ts) filter (where t.value > s.warning) end as minutes_above,
       case when s.warning is not null and count(t.ts) > 0
            then round(100.0 * count(t.ts) filter (where t.value > s.warning) / 1440, 0)
       end as percent_of_day
from thresholds s
left join telemetry t on t.sensor_id = s.id
    and t.ts >= '2026-09-02 00:00+03'::timestamptz
    and t.ts < '2026-09-03 00:00+03'::timestamptz
group by s.id, s.unit_id, s.tag, s.warning
order by s.unit_id, s.tag;
-- Для запасного TE-999 доля неизвестна: нет данных, а не ноль превышений.
