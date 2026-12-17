# Семинар 2 · Упражнения по нормализации

## 1. Рейсы

Допущения: flight_no обозначает регулярный маршрут, комбинация flight_no и date — конкретный вылет (не более одного такого вылета в день); aircraft — уникальный бортовой номер; captain_licence — уникальная лицензия, captain — имя, route_distance неизменно для пары аэропортов. Имя пилота не обязано быть уникальным. Если номер рейса меняет маршрут, понадобится история назначения маршрута.

Функциональные зависимости:
- (flight_no, date) → aircraft, captain_licence;
- aircraft → aircraft_seats;
- captain_licence → captain;
- flight_no → route_from, route_to;
- (route_from, route_to) → route_distance.

Кандидатный ключ при этих условиях: (flight_no, date). При замене самолёта надо обновлять и число мест; при изменении лицензии или имени — множество строк; при удалении всех рейсов исчезает информация о маршруте и его расстоянии. Если лицензия меняется, в реальной системе лучше иметь стабильный captain_id и историю лицензий.

Разложение в 3NF:
- aircraft(aircraft PK, aircraft_seats);
- captain(captain_licence PK, captain);
- route(route_from PK, route_to PK, route_distance), PK составной;
- flight_schedule(flight_no PK, route_from, route_to), составной FK на route;
- flight(flight_no FK, date, aircraft FK, captain_licence FK), PK (flight_no, date).

Зависимости описывают принятые условия. Если flight_no не определяет маршрут, маршрут следует привязать к конкретному вылету.

## 2. Телеметрия «плоско»

Если station_name повторяется в миллиарде строк, переезд агрегата требует массового UPDATE для представления текущей площадки, а такой UPDATE уничтожит фактическую историческую площадку. При изменении единицы измерения массовая замена единицы без преобразования значений исказит смысл старых измерений. Разделяем историческое состояние и текущее.

Храним отдельно station(id, name), unit(id, code), sensor(id, tag, unit_id), reading(sensor_id, ts, value), unit_location(unit_id, station_id, valid_from, valid_to), sensor_calibration(sensor_id, unit_of_measure, valid_from, valid_to). По времени ts определяем действующие размещение и калибровку; интервалы не пересекаются. Первичный ключ reading — (sensor_id, ts), если одно измерение за момент.

Ради быстрых аналитических выборок допустимо сохранить station_id_at_reading (идентификатор площадки на момент измерения), а не название. Заполнять в момент загрузки по истории интервалов; при исправлении ошибочных исторических данных пересчитать затронутый временной диапазон. При реальном переезде прошлые измерения не переписываем. Индекс (sensor_id, ts) полезен для запроса временного ряда. В нашей схеме семинара единица канала фиксирована; данный пример допускает историю калибровки для более общего случая.

## 3. Пороги во времени

В нашем проекте DDL самой таблицы уже входит в V1, а запрет пересечений — в V2. Ниже самостоятельное изложение решения (не запускать повторно после миграций).

```sql
create extension if not exists btree_gist with schema public;
set search_path = project, public;
create table sensor_threshold (
    id int generated always as identity primary key,
    sensor_id int not null references sensor(id),
    engineer_id int not null references engineer(id),
    valid_from timestamptz not null,
    valid_to timestamptz,
    warning_value numeric(14,4) not null,
    alarm_value numeric(14,4) not null,
    changed_at timestamptz not null default now(),
    unique (sensor_id, valid_from),
    check (valid_to is null or valid_to > valid_from),
    check (alarm_value > warning_value),
    exclude using gist (
        sensor_id with =,
        tstzrange(valid_from,valid_to,'[)') with &&
    )
);
```

`[)` включает начало и исключает конец; NULL в верхней границе означает бесконечность. `&&` проверяет пересечение, `=` — принадлежность одному датчику. Для 12 марта ищем все пороги, действовавшие хотя бы часть суток в часовом поясе +03:00 (явное учебное допущение):

```sql
select s.tag, h.warning_value, h.alarm_value,
       h.valid_from, h.valid_to, e.full_name, h.changed_at
from project.sensor_threshold h
join project.sensor s on s.id = h.sensor_id
join project.engineer e on e.id = h.engineer_id
where s.tag = 'TE-302'
  and tstzrange(h.valid_from,h.valid_to,'[)') &&
      tstzrange('2025-03-12 00:00+03'::timestamptz,
                '2025-03-13 00:00+03'::timestamptz,'[)');
```

Если пороги менялись в течение дня, запрос вернёт несколько непересекающихся периодов. Для тестовых данных 12 марта действуют warning=80 и alarm=90; с 1 апреля — 85 и 95. Кто изменил и когда: full_name и changed_at. При смене порогов закрываем предыдущий интервал и вставляем новый в одной транзакции.
