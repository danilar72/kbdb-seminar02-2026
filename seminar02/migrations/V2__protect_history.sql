-- V2: два улучшения по предварительной самопроверке (см. review.md).
-- V1 не редактируем. btree_gist позволяет сравнивать целые id в GiST.
set search_path = project, public;
create extension if not exists btree_gist with schema public;

-- 1. Одна турбина не может одновременно находиться на двух площадках.
alter table turbine_location add constraint turbine_location_no_overlap
    exclude using gist (
        turbine_id with =,
        tstzrange(valid_from,valid_to,'[)') with &&
    );

-- 2. У одного датчика не может быть двух одновременно действующих порогов.
alter table sensor_threshold add constraint sensor_threshold_no_overlap
    exclude using gist (
        sensor_id with =,
        tstzrange(valid_from,valid_to,'[)') with &&
    );

-- Дополнительные тестовые записи для демонстрации истории порогов.
insert into engineer (tab_no,full_name,team) values
    ('E-01','Иванов Иван','Служба эксплуатации');
insert into sensor_threshold (sensor_id,engineer_id,valid_from,valid_to,warning_value,alarm_value,changed_at)
    select s.id,e.id,v.valid_from,v.valid_to,v.warning_value,v.alarm_value,v.changed_at
    from sensor s cross join engineer e cross join (values
       ('2025-01-01 10:00+03'::timestamptz,'2025-04-01 00:00+03'::timestamptz,80::numeric,90::numeric,'2025-01-01 10:00+03'::timestamptz),
       ('2025-04-01 00:00+03'::timestamptz,null::timestamptz,85::numeric,95::numeric,'2025-03-31 16:00+03'::timestamptz)
    ) as v(valid_from,valid_to,warning_value,alarm_value,changed_at)
    where s.tag='TE-302' and e.tab_no='E-01';
