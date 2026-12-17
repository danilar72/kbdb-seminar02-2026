-- V1: схема учебного объекта «Ветропарк».
-- Транзакцией управляет мигратор. public с данными семинара 1 не меняем.
create schema if not exists project;
set search_path = project, public;

create table wind_farm (
    id int generated always as identity primary key,
    code text not null unique,
    name text not null,
    region text not null
);
comment on table wind_farm is 'Площадка ветропарка';

create table turbine (
    id int generated always as identity primary key,
    code text not null unique,
    model text not null,
    rated_power_kw numeric(9,2) not null check (rated_power_kw > 0),
    commissioned_at timestamptz not null
);
comment on table turbine is 'Ветроустановка; размещение хранится отдельно, в turbine_location';

create table turbine_location (
    id int generated always as identity primary key,
    turbine_id int not null references turbine(id) on delete restrict,
    farm_id int not null references wind_farm(id) on delete restrict,
    valid_from timestamptz not null,
    valid_to timestamptz,
    unique (turbine_id, valid_from),
    check (valid_to is null or valid_to > valid_from)
);
comment on table turbine_location is 'История размещения; NULL valid_to — открытый период; интервал [начало, конец)';

create table sensor (
    id int generated always as identity primary key,
    turbine_id int not null references turbine(id) on delete restrict,
    tag text not null unique,
    kind text not null check (kind in ('temperature','vibration','power','wind_speed')),
    unit_of_measure text not null,
    installed_at timestamptz not null
);
comment on table sensor is 'Измерительный канал ВЭУ; tag — уникальная метка; единица не меняется в рамках канала';

create table telemetry (
    id bigint generated always as identity primary key,
    sensor_id int not null references sensor(id) on delete restrict,
    ts timestamptz not null,
    value numeric(14,4) not null,
    unique (sensor_id, ts)
);
comment on table telemetry is 'Измерение; не более одного значения на датчик в один момент';

create table event (
    id int generated always as identity primary key,
    turbine_id int not null references turbine(id) on delete restrict,
    ts timestamptz not null,
    severity text not null check (severity in ('info','warning','alarm','unplanned_stop')),
    message text not null
);
comment on table event is 'Журнал событий ветроустановки с фиксированными уровнями серьёзности';

create table engineer (
    id int generated always as identity primary key,
    tab_no text not null unique,
    full_name text not null,
    team text not null
);
comment on table engineer is 'Исполнитель работ; tab_no — табельный номер';

create table part (
    id int generated always as identity primary key,
    code text not null unique,
    name text not null,
    manufacturer text not null
);
comment on table part is 'Каталог запасных частей';

create table maintenance (
    id int generated always as identity primary key,
    turbine_id int not null references turbine(id) on delete restrict,
    engineer_id int not null references engineer(id) on delete restrict,
    performed_at timestamptz not null,
    work_type text not null check (work_type in ('inspection','repair','replacement')),
    notes text
);
comment on table maintenance is 'Работа по обслуживанию ВЭУ; один ответственный исполнитель';

create table maintenance_part (
    maintenance_id int not null references maintenance(id) on delete cascade,
    part_id int not null references part(id) on delete restrict,
    qty int not null check (qty > 0),
    primary key (maintenance_id, part_id)
);
comment on table maintenance_part is 'Связь M:N ремонта и запчастей; qty — расход в штуках';

create table document (
    id int generated always as identity primary key,
    turbine_id int not null references turbine(id) on delete restrict,
    uri text not null unique,
    doc_type text not null check (doc_type in ('manual','passport','report')),
    title text not null
);
comment on table document is 'Метаданные документа ВЭУ, без хранения содержимого';

create table sensor_threshold (
    id int generated always as identity primary key,
    sensor_id int not null references sensor(id) on delete restrict,
    engineer_id int not null references engineer(id) on delete restrict,
    valid_from timestamptz not null,
    valid_to timestamptz,
    warning_value numeric(14,4) not null,
    alarm_value numeric(14,4) not null,
    changed_at timestamptz not null default now(),
    unique (sensor_id, valid_from),
    check (valid_to is null or valid_to > valid_from),
    check (alarm_value > warning_value)
);
comment on table sensor_threshold is 'История верхних порогов датчика и автор изменения; [valid_from, valid_to)';

-- Пять тестовых INSERT. Данные вымышленные; ключи находим по кодам.
insert into wind_farm (code,name,region) values
    ('WF-01','Северный ветер','Мурманская область'),
    ('WF-02','Береговой ветер','Архангельская область');
insert into turbine (code,model,rated_power_kw,commissioned_at) values
    ('WT-01','WT-3000',3000,'2025-01-01 09:00:00+03');
insert into turbine_location (turbine_id,farm_id,valid_from,valid_to)
    select t.id,f.id,'2025-01-01 09:00:00+03',null
    from turbine t cross join wind_farm f where t.code='WT-01' and f.code='WF-01';
insert into sensor (turbine_id,tag,kind,unit_of_measure,installed_at)
    select id,'TE-302','temperature','degC','2025-01-01 10:00:00+03'
    from turbine where code='WT-01';
insert into telemetry (sensor_id,ts,value)
    select s.id,v.ts,v.value from sensor s cross join (values
        ('2025-03-12 12:00:00+03'::timestamptz,72.5::numeric),
        ('2025-03-12 12:01:00+03'::timestamptz,73.2::numeric)
    ) as v(ts,value) where s.tag='TE-302';
