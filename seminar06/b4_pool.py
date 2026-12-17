"""Задача B4. Пул соединений: нагрузочный тест.

20 потоков (как 20 одновременных HTTP-запросов) делают по 25 запросов.
    python seminar06/b4_pool.py connect        новое соединение на каждый запрос
    python seminar06/b4_pool.py pool 10        пул из 10 соединений
Лучше запускать через медленную сеть:  PGPORT=6543 python seminar06/b4_pool.py pool 10
"""
import statistics
import sys
import threading
import time

import psycopg2.pool

from db import DSN, connect

THREADS, PER_THREAD = 20, 25
QUERY = "select count(*) from work_order where unit_id = %s and status = 'done'"


class BlockingPool:
    """Пул, который при нехватке соединений ждёт, а не падает (так работают HikariCP и пул SQLAlchemy).
    psycopg2.pool.ThreadedConnectionPool сам не ждёт: «connection pool exhausted»."""

    def __init__(self, size):
        self._pool = psycopg2.pool.ThreadedConnectionPool(size, size, **DSN)
        self._free = threading.Semaphore(size)

    def getconn(self):
        self._free.acquire()
        return self._pool.getconn()

    def putconn(self, conn):
        self._pool.putconn(conn)
        self._free.release()

    def close(self):
        self._pool.closeall()


def one_request(pool):
    if pool is None:
        conn = connect()
        try:
            cur = conn.cursor()
            cur.execute(QUERY, ("K-2",))
            cur.fetchone()
        finally:
            conn.close()
    else:
        conn = pool.getconn()
        try:
            cur = conn.cursor()
            cur.execute(QUERY, ("K-2",))
            cur.fetchone()
            conn.rollback()                 # не возвращать соединение с открытой транзакцией
        finally:
            pool.putconn(conn)


def run(pool):
    latencies, lock = [], threading.Lock()

    def worker():
        for _ in range(PER_THREAD):
            t = time.perf_counter()
            one_request(pool)
            with lock:
                latencies.append((time.perf_counter() - t) * 1000)

    threads = [threading.Thread(target=worker) for _ in range(THREADS)]
    t0 = time.perf_counter()
    for th in threads:
        th.start()
    for th in threads:
        th.join()
    total = time.perf_counter() - t0
    if len(latencies) != THREADS * PER_THREAD:
        raise RuntimeError(f"Завершено только {len(latencies)} запросов из {THREADS * PER_THREAD}")
    latencies.sort()
    return THREADS * PER_THREAD / total, statistics.median(latencies), latencies[int(len(latencies) * 0.95)]


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "connect"
    pool = BlockingPool(int(sys.argv[2])) if mode == "pool" else None
    try:
        rps, med, p95 = run(pool)
    finally:
        if pool:
            pool.close()
    label = f"пул {sys.argv[2]}" if pool else "подключение на каждый запрос"
    print(f"{label:30s} запросов/с: {rps:6.0f}   медиана: {med:7.1f} мс   95 %: {p95:7.1f} мс")


if __name__ == "__main__":
    main()
