-- =====================================================================
--  Семинар 5–6, задача B5 · Роли и политики защиты строк. Ваши решения.
--  ФИО: Данилов А.Д.   Группа: ИУ1-72Б
--
--  Перед началом:   make setup SEM=06
--  Прогнать файл:   make run SEM=06     (файл можно запускать много раз — в начале всё удаляется)
-- =====================================================================

-- ---------- уборка от прошлого запуска (не менять)
drop policy if exists station_only on work_order;
drop policy if exists app_access on work_order;
alter table work_order disable row level security;
drop table if exists app_user_station;
do $$ begin
  if exists (select from pg_roles where rolname = 'plant_app') then
    execute 'drop owned by plant_app'; execute 'drop role plant_app'; end if;
  if exists (select from pg_roles where rolname = 'dispatcher_north') then
    execute 'drop owned by dispatcher_north'; execute 'drop role dispatcher_north'; end if;
end $$;

-- =====================================================================
--  B5.1 · Роль приложения plant_app (принцип минимальных привилегий)
--  Права: читать unit, part, station; читать, добавлять и изменять work_order и work_order_line.
--  Ни удалять, ни менять схему plant_app не может.
--  Ожидается: в проверке ниже insert проходит, delete — ERROR: permission denied for table work_order
-- =====================================================================
create role plant_app login password 'app';

grant usage on schema public to plant_app;
grant select on unit, part, station to plant_app;
grant select, insert, update on work_order, work_order_line to plant_app;
grant usage, select on sequence work_order_id_seq to plant_app;



-- проверка (каждое действие — в транзакции с откатом: данные не меняются)
set role plant_app;
begin; insert into work_order (unit_id, created_at, status, title) values ('K-1', now(), 'new', 'Проверка прав'); rollback;
begin; delete from work_order where id = 1; rollback;
reset role;


-- =====================================================================
--  B5.2 · Политика защиты строк: диспетчер видит только свою площадку
--  Таблица app_user_station: какая роль за какую площадку отвечает.
--  Напишите политику station_only на work_order и включите защиту строк.
--  Ожидается: под dispatcher_north — 11 360 заявок, только K-1…K-4;
--             вставка заявки для 'P-1' — ERROR: new row violates row-level security policy;
--             update заявок 'P-1' — UPDATE 0
-- =====================================================================
create table app_user_station (role_name text primary key, station_id int not null references station (id));
insert into app_user_station values ('dispatcher_north', 1);
create role dispatcher_north login password 'north';
grant select, insert, update on work_order to dispatcher_north;
grant select on unit, app_user_station to dispatcher_north;

grant usage on schema public to dispatcher_north;
grant usage, select on sequence work_order_id_seq to dispatcher_north;
alter table work_order enable row level security;
create policy app_access on work_order for all to plant_app using (true) with check (true);
create policy station_only on work_order for all to dispatcher_north
using (exists (select 1 from unit u join app_user_station a on a.station_id = u.station_id
               where u.id = work_order.unit_id and a.role_name = current_user))
with check (exists (select 1 from unit u join app_user_station a on a.station_id = u.station_id
                    where u.id = work_order.unit_id and a.role_name = current_user));



-- проверка
set role dispatcher_north;
select count(*) as visible_orders from work_order;
select unit_id, count(*) from work_order group by unit_id order by unit_id;
begin; insert into work_order (unit_id, created_at, status, title) values ('P-1', now(), 'new', 'Чужая площадка'); rollback;
begin; update work_order set status = 'cancelled' where unit_id = 'P-1'; rollback;
reset role;
select count(*) as all_orders from work_order;           -- student — суперпользователь: политика его не ограничивает

-- уборка, чтобы политика не мешала задачам B1–B4 (не менять)
drop policy if exists station_only on work_order;
drop policy if exists app_access on work_order;
alter table work_order disable row level security;
