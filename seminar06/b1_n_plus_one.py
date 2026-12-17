"""Задача B1. Проблема N+1.

Страница диспетчера: 200 последних заявок на ремонт со списком запчастей.
Запуск:  python seminar06/b1_n_plus_one.py
Цель:    не больше 3 запросов к серверу, тот же результат (контрольная сумма не меняется).
"""
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, select
from sqlalchemy.orm import DeclarativeBase, Mapped, Session, mapped_column, relationship, selectinload, joinedload  # noqa: F401

from db import count_queries, make_engine


class Base(DeclarativeBase):
    pass


class Part(Base):
    __tablename__ = "part"
    code: Mapped[str] = mapped_column(primary_key=True)
    name: Mapped[str]


class Line(Base):
    __tablename__ = "work_order_line"
    order_id: Mapped[int] = mapped_column(ForeignKey("work_order.id"), primary_key=True)
    line_no: Mapped[int] = mapped_column(primary_key=True)
    part_code: Mapped[str] = mapped_column(ForeignKey("part.code"))
    qty: Mapped[int]
    part: Mapped[Part] = relationship()              # ленивая загрузка по умолчанию


class Order(Base):
    __tablename__ = "work_order"
    id: Mapped[int] = mapped_column(primary_key=True)
    unit_id: Mapped[str]
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    status: Mapped[str]
    title: Mapped[str]
    lines: Mapped[list[Line]] = relationship(order_by=Line.line_no)   # ленивая загрузка по умолчанию


def orders_page(session: Session, limit: int = 200) -> list[dict]:
    """То, что отдаёт страница: заявка + строки с названиями запчастей."""
    query = (
        select(Order)
        .order_by(Order.created_at.desc())
        .limit(limit)
        .options(selectinload(Order.lines).selectinload(Line.part))
    )
    page = []
    for o in session.scalars(query).unique():
        page.append({
            "id": o.id,
            "unit": o.unit_id,
            "title": o.title,
            "lines": [(l.part.name, l.qty) for l in o.lines],
        })
    return page


def main():
    engine = make_engine()
    with Session(engine) as s:          # прогрев: соединение в пуле, кеши
        orders_page(s, 5)
    with Session(engine) as s, count_queries(engine) as q:
        page = orders_page(s)
    checksum = sum(qty for o in page for _, qty in o["lines"])
    print(f"заявок: {len(page)}, строк: {sum(len(o['lines']) for o in page)}, контрольная сумма: {checksum}")
    print(f"запросов к серверу: {q.count}, время: {q.ms:.1f} мс")
    print("OK: не больше 3 запросов" if q.count <= 3 else "ещё не исправлено: больше 3 запросов")


if __name__ == "__main__":
    main()
