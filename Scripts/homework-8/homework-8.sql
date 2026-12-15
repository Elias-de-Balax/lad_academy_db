/*
Сохраните SQL-решения, фрагменты вывода EXPLAIN (ANALYZE, BUFFERS) (в комментариях) и выводы в файл homework8.sql.

Оптимизация отчёта по автору и тегу:
Возьмите запрос: «найти 10 самых популярных опубликованных постов конкретного автора (author_id = 1) за последние 30 дней».
Снимите EXPLAIN (ANALYZE, BUFFERS) до индекса.
Спроектируйте оптимальный составной (или частичный составной) индекс, объясните в комментарии выбор порядка колонок,
создайте индекс и снимите EXPLAIN (ANALYZE, BUFFERS) после (приложите сравнение Execution Time и Buffers).
*/

-- Таблица posts на 200000+ строк
ANALYSE posts;

SET enable_seqscan = off;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM posts WHERE author_id = 1;
SET enable_seqscan = on;

CREATE INDEX posts_author_id_idx ON posts (author_id);

/*
До индекса:
Seq Scan on posts  (cost=0.00..37418.30 rows=39951 width=1332) (actual time=0.014..60.061 rows=40004 loops=1)
  Filter: (author_id = 1)
  Rows Removed by Filter: 160016
  Buffers: shared hit=15638 read=19280
Planning Time: 0.058 ms
Execution Time: 61.464 ms

С принудительным индексом:
Bitmap Heap Scan on posts  (cost=443.78..37533.38 rows=39675 width=1332) (actual time=9.632..113.809 rows=40004 loops=1)
  Recheck Cond: (author_id = 1)
  Heap Blocks: exact=25642
  Buffers: shared hit=62 read=25615 written=11
  ->  Bitmap Index Scan on posts_author_id_idx  (cost=0.00..433.86 rows=39675 width=0) (actual time=5.421..5.422 rows=40004 loops=1)
        Index Cond: (author_id = 1)
        Buffers: shared read=35
Planning Time: 0.126 ms
Execution Time: 115.099 ms
*/

-- Seq Scan до сих пор быстрее принудительного индексирования.
-- Поэтому делаем кластеризацию таблицы по индексу и снова смотрим EXPLAIN.
-- Кластеризация нужна, чтобы строки одного автора лежали плотнее, и запрос сможет прочитать меньше страниц.
CLUSTER posts USING posts_author_id_idx;
ANALYSE posts;

/*
С индексом:
Index Scan using posts_author_id_idx on posts  (cost=0.29..7979.79 rows=39971 width=1332) (actual time=0.036..25.633 rows=40004 loops=1)
  Index Cond: (author_id = 1)
  Buffers: shared read=7731
Planning:
  Buffers: shared hit=62 read=2
Planning Time: 0.541 ms
Execution Time: 26.897 ms
*/

/*
Сравнение GIN + pg_trgm vs B-tree на большой таблице (100 000+ строк):
На наших 100 000+ строках posts сравните план и время выполнения SELECT id, title FROM posts WHERE title ILIKE '%42500%';
с триграммным GIN-индексом (idx_posts_title_trgm) и без него (временно удалив индекс внутри BEGIN; DROP INDEX ...;
EXPLAIN ANALYZE ...; ROLLBACK; — безопасный способ без потери индекса!). Зафиксируйте разницу в миллисекундах в
комментарии.
*/

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title FROM posts WHERE title ILIKE '%42500%';

CREATE INDEX posts_title_42500_idx
    ON posts USING btree (id)
    WHERE title ILIKE '%42500%';

CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE INDEX posts_title_trgm_idx
    ON posts USING gin (title gin_trgm_ops);

