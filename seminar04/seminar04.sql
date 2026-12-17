-- Семинар 4. Лаборатория транзакций
-- Данилов А.Д., ИУ1-72Б

-- Задача 2. Миграция severity в справочник.
-- BEGIN TASK 2
begin;
create table lab_severity (
    id int generated always as identity primary key,
    code text not null unique,
    rank int not null unique check (rank between 1 and 4)
);
insert into lab_severity (code, rank) values
    ('info', 1), ('warning', 2), ('alarm', 3), ('unplanned_stop', 4);
alter table lab_event add column severity_id int references lab_severity(id);
update lab_event e set severity_id = s.id
from lab_severity s
where s.code = lower(trim(e.severity));
alter table lab_event alter column severity_id set not null;
alter table lab_event drop column severity;
commit;

select s.code, count(*)
from lab_event e join lab_severity s on s.id = e.severity_id
group by s.code, s.rank order by s.rank;
-- END TASK 2

-- Задача 8. Перемещение в обе стороны. Обе сессии захватывают
-- строки в одном порядке, независимо от направления переноса.
-- BEGIN TASK 8A
begin;
select station, qty from lab_stock
where part_code = '6312' order by station for update;
update lab_stock set qty = qty - 1
where station = 'Северная' and part_code = '6312';
update lab_stock set qty = qty + 1
where station = 'Восточная' and part_code = '6312';
commit;
-- END TASK 8A

-- BEGIN TASK 8B
begin;
select station, qty from lab_stock
where part_code = '6312' order by station for update;
update lab_stock set qty = qty - 1
where station = 'Восточная' and part_code = '6312';
update lab_stock set qty = qty + 1
where station = 'Северная' and part_code = '6312';
commit;
-- END TASK 8B
