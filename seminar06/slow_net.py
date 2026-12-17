"""Имитация сети между приложением и базой: TCP-прокси с задержкой.

Запуск в отдельном терминале (оставить работать):
    python seminar06/slow_net.py              # порт 6543 → localhost:5432, задержка 0,5 мс в каждую сторону
    python seminar06/slow_net.py 6543 2       # задержка 2 мс в каждую сторону
Затем в другом терминале направьте скрипт через прокси:
    PGPORT=6543 python seminar06/b1_n_plus_one.py          (Windows PowerShell: $env:PGPORT=6543)
"""
import asyncio
import sys

LISTEN_PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 6543
DELAY = (float(sys.argv[2]) if len(sys.argv) > 2 else 0.5) / 1000
TARGET = ("127.0.0.1", 5432)


async def pipe(reader, writer):
    try:
        while data := await reader.read(65536):
            await asyncio.sleep(DELAY)
            writer.write(data)
            await writer.drain()
    except (ConnectionError, OSError):
        pass
    finally:
        writer.close()


async def handle(client_reader, client_writer):
    server_reader, server_writer = await asyncio.open_connection(*TARGET)
    await asyncio.gather(pipe(client_reader, server_writer), pipe(server_reader, client_writer))


async def main():
    server = await asyncio.start_server(handle, "127.0.0.1", LISTEN_PORT)
    print(f"прокси: 127.0.0.1:{LISTEN_PORT} → {TARGET[0]}:{TARGET[1]}, задержка {DELAY * 1000:g} мс в каждую сторону. Ctrl+C — остановить")
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
