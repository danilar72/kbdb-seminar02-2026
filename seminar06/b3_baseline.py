"""Задача B3. SQL-инъекция.

Учебный «репозиторий заявок» с двумя уязвимыми функциями. Работает с копией таблицы demo_order —
настоящую work_order не трогает. Каждый запуск пересоздаёт demo_order (100 заявок).

    python seminar06/b3_injection.py find "K-2"            поиск новых заявок агрегата
    python seminar06/b3_injection.py list "created_at"     список заявок с сортировкой по столбцу
    python seminar06/b3_injection.py check                 проверка: закрыты ли уязвимости

1) Подберите значение для find, которое покажет новые заявки ВСЕХ агрегатов.
2) Подберите значение для find или list, которое удалит строки из demo_order.
3) Исправьте find_new_orders (параметры) и list_orders (белый список столбцов), запустите check.
"""
import sys

from db import connect


def find_new_orders(cur, unit):
    """Новые заявки агрегата. УЯЗВИМО: значение вставлено в текст запроса."""
    cur.execute(f"select id, unit_id, status, title from demo_order "
                f"where unit_id = '{unit}' and status = 'new' order by id")
    return cur.fetchall() if cur.description else []


def list_orders(cur, sort):
    """Первые 5 заявок, отсортированных по столбцу, который выбрал пользователь. УЯЗВИМО."""
    cur.execute(f"select id, unit_id, created_at from demo_order order by {sort} limit 5")
    return cur.fetchall() if cur.description else []


def reset_demo(cur):
    cur.execute("drop table if exists demo_order;"
                "create table demo_order as select * from work_order where id > 19900 order by id;")


def count(cur):
    cur.execute("select count(*) from demo_order")
    return cur.fetchone()[0]


ATTACKS = [
    ("find", "K-2' or '1'='1"),
    ("find", "x'; delete from demo_order; --"),
    ("list", "id; delete from demo_order; --"),
    ("list", "(select count(*) from pg_shadow)"),
]


def check(cur):
    ok = True
    for fn, payload in ATTACKS:
        reset_demo(cur)
        before = count(cur)
        try:
            rows = find_new_orders(cur, payload) if fn == "find" else list_orders(cur, payload)
            err = None
        except Exception as e:                      # отказ — допустимый исход для list
            cur.connection.rollback()
            rows, err = [], type(e).__name__
        after = count(cur)
        leaked = fn == "find" and len(rows) > 0
        safe = not leaked and after == before and (fn == "find" or err is not None)
        ok &= safe
        print(f"{'ЗАЩИЩЕНО' if safe else 'УЯЗВИМО '}  {fn}({payload!r}): строк в ответе {len(rows)}, "
              f"в demo_order было {before}, стало {after}" + (f", отказ: {err}" if err else ""))
    print("Все атаки отражены." if ok else "Есть уязвимости.")


def main():
    from db import DSN
    if DSN["dbname"] != "plant_sem06" or DSN["host"] not in ("localhost", "127.0.0.1"):
        raise SystemExit("Baseline is restricted to the local seminar database.")
    conn = connect()
    conn.autocommit = True
    cur = conn.cursor()
    reset_demo(cur)
    if len(sys.argv) < 2 or sys.argv[1] == "check":
        check(cur)
        return
    mode, value = sys.argv[1], sys.argv[2]
    rows = find_new_orders(cur, value) if mode == "find" else list_orders(cur, value)
    for r in rows:
        print(r)
    print(f"строк в ответе: {len(rows)}; строк в demo_order после запроса: {count(cur)}")


if __name__ == "__main__":
    main()
