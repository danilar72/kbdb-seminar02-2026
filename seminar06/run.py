"""Замеры слоя данных и заполнение общей части B отчёта."""
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
ENV = dict(os.environ, PGHOST='127.0.0.1', PGPORT='5432', PGUSER='student',
           PGPASSWORD='student', PGDATABASE='plant_sem06', PYTHONIOENCODING='utf-8', PYTHONUTF8='1')
ENV.pop('KBDB_BASELINE', None)
ENV.pop('TEST_DATABASE_URL', None)
LOG = []


def run(label, args, env=None, codes=(0,)):
    print('\n'+label, flush=True)
    out = []
    with subprocess.Popen(args, cwd=ROOT, env=env or ENV, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, encoding='utf-8', errors='replace') as p:
        for line in p.stdout:
            out.append(line)
            print(line.rstrip(), flush=True)
        status = p.wait()
    result = ''.join(out)
    LOG.append(label+'\n'+result)
    (HERE/'results.txt').write_text('\n\n'.join(LOG),encoding='utf-8')
    if status not in codes:
        raise SystemExit(f'{label}: код {status}. См. seminar06/results.txt')
    return result


def py(label, name, *args, env=None, codes=(0,)):
    return run(label, [sys.executable, str(HERE/name), *args], env, codes)


def fenced(s):
    return '```text\n'+s.strip()+'\n```'


def b1_values(s):
    m=re.search(r'запросов к серверу: (\d+), время: ([\d.]+)',s)
    c=re.search(r'контрольная сумма: (\d+)',s)
    if not m or not c:
        raise RuntimeError('Не удалось прочитать вывод B1')
    return int(m[1]),float(m[2]),int(c[1])


def restore_measurements():
    """Восстановить реальные результаты B1–B5, не повторяя замеры."""
    labels = [
        'B1 до, без прокси', 'B1 после, без прокси',
        'B1 до, с прокси', 'B1 после, с прокси',
        'B4 без пула', 'B4 пул 2', 'B4 пул 5', 'B4 пул 10', 'B4 пул 20',
        'B2 пакетная запись', 'B3 исходная проверка в учебной копии',
        'B3 исправленная проверка', 'Копирование B5', 'B5 роли и политики',
    ]
    all_labels = labels + ['B6 тесты до исправления', 'B6 тесты после исправления']
    path = HERE / 'results.txt'
    if not path.exists():
        raise SystemExit('Не найден seminar06/results.txt. Сохраните исходные результаты.')
    original = path.read_text(encoding='utf-8')
    matches = list(re.finditer(r'^(?:' + '|'.join(map(re.escape, all_labels)) + r')$', original, re.M))
    if [m.group() for m in matches[:len(labels)]] != labels:
        raise SystemExit('В results.txt не найдены все результаты B1–B5 в нужном порядке. Файл не изменён.')
    values = {}
    for i, m in enumerate(matches[:len(labels)]):
        end = matches[i+1].start() if i+1 < len(matches) else len(original)
        values[m.group()] = original[m.end():end].strip('\n')+'\n'
    if 'Все атаки отражены.' not in values[labels[11]]:
        raise RuntimeError('Сохранённая проверка B3 не пройдена')
    backup = HERE / 'results_before_resume.txt'
    if not backup.exists():
        backup.write_text(original, encoding='utf-8')
    LOG[:] = [label+'\n'+values[label] for label in labels]
    return ([values[l] for l in labels[:2]], [values[l] for l in labels[2:4]],
            [values[l] for l in labels[4:9]], values[labels[9]], values[labels[10]],
            values[labels[11]], values[labels[13]])


