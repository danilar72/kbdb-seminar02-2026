"""Общие настройки подключения к учебной базе для скриптов семинара 6.

По умолчанию — стек курса: localhost:5432, база plant_sem06, пользователь student.
Переопределяются переменными окружения PGHOST, PGPORT, PGUSER, PGPASSWORD, PGDATABASE.
Пример «через медленную сеть»:  PGPORT=6543 python seminar06/b1_n_plus_one.py
"""
import os
import time
from contextlib import contextmanager

import psycopg2
from sqlalchemy import create_engine, event

DSN = dict(
    host=os.getenv("PGHOST", "localhost"),
    port=int(os.getenv("PGPORT", "5432")),
    user=os.getenv("PGUSER", "student"),
    password=os.getenv("PGPASSWORD", "student"),
    dbname=os.getenv("PGDATABASE", "plant_sem06"),
)


def connect(**kw):
    """Новое соединение psycopg2."""
    return psycopg2.connect(**DSN, **kw)


def make_engine(url=None, **kw):
    """Движок SQLAlchemy (с пулом соединений внутри)."""
    if url is None:
        url = "postgresql+psycopg2://{user}:{password}@{host}:{port}/{dbname}".format(**DSN)
    return create_engine(url, **kw)


@contextmanager
def count_queries(engine):
    """Считает SQL-запросы, которые движок отправил серверу внутри блока with.

        with count_queries(engine) as q:
            ...
        print(q.count, q.ms)
    """
    class Result:
        count = 0
        ms = 0.0

    res = Result()

    def on_query(*args):
        res.count += 1

    event.listen(engine, "before_cursor_execute", on_query)
    t = time.perf_counter()
    try:
        yield res
    finally:
        res.ms = (time.perf_counter() - t) * 1000
        event.remove(engine, "before_cursor_execute", on_query)
