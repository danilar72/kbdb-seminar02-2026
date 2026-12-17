"""Измерения EXPLAIN ANALYZE и заполнение отчёта."""
import re
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent


def docker(*args):
    return subprocess.run(['docker', 'compose', *args], cwd=ROOT, check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          encoding='utf-8', errors='replace').stdout


def main():
    docker('cp', './seminar05/seminar05.sql', 'postgres:/tmp/kbdb_sem05/seminar05.sql')
    cmd = ['docker', 'compose', 'exec', '-T', '-e', 'PGCLIENTENCODING=UTF8', 'postgres',
           'psql', '-X', '-U', 'student', '-d', 'plant_sem05', '-v', 'ON_ERROR_STOP=1',
           '-P', 'pager=off', '-f', '/tmp/kbdb_sem05/seminar05.sql']
    lines = []
    with subprocess.Popen(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          encoding='utf-8', errors='replace') as p:
        for line in p.stdout:
            lines.append(line)
            if line.startswith('@BEGIN'):
                print(line.strip()[7:], flush=True)
        status = p.wait()
    log = ''.join(lines)
    (HERE/'plans.txt').write_text(log, encoding='utf-8')
    if status:
        raise SystemExit('Ошибка PostgreSQL. См. seminar05/plans.txt')
    blocks = dict(re.findall(r'^@BEGIN (\w+)\s*\n(.*?)^@END\s*$', log, re.M | re.S))
    def timings(k):
        return [float(x) for x in re.findall(r'Execution Time: ([\d.]+) ms', blocks[k])]
    def best(k):
        return min(timings(k))
    def show(k):
        b = blocks[k]
        if 'Execution Time:' in b:
            # Каждая секция плана начинается с заголовка QUERY PLAN.
            plans = re.split(r'^.*QUERY PLAN.*$', b, flags=re.M)[1:]
            chosen = min(plans, key=lambda x: float(re.search(r'Execution Time: ([\d.]+)',x)[1]))
            lines = [l.strip() for l in chosen.splitlines() if any(t in l for t in
                ('actual time=', 'Buffers:', 'Rows Removed', 'Index Cond:', 'Filter:', 'Sort Method:', 'Heap Fetches:', 'Execution Time:'))]
            b = '\n'.join(lines)
        return '```text\n'+b.strip()+'\n```\n'
    explanations = {
        1:'Составной B-tree (sensor_id, ts) позволяет найти диапазон времени конкретного датчика. Приведение ts::date мешает использовать временную часть индекса; диапазон полуоткрытый и сохраняет результат.',
        2:'Частичный индекс содержит только аварийные остановы, уже упорядоченные по времени внутри агрегата. Индекс только по unit_id потребовал бы фильтрации и сортировки.',
        3:'LATERAL выполняет поиск последнего значения для каждого из 18 датчиков. Внутренний LIMIT 1 и обратное чтение индекса исключают сортировку миллионов строк. Число loops видно в плане.',
        4:'Начальный % не задаёт префикс B-tree. GIN с pg_trgm находит кандидатов по триграммам и проверяет LIKE.',
        5:'GIN по JSONB отбирает неподтверждённые события за весь период. Частичный B-tree (ts, unit_id) содержит только ack=false и ограничивает поиск временем; возможен Index Only Scan.',
        6:'Индекс на lower(message) соответствует выражению запроса. text_pattern_ops позволяет применять диапазонный поиск по префиксу LIKE при языковой сортировке.',
        7:'B-tree хранит каждое значение ts; BRIN хранит границы диапазонов страниц, эффективен при физическом порядке по времени. Нужно обработать 25 920 измерений и вычислить 432 средних. Для дальнейшего ускорения — заранее агрегированные почасовые данные.'}
    labels=['','Составной B-tree + диапазон','Частичный B-tree','LATERAL + индекс A1','GIN pg_trgm','Частичный B-tree','B-tree по выражению','BRIN']
    report=['# Отчёт. Семинар 5–6. Индексы и слой данных','Данилов А.Д., ИУ1-72Б','## Часть A. Оптимизация','Время — минимальное Execution Time из трёх запусков; A8 — одна вставка в каждую пустую копию.','| Задача | До, мс | После, мс | Ускорение | Решение |','|---|---:|---:|---:|---|']
    for i in range(1,8):
        before=f'A{i}_before'; after=f'A{i}_after' if i!=7 else 'A7_brin'
        a,b=best(before),best(after)
        report.append(f'| A{i} | {a:.3f} | {b:.3f} | {a/b:.1f}× | {labels[i]} |')
    for i in range(1,8):
        report += [f'### A{i}. {labels[i]}',explanations[i],'До:',show(f'A{i}_before')]
        for suffix, title in ({1:[('index_only','Только индекс, исходный запрос'),('after','Диапазон'),('equivalence','Проверка эквивалентности')],3:[('after','После'),('equivalence','Проверка эквивалентности')],5:[('gin','Вариант GIN'),('after','Частичный B-tree')],6:[('collation','Локаль БД'),('after','После')],7:[('btree_create','Создание B-tree'),('btree','План B-tree'),('btree_size','Размер B-tree'),('brin_create','Создание BRIN'),('brin','План BRIN'),('brin_size','Размер BRIN')]}.get(i,[('after','После')])):
            k=f'A{i}_{suffix}'; title += f' (лучшее время {best(k):.3f} мс)' if timings(k) else ''
            report += [title+':',show(k)]
    report += ['### A8. Цена индексов',f'Вставка без индексов: {best("A8_bare"):.3f} мс; с индексами: {best("A8_indexed"):.3f} мс; отношение: {best("A8_indexed")/best("A8_bare"):.1f}×.']
    for k in ('A8_bare','A8_indexed','A8_counts','A8_sizes','A8_stats','A8_copy_stats'):
        report += [k+':',show(k)]
    report += ['Каждая вставка обновляет все индексы. GIN может быть особенно дорогим по записи: одна строка соответствует множеству ключей; итог зависит также от pending list. Наибольший индекс по размеру — первая строка статистики (сортировка по bytes), не обязательно самый дорогой по времени. idx_scan = 0 означает отсутствие зарегистрированных сканирований за период наблюдения, а не бесполезность индекса.']
    # Выделить реальные нулевые сканирования и максимальный размер.
    rows=[l.split('|') for l in blocks['A8_stats'].splitlines() if '|' in l]
    rows=[list(map(str.strip,r)) for r in rows if len(r)==5 and r[2].strip().isdigit()]
    if rows:
        report.append('Наибольший индекс: '+rows[0][1]+' ('+rows[0][3]+').')
        report.append('Индексы с idx_scan = 0: '+(', '.join(r[1] for r in rows if r[2]=='0') or 'нет')+'.')
    path=HERE/'report.md'
    old=path.read_text(encoding='utf-8') if path.exists() else ''
    if '\n## Часть B.' in old:
        report.append('## Часть B.'+old.split('\n## Часть B.',1)[1])
    path.write_text(re.sub(r'(?m)(^\|.*\|)\n\n(?=\|)', r'\1\n', '\n\n'.join(report))+'\n', encoding='utf-8')
    print('Готово: seminar05/report.md, seminar05/plans.txt')

if __name__ == '__main__':
    main()
