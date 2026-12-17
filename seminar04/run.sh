#!/bin/sh
set -eu
cd /tmp/kbdb_sem04
export PGCLIENTENCODING=UTF8
export PGTZ=Europe/Moscow
work=$(mktemp -d /tmp/kbdb_sem04/run.XXXXXX)
journal="$work/lab_journal.md"
pa= pb=
cleanup() {
    if [ -n "$pa" ]; then kill "$pa" 2>/dev/null || true; fi
    if [ -n "$pb" ]; then kill "$pb" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
psql_db() { psql -X -U student -d plant_sem04 -P pager=off "$@"; }
fail() { echo "Error: $*" >&2; for f in "$work"/*.log; do [ ! -f "$f" ] || tail -40 "$f" >&2; done; exit 1; }
check() {
    actual=$(psql_db -At -v ON_ERROR_STOP=1 -c "$1")
    [ "$actual" = "$2" ] || fail "Expected [$2], received [$actual] for $1"
}
reset() { psql_db -q -v ON_ERROR_STOP=1 -1 -f setup.sql >/dev/null; }
start() {
    reset
    rm -f "$work"/*.done "$work"/*.log "$work"/a.in "$work"/b.in
    mkfifo "$work/a.in" "$work/b.in"
    PGAPPNAME=sem04_A psql -X -U student -d plant_sem04 -P pager=off -e -v ON_ERROR_STOP=off -v VERBOSITY=verbose < "$work/a.in" > "$work/A.log" 2>&1 & pa=$!
    exec 3>"$work/a.in"
    PGAPPNAME=sem04_B psql -X -U student -d plant_sem04 -P pager=off -e -v ON_ERROR_STOP=off -v VERBOSITY=verbose < "$work/b.in" > "$work/B.log" 2>&1 & pb=$!
    exec 4>"$work/b.in"
    seq=0
    step A "set statement_timeout = '30s'; set lock_timeout = 0; set default_transaction_isolation = 'read committed';"
    step B "set statement_timeout = '30s'; set lock_timeout = 0; set default_transaction_isolation = 'read committed';"
}
send() {
    seq=$((seq+1)); last="$work/$seq.done"
    case "$1" in A) fd=3;; B) fd=4;; *) fail 'Unknown session';; esac
    printf '%s\n' "\\echo Step $seq [$1]" "$2" '\echo SQLSTATE :SQLSTATE' "\\! touch '$last'" >&"$fd"
}
wait_done() {
    n=0
    while [ ! -f "$1" ]; do
        n=$((n+1)); [ "$n" -lt 400 ] || fail "Timeout waiting for $1"
        sleep 0.1
    done
}
step() { send "$1" "$2"; wait_done "$last"; }
blocked() {
    n=0
    while :; do
        v=$(psql_db -At -c "select count(*) from pg_stat_activity where datname = 'plant_sem04' and application_name = 'sem04_$1' and cardinality(pg_blocking_pids(pid)) > 0;")
        if [ "$v" = 1 ]; then
            printf '\nПроверка ожидания: сессия %s действительно заблокирована (pg_blocking_pids).\n' "$1" >> "$journal"
            return
        fi
        n=$((n+1)); [ "$n" -lt 100 ] || fail "Session $1 did not wait for a lock"
        sleep 0.1
    done
}
finish() {
    printf '\\q\n' >&3; printf '\\q\n' >&4
    exec 3>&-; exec 4>&-
    wait "$pa"; pa=; wait "$pb"; pb=
    # Проверяем, что неожиданный тайм-аут не попал в журнал.
    if grep -Eq 'ERROR:  (57014|55P03)' "$work/A.log" "$work/B.log"; then fail 'Unexpected timeout'; fi
    for s in A B; do
        printf '\nСессия %s (вывод psql):\n\n```text\n' "$s" >> "$journal"
        cat "$work/$s.log" >> "$journal"
        printf '```\n' >> "$journal"
    done
}
expect_log() { grep -Eq "$2" "$work/$1.log" || fail "Missing result in session $1: $2"; }
section() { printf '\n## %s\n\n' "$1" >> "$journal"; printf '%s\n' "$1"; }
explain() { printf '\n%s\n' "$1" >> "$journal"; }
stock="station = 'Северная' and part_code = '6312'"
east="station = 'Восточная' and part_code = '6312'"
readqty="select qty from lab_stock where $stock;"
allstock="select station, qty from lab_stock where part_code = '6312' order by station;"
lockboth="select station, qty from lab_stock where part_code = '6312' order by station for update;"
countnew="select count(*) from lab_job where status = 'new';"
countservice="select count(*) from lab_unit_state where station = 'Северная' and status = 'in_service';"
states="select unit_id, status from lab_unit_state order by unit_id;"
job="select id, task from lab_job where status = 'new' order by id limit 1 for update"
cat > "$journal" <<'EOF'
# Журнал лаборатории транзакций. Семинар 4

Данилов А.Д., ИУ1-72Б

Опыты проводятся в двух независимых соединениях A и B с PostgreSQL. Перед каждым вариантом лабораторные таблицы пересоздаются. Номера шагов общие для обеих сессий (первые два — настройки соединений). Ниже сохранён вывод psql, включая намеренные ошибки и SQLSTATE. Скрипт проверяет контрольные результаты; приглашение интерактивного psql в этом режиме не отображается.
EOF
printf '\nВерсия PostgreSQL: ' >> "$journal"
psql_db -At -c 'show server_version;' >> "$journal"

section 'Задача 1. Атомарность'
start
step A 'begin;'
step A "update lab_stock set qty = qty - 2 where $stock;"
step A "update lab_stock set qty = qty - 5 where $east;"
step A "$readqty"
step A 'commit;'
step A "$readqty"
check "$readqty" 10
finish
expect_log A '23514'; expect_log A '25P02'; expect_log A '^ROLLBACK$'
explain 'Read Committed. Отрицательный остаток нарушает CHECK (23514), после чего транзакция прервана (25P02; в интерактивном приглашении это !). COMMIT отвечает ROLLBACK, поэтому первое списание тоже отменяется. Остаток Северной снова 10.'
section 'Задача 1. Вариант с SAVEPOINT'
start
step A 'begin;'
step A "update lab_stock set qty = qty - 2 where $stock;"
step A 'savepoint before_east;'
step A "update lab_stock set qty = qty - 5 where $east;"
step A 'rollback to savepoint before_east;'
step A "update lab_stock set qty = qty - 4 where $east;"
step A 'commit;'
step A "$allstock"
check "$readqty" 8; check "select qty from lab_stock where $east;" 0
finish
expect_log A '23514'; expect_log A '^COMMIT$'
explain 'SAVEPOINT сохраняет первое списание. ROLLBACK TO отменяет только действия после точки сохранения и позволяет продолжить транзакцию. Остатки: Северная 8, Восточная 0.'

section 'Задача 2. Миграция severity в справочник'
start
step A "select id, unit_id, quote_literal(severity) as severity from lab_event where severity not in ('info','warning','alarm','unplanned_stop') order by id;"
# Та же миграция, но без очистки строки — первая попытка по заданию.
awk '/^-- BEGIN TASK 2/{p=1;next}/^-- END TASK 2/{p=0}p' seminar04.sql > "$work/task2.sql"
sed 's/lower(trim(e.severity))/e.severity/' "$work/task2.sql" | sed '/^select s.code, count(\*)/,$d' > "$work/task2_bad.sql"
step A "\\i $work/task2_bad.sql"
step A "select to_regclass('public.lab_severity') is null as dictionary_absent;"
step A "select column_name from information_schema.columns where table_schema='public' and table_name='lab_event' and column_name in ('severity','severity_id');"
check "select to_regclass('public.lab_severity') is null;" t
check "select count(*) from information_schema.columns where table_schema='public' and table_name='lab_event' and column_name='severity';" 1
step A "\\i $work/task2.sql"
check "select string_agg(code || ':' || n, ',' order by rank) from (select s.code, s.rank, count(*) n from lab_event e join lab_severity s on e.severity_id=s.id group by s.code,s.rank) x;" 'info:15,warning:5,alarm:4,unplanned_stop:2'
finish
expect_log A '^UPDATE 24$'; expect_log A '23502'; expect_log A '^ROLLBACK$'; expect_log A '^UPDATE 26$'
explain 'Read Committed. Не сопоставились warning с конечным пробелом и Alarm с заглавной буквой. LOWER(TRIM(...)) нормализует оба значения. В PostgreSQL обычный DDL транзакционен: после отката справочник исчез, старый столбец сохранился. В MySQL и Oracle многие DDL-команды вызывают неявный COMMIT, поэтому такой же откат всей последовательности не гарантируется.'

section 'Задача 3. Потерянное обновление'
start
step A 'begin;'; step B 'begin;'
step A "$readqty"; step B "$readqty"
step A "update lab_stock set qty = 8 where $stock;"; step A 'commit;'
step B "update lab_stock set qty = 8 where $stock;"; step B 'commit;'
step A "$readqty"; check "$readqty" 8
finish
explain 'Read Committed. Оба кладовщика прочитали 10 и вычислили 8. Второй UPDATE записал устаревший результат поверх уже изменённой строки. Ограничения не нарушены, поэтому ошибки нет. Правильный остаток — 6. Исправления показаны в задаче 4.'

section 'Задача 4а. Атомарный UPDATE'
start
step A 'begin;'; step B 'begin;'
step A "update lab_stock set qty = qty - 2 where $stock;"
send B "update lab_stock set qty = qty - 2 where $stock;"; pending=$last; blocked B
step A 'commit;'; wait_done "$pending"; step B 'commit;'
step A "$readqty"; check "$readqty" 6
finish
explain 'Read Committed. B ждёт освобождения блокировки строки. После COMMIT в A PostgreSQL применяет выражение qty - 2 к актуальной версии строки: 8 - 2 = 6.'
section 'Задача 4а. Проверка достаточности остатка'
start
step A 'begin;'; step B 'begin;'
step A "update lab_stock set qty = qty - 8 where $stock;"
send B "update lab_stock set qty = qty - 3 where $stock and qty >= 3;"; pending=$last; blocked B
step A 'commit;'; wait_done "$pending"; step B 'commit;'
step A "$readqty"; check "$readqty" 2
finish
expect_log B '^UPDATE 0$'
explain 'После ожидания условие qty >= 3 проверено заново. Осталось 2, поэтому B не обновил ни одной строки (UPDATE 0).'

section 'Задача 4б. SELECT FOR UPDATE'
start
step A 'begin;'; step B 'begin;'
step A "select qty from lab_stock where $stock for update;"
send B "select qty from lab_stock where $stock for update;"; pending=$last; blocked B
step A "update lab_stock set qty = 8 where $stock;"; step A 'commit;'
wait_done "$pending"
step B "update lab_stock set qty = 6 where $stock;"; step B 'commit;'
step A "$readqty"; check "$readqty" 6
finish
explain 'Read Committed. Блокировка берётся уже при чтении, а не при UPDATE. B читает 8 после фиксации A. Подход нужен, когда расчёт или проверка бизнес-правила выполняется между чтением и записью и не сводится к одному UPDATE.'

section 'Задача 4в. Repeatable Read и повтор'
start
step A 'begin isolation level repeatable read;'; step B 'begin isolation level repeatable read;'
step A "$readqty"; step B "$readqty"
step A "update lab_stock set qty = 8 where $stock;"; step A 'commit;'
step B "update lab_stock set qty = 8 where $stock;"; step B 'rollback;'
step B 'begin isolation level repeatable read;'; step B "$readqty"
step B "update lab_stock set qty = 6 where $stock;"; step B 'commit;'
step A "$readqty"; check "$readqty" 6
finish
expect_log B '40001'
explain 'Снимок B устарел, изменение строки вызывает ошибку сериализации 40001. Повторять нужно всю транзакцию, включая чтение и расчёт, иначе приложение снова использует старое значение.'

for isolation in 'read committed' 'repeatable read'; do
    section "Задача 5. Неповторяемое чтение ($isolation)"
    start
    step A "begin isolation level $isolation;"
    step A "$readqty"
    step B "update lab_stock set qty = 7 where $stock;"
    step A "$readqty"; step A 'commit;'
    check "$readqty" 7
    finish
    if [ "$isolation" = 'read committed' ]; then
        expect_log A '^[[:space:]]*7[[:space:]]*$'
        explain 'Read Committed: каждое выражение SELECT получает новый снимок, поэтому чтения дают 10 и 7.'
    else
        expect_log A '^[[:space:]]*10[[:space:]]*$'
        [ "$(grep -Ec '^[[:space:]]*10[[:space:]]*$' "$work/A.log")" = 2 ] || fail 'Expected two reads of 10'
        explain 'Repeatable Read: снимок устанавливается при первом запросе к данным и сохраняется до конца транзакции. Оба чтения дают 10. Это удобно для согласованного отчёта из нескольких запросов.'
    fi
done
for isolation in 'read committed' 'repeatable read'; do
    section "Задача 6. Фантомное чтение ($isolation)"
    start
    step A "begin isolation level $isolation;"
    step A "$countnew"
    step B "insert into lab_job (id, unit_id, task) values (7, 'K-2', 'Проверить муфту');"
    step A "$countnew"; step A 'commit;'
    check "$countnew" 7
    finish
    if [ "$isolation" = 'read committed' ]; then
        expect_log A '^[[:space:]]*6[[:space:]]*$'; expect_log A '^[[:space:]]*7[[:space:]]*$'
        explain 'Read Committed: число новых заявок изменилось с 6 до 7 — появилась строка, удовлетворяющая тому же условию (фантом).'
    else
        [ "$(grep -Ec '^[[:space:]]*6[[:space:]]*$' "$work/A.log")" = 2 ] || fail 'Expected two reads of 6'
        explain 'Стандарт SQL допускает фантомы на Repeatable Read, но PostgreSQL использует стабильный снимок, поэтому оба чтения дают 6.'
    fi
done
for isolation in 'repeatable read' 'serializable'; do
    section "Задача 7. Аномалия сериализации ($isolation)"
    start
    step A "begin isolation level $isolation;"; step B "begin isolation level $isolation;"
    step A "$countservice"; step B "$countservice"
    step A "update lab_unit_state set status = 'reserve' where unit_id = 'K-1';"
    step B "update lab_unit_state set status = 'reserve' where unit_id = 'K-3';"
    step A 'commit;'; step B 'commit;'
    step A "$states"
    if [ "$isolation" = 'repeatable read' ]; then
        check "$countservice" 0
        finish
        explain 'Обе транзакции видят два работающих агрегата и изменяют разные строки. Блокировка только изменяемой строки не защищает общее правило: в итоге в работе 0 (write skew).'
    else
        check "$countservice" 1
        finish
        # PostgreSQL выбирает жертву конфликта; при данном порядке обычно это B.
        grep -q '40001' "$work/A.log" "$work/B.log" || fail 'Expected serialization failure'
        explain 'Serializable выявляет цикл зависимостей чтения и записи: одна транзакция отклонена с 40001. В работе остаётся один агрегат. Приложение должно повторить всю отклонённую транзакцию и снова проверить правило; при одном работающем агрегате выводить его нельзя.'
    fi
done

section 'Задача 8. Взаимоблокировка'
start
step A 'begin;'; step B 'begin;'
step A "update lab_stock set qty = qty - 1 where $stock;"
step B "update lab_stock set qty = qty - 1 where $east;"
send A "update lab_stock set qty = qty + 1 where $east;"; pend_a=$last; blocked A
send B "update lab_stock set qty = qty + 1 where $stock;"; pend_b=$last
# Одна из сессий получит ошибку. Не предполагаем заранее, какая именно.
n=0
while [ ! -f "$pend_a" ] && [ ! -f "$pend_b" ]; do
    n=$((n+1)); [ "$n" -lt 200 ] || fail 'Deadlock not resolved'; sleep 0.1
done
if [ -f "$pend_a" ]; then step A 'commit;'; wait_done "$pend_b"; step B 'commit;'
else step B 'commit;'; wait_done "$pend_a"; step A 'commit;'; fi
step A "$allstock"; check "select sum(qty) from lab_stock where part_code='6312';" 14
finish
if grep -q '40P01' "$work/A.log"; then victim=A; elif grep -q '40P01' "$work/B.log"; then victim=B; else fail 'Expected deadlock'; fi
explain "Read Committed. Ошибка 40P01 в сессии $victim. A удерживала Северную и ждала Восточную, B — наоборот. Получился цикл ожиданий. Сервер прервал одну транзакцию, вторая завершилась."
section 'Задача 8. Единый порядок захвата'
start
# Команды из исправленного варианта seminar04.sql, разнесённые по шагам.
step A 'begin;'; step B 'begin;'
step A "$lockboth"
send B "$lockboth"; pending=$last; blocked B
step A "update lab_stock set qty = qty - 1 where $stock;"
step A "update lab_stock set qty = qty + 1 where $east;"; step A 'commit;'
wait_done "$pending"
step B "update lab_stock set qty = qty - 1 where $east;"
step B "update lab_stock set qty = qty + 1 where $stock;"; step B 'commit;'
step A "$allstock"
check "$readqty" 10; check "select qty from lab_stock where $east;" 4
finish
if grep -q '40P01' "$work/A.log" "$work/B.log"; then fail 'Deadlock after ordered locking'; fi
explain 'Обе транзакции сначала блокируют две строки в порядке station. B ждёт, не удерживая строку, нужную A, поэтому цикл невозможен в данном сценарии. Оба переноса успешны; остатки 10 и 4, всего 14.'

for suffix in '' ' skip locked'; do
    section "Задача 9. Очередь: FOR UPDATE$suffix"
    start
    step A 'begin;'; step B 'begin;'
    step A "$job$suffix;"
    send B "$job$suffix;"; pending=$last
    if [ -z "$suffix" ]; then blocked B; else wait_done "$pending"; fi
    step A "update lab_job set status = 'in_progress', worker = 'A', taken_at = now() where id = 1;"
    step A 'commit;'; wait_done "$pending"; step B 'commit;'
    step A 'select id, status, worker from lab_job order by id;'
    check "select status from lab_job where id=1;" in_progress
    finish
    expect_log B '^[[:space:]]*2[[:space:]]*\|'
    if [ -z "$suffix" ]; then
        explain 'Read Committed. B ждёт блокировку заявки 1; после COMMIT в A она уже не new, поэтому B получает заявку 2.'
    else
        explain 'SKIP LOCKED пропускает заблокированную заявку 1 и сразу возвращает 2, до COMMIT в A. Если A завершится аварийно до COMMIT, его изменение откатится, заявка снова будет доступна. ORDER BY id задаёт порядок выбора свободных заявок. В опыте B только читает и блокирует заявку, но не отмечает её взятой.'
    fi
done

section 'Задача 10. Оптимистическая блокировка'
start
step A "select qty, version from lab_stock where $stock;"
step B "select qty, version from lab_stock where $stock;"
step A "update lab_stock set qty = 8, version = version + 1 where $stock and version = 1;"
step B "update lab_stock set qty = 8, version = version + 1 where $stock and version = 1;"
step A "select qty, version from lab_stock where $stock;"
check "select qty || ':' || version from lab_stock where $stock;" '8:2'
finish
expect_log A '^UPDATE 1$'; expect_log B '^UPDATE 0$'
explain 'Read Committed, автофиксация. A изменил версию с 1 на 2, B не нашёл строку с версией 1 (UPDATE 0). Нужно прочитать актуальные данные, пересчитать изменение и повторить с новой версией либо сообщить о конфликте. Оптимистическая блокировка удобна при редких конфликтах и длительном расчёте вне транзакции: не удерживает блокировку между чтением и записью.'

cp "$journal" /tmp/kbdb_sem04/lab_journal.md
echo 'All laboratory scenarios finished.'
