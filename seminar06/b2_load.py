"""Задача B2. Пакетная запись.

Сборщик телеметрии записывает 20 000 показаний. Четыре способа — сравните время.
Запуск:  python seminar06/b2_load.py
Сравнение четырёх способов на одинаковом объёме данных.
"""
import io
import time
from datetime import datetime, timedelta, timezone

from db import connect
from psycopg2.extras import execute_values

N = 20_000
START = datetime(2026, 10, 1, tzinfo=timezone(timedelta(hours=3)))
ROWS = [(START + timedelta(seconds=i // 18), i % 18 + 1, round(50 + (i % 100) / 10, 3)) for i in range(N)]


def by_one_with_commit(conn, rows):
    """Как пишут «в лоб»: каждая строка — отдельная транзакция."""
    cur = conn.cursor()
    for r in rows:
        cur.execute("insert into load_test (ts, sensor_id, value) values (%s, %s, %s)", r)
        conn.commit()


def by_executemany(conn, rows):
    """Один вызов, одна транзакция. Но сколько обращений к серверу?"""
    cur = conn.cursor()
    cur.executemany("insert into load_test (ts, sensor_id, value) values (%s, %s, %s)", rows)
    conn.commit()


def by_execute_values(conn, rows):
    """Пакеты по 1000 строк в одной транзакции."""
    with conn.cursor() as cur:
        execute_values(cur, "insert into load_test (ts, sensor_id, value) values %s", rows, page_size=1000)
    conn.commit()


def by_copy(conn, rows):
    """Передача текстового потока через COPY FROM STDIN."""
    stream = io.StringIO()
    for ts, sensor_id, value in rows:
        stream.write(f"{ts.isoformat()}\t{sensor_id}\t{value}\n")
    stream.seek(0)
    with conn.cursor() as cur:
        cur.copy_expert("COPY load_test (ts, sensor_id, value) FROM STDIN", stream)
    conn.commit()


def main():
    conn = connect()
    cur = conn.cursor()
    cur.execute("drop table if exists load_test;"
                "create table load_test (ts timestamptz not null, sensor_id int not null, value numeric(10,3) not null)")
    conn.commit()
    methods = [
        ("по одной строке с commit", by_one_with_commit, ROWS, 1),
        ("executemany", by_executemany, ROWS, 1),
        ("execute_values", by_execute_values, ROWS, 1),
        ("COPY", by_copy, ROWS, 1),
    ]
    for name, fn, rows, scale in methods:
        cur.execute("truncate load_test")
        conn.commit()
        t = time.perf_counter()
        try:
            fn(conn, rows)
        except NotImplementedError:
            conn.rollback()
            print(f"{name:48s} не реализовано")
            continue
        ms = (time.perf_counter() - t) * 1000 * scale
        cur.execute("select count(*) from load_test")
        n = cur.fetchone()[0]
        conn.commit()
        print(f"{name:48s} {ms:9.0f} мс   строк в таблице: {n}")
    cur.execute("drop table load_test")
    conn.commit()
    conn.close()


if __name__ == "__main__":
    main()
