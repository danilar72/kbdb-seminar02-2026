-- =====================================================================
--  Семинар 6 · База данных из кода. Заявки на ремонт и запчасти.
--  make setup SEM=06      (≈ 5 секунд; повторный запуск пересоздаёт таблицы)
--
--  part            — справочник запчастей (30 позиций)
--  work_order      — 20 000 заявок на ремонт агрегатов за 120 суток
--  work_order_line — строки заявок: какие запчасти и сколько (0–5 строк на заявку)
--  Данные детерминированные.
-- =====================================================================
set client_min_messages = warning;
select setseed(0.6);

drop table if exists work_order_line, work_order, part cascade;

create table part (
    code  text primary key,
    name  text not null,
    price numeric(10,2) not null check (price > 0)
);

insert into part (code, name, price)
select 'P-' || lpad(i::text, 3, '0'),
       (array['Подшипник', 'Уплотнение', 'Фильтр', 'Датчик', 'Муфта', 'Клапан'])[1 + i % 6] || ' тип ' || i,
       round((500 + random() * 20000)::numeric, 2)
from generate_series(1, 30) i;

create table work_order (
    id         int generated always as identity primary key,
    unit_id    text        not null references unit (id),
    created_at timestamptz not null,
    status     text        not null check (status in ('new', 'in_progress', 'done', 'cancelled')),
    title      text        not null
);
create index on work_order (unit_id, created_at);
create index on work_order (created_at);

insert into work_order (unit_id, created_at, status, title)
select (select array_agg(id order by id) from unit)[1 + floor(random() * 7)::int],
       timestamptz '2026-06-01 00:00+03' + (i / 20000.0) * interval '120 days',
       case when i > 19800 then 'new' when i > 19500 then 'in_progress'
            when random() < 0.05 then 'cancelled' else 'done' end,
       (array['Замена подшипника', 'Плановое обслуживание', 'Устранение утечки',
              'Замена фильтра', 'Ремонт клапана', 'Калибровка датчиков'])[1 + floor(random() * 6)::int]
from generate_series(1, 20000) i;

create table work_order_line (
    order_id  int  not null references work_order (id) on delete cascade,
    line_no   int  not null,
    part_code text not null references part (code),
    qty       int  not null check (qty > 0),
    primary key (order_id, line_no)
);

insert into work_order_line (order_id, line_no, part_code, qty)
select o.id, n, 'P-' || lpad((1 + floor(random() * 30))::int::text, 3, '0'), 1 + floor(random() * 4)::int
from work_order o
cross join lateral generate_series(1, floor(random() * 6)::int + (o.id * 0)) as n;

analyze part, work_order, work_order_line;
select (select count(*) from work_order) as orders, (select count(*) from work_order_line) as lines;
