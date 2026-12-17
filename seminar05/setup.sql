-- =====================================================================
--  Семинар 5 · Индексы и оптимизатор. Большие учебные таблицы.
--  make setup SEM=05      (≈ 1–2 минуты; повторный запуск пересоздаёт таблицы)
--
--  big_telemetry — 120 суток телеметрии всех 18 датчиков с шагом 1 минута (≈ 3,1 млн строк)
--  big_event     — 500 000 событий за те же 120 суток
--  Данные детерминированные: у всех одинаковые числа.
--  Индексов нет НАМЕРЕННО — их создаёте вы.
-- =====================================================================
set client_min_messages = warning;
select setseed(0.42);

drop table if exists big_telemetry, big_event cascade;

create table big_telemetry (
    ts        timestamptz   not null,
    sensor_id int           not null,
    value     numeric(10,3) not null
);
comment on table big_telemetry is 'Телеметрия за 120 суток, строки вставлены в порядке времени; без индексов';

insert into big_telemetry (ts, sensor_id, value)
select t.ts,
       s.id,
       round((case s.kind when 'temp'      then 70
                          when 'vibration' then 4
                          when 'pressure'  then 55
                          else 60 end
              * (1 + 0.05 * sin(extract(epoch from t.ts) / 3600.0 + s.id))
              + random() * (case s.kind when 'vibration' then 0.8 else 3 end))::numeric, 3)
from generate_series(timestamptz '2026-06-01 00:00+03',
                     timestamptz '2026-09-28 23:59+03', interval '1 minute') as t(ts)
cross join sensor s
order by t.ts, s.id;

create table big_event (
    id       bigint generated always as identity primary key,
    unit_id  text        not null,
    station  text        not null,
    ts       timestamptz not null,
    severity text        not null,
    message  text        not null,
    attrs    jsonb       not null
);
comment on table big_event is 'События за 120 суток: severity распределён неравномерно, station определяется unit_id';

with u as (
    select u.id as unit_id, st.name as station, row_number() over (order by u.id) - 1 as k,
           count(*) over () as n
    from unit u join station st on st.id = u.station_id
),
g as (
    select i, random() as r1, random() as r2, random() as r3
    from generate_series(1, 500000) as i
)
insert into big_event (unit_id, station, ts, severity, message, attrs)
select u.unit_id,
       u.station,
       timestamptz '2026-06-01 00:00+03' + (g.i / 500000.0) * interval '120 days',
       case when g.r2 < 0.85 then 'info'
            when g.r2 < 0.95 then 'warning'
            when g.r2 < 0.99 then 'alarm'
            else 'unplanned_stop' end,
       (array['Плановый опрос датчиков', 'Превышение температуры подшипника',
              'Рост вибрации на опоре', 'Падение давления на входе',
              'Перегрузка двигателя', 'Срабатывание защиты по вибрации',
              'Пуск агрегата', 'Останов агрегата оператором'])[1 + floor(g.r3 * 8)::int]
         || ' № ' || (g.i % 9973),
       jsonb_build_object('operator', (array['Иванов', 'Петров', 'Сидорова', 'Ким'])[1 + (g.i % 4)],
                          'shift', 1 + (g.i % 3))
         || case when g.r3 < 0.02 then '{"ack": false}'::jsonb else '{}'::jsonb end
from g
join u on u.k = floor(g.r1 * u.n);

analyze big_telemetry, big_event;
select 'big_telemetry' as tbl, count(*) from big_telemetry
union all
select 'big_event', count(*) from big_event;