/*
Без индекса:
Seq Scan on posts  (cost=0.00..47020.03 rows=34344 width=203) (actual time=0.127..237.314 rows=50000 loops=1)
  Filter: ((title)::text ~~* '%42500%'::text)
  Rows Removed by Filter: 150020
  Buffers: shared hit=15121 read=29399
Planning Time: 0.408 ms
Execution Time: 238.248 ms

С индексом B-tree:
Bitmap Heap Scan on posts  (cost=564.61..44655.79 rows=34347 width=203) (actual time=8.610..49.449 rows=50000 loops=1)
  Recheck Cond: ((title)::text ~~* '%42500%'::text)
  Heap Blocks: exact=10208
  Buffers: shared hit=10208 read=138
  ->  Bitmap Index Scan on posts_title_42500_idx  (cost=0.00..556.02 rows=34347 width=0) (actual time=7.123..7.124 rows=50000 loops=1)
        Buffers: shared read=138
Planning:
  Buffers: shared hit=16 read=1
Planning Time: 2.206 ms
Execution Time: 51.343 ms

C триграммным индексом:
Bitmap Heap Scan on posts  (cost=259.99..44351.17 rows=34347 width=203) (actual time=8.219..95.290 rows=50000 loops=1)
  Recheck Cond: ((title)::text ~~* '%42500%'::text)
  Heap Blocks: exact=10208
  Buffers: shared hit=723 read=9523 written=248
  ->  Bitmap Index Scan on posts_title_trgm_idx  (cost=0.00..251.41 rows=34347 width=0) (actual time=6.763..6.763 rows=50000 loops=1)
        Index Cond: ((title)::text ~~* '%42500%'::text)
        Buffers: shared hit=38
Planning:
  Buffers: shared hit=25
Planning Time: 0.405 ms
Execution Time: 96.557 ms

Запрос c индексом B-tree вернул 50000 строк за 51,343 мс, в 1,88 раза быстрее прогона с GIN и в 4,64 раза быстрее
прогона без индекса.
*/

/*
Конкурентная очередь задач (SELECT ... FOR UPDATE SKIP LOCKED):
Изучите модификатор SKIP LOCKED (и NOWAIT) для SELECT ... FOR UPDATE.
Создайте тестовую таблицу очереди email_jobs(id SERIAL PRIMARY KEY, payload TEXT, status VARCHAR(20) DEFAULT 'pending')
с 5 записями.
В двух параллельных окнах psql откройте транзакции:
Окно 1: BEGIN; SELECT * FROM email_jobs WHERE status = 'pending' ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED; → забирает
задачу id = 1.
Окно 2 (не дожидаясь коммита Окна 1!): выполните ту же команду — убедитесь, что Окно 2 не зависло, а мгновенно взяло
задачу id = 2!
Запишите сценарий и объяснение в homework8.sql, почему именно на SKIP LOCKED строят фоновые очереди задач в PostgreSQL.
*/

/*
FOR UPDATE блокирует выбранную строку до конца транзакции. С SKIP LOCKED другие обработчики пропускают занятые строки
и параллельно забирают свободные задачи. Порядок по id применяется к доступным задачам, поэтому более поздняя задача
может начаться раньше заблокированной. Обычный FOR UPDATE в этом примере ждал бы снятия блокировки с id = 1, а
FOR UPDATE NOWAIT сразу вернул бы ошибку.
В рабочей очереди обработчик в той же транзакции меняет статус выбранной задачи, например на processing, и делает COMMIT.
После снятия блокировки задача уже не подходит под условие status = 'pending'. Если транзакция откатится до фиксации
смены статуса, задача снова будет доступна для выбора.
*/

/*
**Исследование алгоритмов JOIN: Nested Loop vs Hash Join (* со звёздочкой):**
Выполните EXPLAIN ANALYZE для двух запросов к posts JOIN authors ON authors.id = posts.author_id:
А: с узким фильтром WHERE posts.id = 42 (1 строка);
Б: без фильтра по всей таблице 100 000+ строк.
Объясните в комментарии, почему в случае А планировщик выбрал Nested Loop, а в случае Б — Hash Join (или Merge Join).
*/

-- А. Один пост по первичному ключу.
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    p.id,
    p.title,
    a.name AS author_name
FROM posts AS p
    JOIN authors AS a ON a.id = p.author_id
WHERE p.id = 42;

/*
Nested Loop  (cost=0.56..16.76 rows=1 width=421) (actual time=0.042..0.043 rows=1 loops=1)
  Buffers: shared hit=6
  -> Index Scan using posts_pkey on posts p  (actual time=0.026..0.027 rows=1 loops=1)
       Index Cond: (id = 42)
       Buffers: shared hit=4
  -> Index Scan using authors_pkey on authors a  (actual time=0.012..0.013 rows=1 loops=1)
       Index Cond: (id = p.author_id)
       Buffers: shared hit=2
Planning Time: 0.635 ms
Execution Time: 0.097 ms

Условие по уникальному posts.id даёт максимум одну строку. PostgreSQL находит её через posts_pkey и один раз обращается
к authors_pkey по найденному author_id. Для одной пары строк достаточно двух точечных обращений по индексам.
*/

