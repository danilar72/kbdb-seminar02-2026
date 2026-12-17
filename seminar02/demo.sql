-- Демонстрация семинара 2. Только SELECT, не меняет данные.
select version,name from project.schema_migration order by version;
select t.code as turbine,f.name as wind_farm,l.valid_from,l.valid_to
from project.turbine_location l join project.turbine t on t.id=l.turbine_id
join project.wind_farm f on f.id=l.farm_id;
select s.tag,t.ts,t.value from project.telemetry t
join project.sensor s on s.id=t.sensor_id order by t.ts;
select s.tag,h.warning_value,h.alarm_value,h.valid_from,h.valid_to,e.full_name,h.changed_at
from project.sensor_threshold h join project.sensor s on s.id=h.sensor_id
join project.engineer e on e.id=h.engineer_id
where s.tag='TE-302' and tstzrange(h.valid_from,h.valid_to,'[)') &&
 tstzrange('2025-03-12 00:00+03'::timestamptz,'2025-03-13 00:00+03'::timestamptz,'[)');
select conname,pg_get_constraintdef(oid) as definition from pg_constraint
where conrelid in ('project.turbine_location'::regclass,'project.sensor_threshold'::regclass)
 and contype='x' order by conname;
