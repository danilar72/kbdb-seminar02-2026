-- =====================================================================
--  Семинар 4 · лаборатория транзакций
--  Загрузить (можно повторно — таблицы пересоздаются):   make setup SEM=04
--  Все таблицы лаборатории начинаются с lab_ — учебный датасет они не трогают.
-- =====================================================================
set timezone = 'Europe/Moscow';
set client_min_messages = warning;

drop table if exists lab_stock, lab_unit_state, lab_job, lab_event, lab_severity, lab_reading cascade;

-- ---------- Склад запчастей по площадкам ----------
-- Остаток не может быть отрицательным; version — для оптимистической блокировки (задача 10).
create table lab_stock (
    station    text not null,
    part_code  text not null,
    qty        int  not null check (qty >= 0),
    version    int  not null default 1,
    primary key (station, part_code)
);
comment on table lab_stock is 'Остаток запчастей на складе площадки';

insert into lab_stock (station, part_code, qty) values
  ('Северная',  '6312', 10),
  ('Восточная', '6312',  4),
  ('Северная',  'F-10',  6),
  ('Восточная', 'F-10',  3);

-- ---------- Состояние компрессоров площадки «Северная» ----------
-- Бизнес-правило: на площадке в работе (in_service) должен оставаться хотя бы один компрессор.
-- Ограничением целостности на одну строку его не выразить — его проверяет приложение (задача 7).
create table lab_unit_state (
    unit_id  text primary key,
    station  text not null,
    status   text not null check (status in ('in_service', 'reserve', 'repair'))
);
comment on table lab_unit_state is 'Состояние компрессоров; правило: хотя бы один in_service на площадке';

insert into lab_unit_state values
  ('K-1', 'Северная', 'in_service'),
  ('K-2', 'Северная', 'repair'),
  ('K-3', 'Северная', 'in_service'),
  ('K-4', 'Северная', 'reserve');

-- ---------- Очередь заявок на ремонт ----------
-- Несколько исполнителей одновременно берут заявки в работу (задача 9).
create table lab_job (
    id        int  primary key,
    unit_id   text not null,
    task      text not null,
    status    text not null default 'new' check (status in ('new', 'in_progress', 'done')),
    worker    text,
    taken_at  timestamptz
);
comment on table lab_job is 'Очередь заявок на ремонт';

insert into lab_job (id, unit_id, task) values
  (1, 'K-2',    'Заменить подшипник №3'),
  (2, 'K-2',    'Проверить систему смазки'),
  (3, 'P-2',    'Осмотреть уплотнение вала'),
  (4, 'COOL-1', 'Очистить теплообменные секции'),
  (5, 'K-1',    'Плановое обслуживание'),
  (6, 'K-3',    'Проверить датчик VT-103');

-- ---------- Копия журнала событий для транзакционной миграции (задача 2) ----------
create table lab_event as select * from event;
alter table lab_event add primary key (id);
comment on table lab_event is 'Копия event для упражнения с миграцией severity → справочник';

-- ---------- Приём телеметрии с повторами (задача 11*) ----------
create table lab_reading (
    sensor_id  int           not null,
    ts         timestamptz   not null,
    value      numeric(10,3) not null,
    primary key (sensor_id, ts)
);
comment on table lab_reading is 'Принятые измерения; повторная доставка не должна создавать дубли';

analyze lab_stock, lab_unit_state, lab_job, lab_event;