-- Б. Все посты с именами авторов.
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    p.id,
    p.title,
    a.name AS author_name
FROM posts AS p
    JOIN authors AS a ON a.id = p.author_id;

/*
Hash Join  (cost=12.25..47079.75 rows=200020 width=421) (actual time=0.074..128.485 rows=200020 loops=1)
  Hash Cond: (p.author_id = a.id)
  Buffers: shared hit=11243 read=33278
  -> Seq Scan on posts p  (actual time=0.026..98.823 rows=200020 loops=1)
       Buffers: shared hit=11242 read=33278
  -> Hash  (actual time=0.023..0.024 rows=10 loops=1)
       Buckets: 1024  Batches: 1  Memory Usage: 9kB
       Buffers: shared hit=1
       -> Seq Scan on authors a  (actual time=0.007..0.009 rows=10 loops=1)
            Buffers: shared hit=1
Planning Time: 0.735 ms
Execution Time: 132.513 ms

Запросу нужны все 200 020 постов, поэтому PostgreSQL читает posts последовательно. Из 10 строк authors он один раз
строит хеш-таблицу по id. Для каждого поста PostgreSQL ищет совпадение по author_id в этой хеш-таблице.
*/

/*
**Итоговый мост к курсу Django (* со звёздочкой):**
Опишите в комментарии (как мини-шпаргалку перед модулем Django), как каждую из тем модуля PostgreSQL вы будете
применять в Django:
- типы данных, FK и ON DELETE → поля моделей и on_delete;
- UniqueConstraint(condition=Q(...)) и Meta.indexes → частичные и составные индексы;
- select_related / prefetch_related / only() / F() → борьба с N+1 и Lost Update;
- transaction.atomic() + select_for_update() → целостность и блокировки.
*/

/*
Мини-шпаргалка перед модулем Django (Сгенерировано OpenAI GPT-6.2 Sol, ибо я пока не имею опыта в Django):

1. Типы данных и внешние ключи
   Для поста опишу title как CharField(max_length=255), content как TextField,
   is_published как BooleanField, views как IntegerField, created_at как
   DateTimeField, а метаданные JSONB как JSONField. Связь с автором задам
   через ForeignKey(Author, on_delete=...).
   При удалении через ORM выберу models.PROTECT, чтобы запретить удаление автора
   с постами, models.CASCADE, чтобы удалить и посты, или models.SET_NULL
   вместе с null=True, чтобы сохранить посты без автора.

2. Частичные и составные индексы
   Если заголовок должен быть уникальным среди опубликованных постов одного
   автора, добавлю такое ограничение в Meta.constraints.
       models.UniqueConstraint(fields=['author', 'title'],
                               condition=Q(is_published=True),
                               name='uq_pub_post_author_title')
   PostgreSQL обеспечит это правило частичным уникальным индексом.
   Для списка опубликованных постов автора от новых к старым добавлю такой
   индекс в Meta.indexes.
       models.Index(fields=['author', '-created_at'],
                    condition=Q(is_published=True),
                    name='idx_pub_author_created')
   По автору фильтрую на равенство, а дату использую для сортировки. Без condition
   составной индекс охватит все посты. Оба определения попадут в миграции.

3. N+1, лишние столбцы и потерянные обновления
   select_related('author') загрузит посты и их авторов одним запросом с JOIN.
   prefetch_related('tags') загрузит теги отдельным запросом для всей выборки
   постов и свяжет их в Python. Так в цикле не понадобится запрос на каждый пост.
   only('id', 'title') использую для списка, где нужны только эти поля. Чтение
   отложенного content в цикле снова приведёт к дополнительным запросам.
   Post.objects.filter(pk=post_id).update(views=F('views') + 1) увеличит счётчик
   одним UPDATE в БД. Параллельные инкременты не затрут друг друга, поскольку
   каждый UPDATE прибавляет единицу к текущему значению строки.

4. Транзакции и блокировки строк
   Если перед записью нужно прочитать строку и проверить её состояние, выполню
   чтение и запись внутри with transaction.atomic(). Например, получу задачу
   через EmailJob.objects.select_for_update(skip_locked=True).filter(
       status='pending').order_by('pk').first()
   Если задача найдена, сохраню статус processing в той же транзакции.
   PostgreSQL удержит блокировку строки до завершения транзакции, а другие
   воркеры с skip_locked=True пропустят её. При исключении, вышедшем из блока
   atomic(), изменения в блоке откатятся.
*/
