"""Интеграционные тесты слоя данных на настоящем PostgreSQL (задача B6).

Запуск из корня репозитория:
    pytest seminar06/tests -v

По умолчанию Testcontainers поднимает отдельный PostgreSQL 17 в Docker (нужен запущенный Docker),
загружает в него учебный датасет и таблицы семинара — стек курса не трогается.
Если Docker недоступен, можно указать готовую ПУСТУЮ базу:
    TEST_DATABASE_URL=postgresql+psycopg2://student:student@localhost:5432/plant_test pytest seminar06/tests
"""
import os
import pathlib
import sys

import psycopg2.errors
import pytest
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "seminar06"))

if os.getenv("KBDB_BASELINE") == "1":
    from b1_baseline import orders_page
else:
    from b1_n_plus_one import orders_page
from db import count_queries, make_engine  # noqa: E402

SCHEMA_FILES = [ROOT / "seminar06/data/01_schema.sql", ROOT / "seminar06/data/02_data.sql", ROOT / "seminar06/setup.sql"]


def load_schema(engine):
    """Применить скрипты с нуля — так же, как миграции в CI."""
    raw = engine.raw_connection()
    try:
        cur = raw.cursor()
        for f in SCHEMA_FILES:
            cur.execute(f.read_text(encoding="utf-8"))
        raw.commit()
    finally:
        raw.close()


@pytest.fixture(scope="session")
def engine():
    url = os.getenv("TEST_DATABASE_URL")
    if url:
        eng = make_engine(url)
        load_schema(eng)
        yield eng
        eng.dispose()
        return
    from testcontainers.postgres import PostgresContainer
    with PostgresContainer("postgres:17") as pg:
        eng = make_engine(pg.get_connection_url())
        load_schema(eng)
        yield eng
        eng.dispose()


def test_schema_loaded(engine):
    with engine.connect() as c:
        assert c.execute(text("select count(*) from work_order")).scalar() == 20000


def test_orders_page_has_no_n_plus_1(engine):
    with Session(engine) as s:
        orders_page(s, 5)                       # прогрев
    with Session(engine) as s, count_queries(engine) as q:
        page = orders_page(s, 200)
    assert len(page) == 200
    assert q.count <= 3, f"страница делает {q.count} запросов — проблема N+1"


def test_negative_qty_rejected(engine):
    with engine.connect() as c:
        with pytest.raises(IntegrityError) as e:
            c.execute(text("insert into work_order_line (order_id, line_no, part_code, qty) values (1, 99, 'P-001', -1)"))
        assert isinstance(e.value.orig, psycopg2.errors.CheckViolation)     # SQLSTATE 23514