def main():
    if '--resume-b6' in sys.argv:
        direct, network, pools, load, attack_before, attack_after, roles = restore_measurements()
        print('B1–B5: загружены сохранённые результаты. Продолжаем с B6.', flush=True)
    else:
        direct=[py('B1 до, без прокси','b1_baseline.py'),py('B1 после, без прокси','b1_n_plus_one.py')]
        proxy_env=dict(ENV,PGPORT='6543')
        # Проверяем, что порт не занят другим процессом.
        with socket.socket() as s:
            if s.connect_ex(('127.0.0.1',6543)) == 0:
                raise SystemExit('Порт 6543 занят. Закройте ранее запущенный slow_net.py.')
        proxy=subprocess.Popen([sys.executable,str(HERE/'slow_net.py')],cwd=ROOT,env=ENV,
                               stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        try:
            for _ in range(100):
                if proxy.poll() is not None:
                    raise RuntimeError('Прокси не запустился')
                try:
                    with socket.create_connection(('127.0.0.1',6543),timeout=0.2):
                        break
                except OSError:
                    time.sleep(0.1)
            else:
                raise RuntimeError('Прокси не отвечает')
            network=[py('B1 до, с прокси','b1_baseline.py',env=proxy_env),py('B1 после, с прокси','b1_n_plus_one.py',env=proxy_env)]
            pools=[py('B4 без пула','b4_pool.py','connect',env=proxy_env)]
            for size in (2,5,10,20):
                pools.append(py(f'B4 пул {size}','b4_pool.py','pool',str(size),env=proxy_env))
        finally:
            proxy.terminate()
            proxy.wait(timeout=10)
        load=py('B2 пакетная запись','b2_load.py')
        attack_before=py('B3 исходная проверка в учебной копии','b3_baseline.py','check')
        attack_after=py('B3 исправленная проверка','b3_injection.py','check')
        if 'Все атаки отражены.' not in attack_after:
            raise RuntimeError('Проверка B3 не пройдена')
        run('Копирование B5',['docker','compose','cp','./seminar06/seminar06.sql','postgres:/tmp/kbdb_sem06/seminar06.sql'])
        roles=run('B5 роли и политики',['docker','compose','exec','-T','-e','PGCLIENTENCODING=UTF8','postgres','psql','-X','-U','student','-d','plant_sem06','-a','-P','pager=off','-f','/tmp/kbdb_sem06/seminar06.sql'])
    # B5 содержит ровно две намеренные ошибки.
    errors=[line for line in roles.splitlines() if re.match(r'^(?:psql:.*?:\d+:\s*)?ERROR:', line)]
    if len(errors)!=2 or not any('permission denied' in l for l in errors) or not any('row-level security policy' in l for l in errors):
        raise RuntimeError('Неожиданный вывод B5: см. results.txt')
    testcmd=[sys.executable,'-m','pytest','seminar06/tests','-v','--tb=short']
    before_tests=run('B6 тесты до исправления',testcmd,dict(ENV,KBDB_BASELINE='1'),codes=(1,))
    if not re.search(r'1 failed, 2 passed', before_tests) or 'проблема N+1' not in before_tests:
        raise RuntimeError('B6: исходный тест должен падать только из-за N+1. См. results.txt')
    after_tests=run('B6 тесты после исправления',testcmd,ENV)
    if not re.search(r'3 passed', after_tests):
        raise RuntimeError('B6: ожидались три пройденных теста. См. results.txt')
    vals=[b1_values(x) for x in direct+network]
    if len({v[2] for v in vals})!=1 or vals[1][0]>3 or vals[3][0]>3:
        raise RuntimeError('B1: изменился результат или запросов больше трёх')
    report=['## Часть B. Слой данных из кода','### B1. N+1',
            '| Режим | Запросов до | мс до | Запросов после | мс после |','|---|---:|---:|---:|---:|',
            f'| Без прокси | {vals[0][0]} | {vals[0][1]} | {vals[1][0]} | {vals[1][1]} |',
            f'| С прокси | {vals[2][0]} | {vals[2][1]} | {vals[3][0]} | {vals[3][1]} |',
            f'Контрольная сумма: {vals[0][2]} во всех запусках. selectinload(Order.lines).selectinload(Line.part) загружает заявки, строки и запчасти отдельными пакетными запросами. До исправления SQLAlchemy хранит объекты запчастей в identity map: повторное обращение к той же запчасти не требует нового запроса.',
            '### B2. Пакетная запись','Все четыре способа реально вставляют 20 000 строк (без экстраполяции).']
    table=['| Способ | Время, мс | Строк |','|---|---:|---:|']
    for line in load.splitlines():
        m=re.match(r'(.*?)\s+(\d+) мс\s+строк в таблице: (\d+)',line)
        if m: table.append(f'| {m[1].strip()} | {m[2]} | {m[3]} |')
    if len(table)!=6 or any(not l.endswith('| 20000 |') for l in table[2:]):
        raise RuntimeError('B2: число строк не совпало')
    report += ['\n'.join(table),'executemany уменьшает число фиксаций, но выполняет отдельные запросы. execute_values группирует строки в INSERT, COPY передаёт поток данных.',
               '### B3. SQL-инъекция','Исходная проверка только на локальной учебной копии demo_order:',fenced(attack_before),
               'Исправление: значение unit передаётся параметром %s; имя сортировки проверяется по белому списку и экранируется Identifier.',fenced(attack_after),
               '### B4. Пул соединений']
    table=['| Режим | Запросов/с | Медиана, мс | 95%, мс |','|---|---:|---:|---:|']
    rates=[]
    for text in pools:
        m=re.search(r'([^\n]+?)\s+запросов/с:\s*(\d+)\s+медиана:\s*([\d.]+) мс\s+95 %:\s*([\d.]+)',text)
        if not m: raise RuntimeError('B4: отсутствуют результаты')
        table.append(f'| {m[1].strip()} | {m[2]} | {m[3]} | {m[4]} |')
        rates.append(int(m[2]))
    sizes=(2,5,10,20)
    best=max(rates[1:]); chosen=next(s for s,r in zip(sizes,rates[1:]) if r>=best*.9)
    report += ['\n'.join(table),f'Логических процессоров на клиенте: {os.cpu_count()}. По результатам этого опыта разумный начальный размер пула — {chosen}: минимальный из проверенных размеров, дающий не менее 90% максимальной измеренной пропускной способности. Для сервера размер уточняется по нагрузке, числу ядер сервера и лимиту подключений.',
               '### B5. Роли и политики',fenced(roles),'plant_app имеет SELECT, INSERT, UPDATE, но не DELETE. RLS ограничивает dispatcher_north по station_id. student является суперпользователем и обходит RLS.',
               '### B6. Интеграционные тесты','До исправления:',fenced(before_tests),'После исправления:',fenced(after_tests)]
    text='\n\n'.join(report)+'\n'; text=re.sub(r'(?m)(^\|.*\|)\n\n(?=\|)',r'\1\n',text)
    (HERE/'report_b.md').write_text(text,encoding='utf-8')
    shared=ROOT/'seminar05'/'report.md'
    if shared.exists():
        old=shared.read_text(encoding='utf-8').split('\n## Часть B.',1)[0].rstrip()
        shared.write_text(old+'\n\n'+text,encoding='utf-8')
        print('Общий отчёт: seminar05/report.md')
    print('Готово: seminar06/report_b.md, seminar06/results.txt')

if __name__=='__main__':
    main()
