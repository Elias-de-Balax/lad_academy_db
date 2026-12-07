/*
1.Полнотекстовый поиск по постам. Добавьте в таблицу posts ещё 5 постов (не забудьте про формы слова — например, «пост»,
«поста», «постов»). Напишите запрос, который находит все посты по слову в любой форме через to_tsvector + plainto_tsquery
(конфиг 'russian'). Затем выполните тот же поиск через ILIKE и запишите в комментарии, чем отличаются результаты и почему.
*/

SELECT count(*) AS count_posts
FROM posts
WHERE to_tsvector('russian', title || ' ' || content) @@ plainto_tsquery('russian', 'постов')

UNION

SELECT count(*) AS count_posts
FROM posts
WHERE title || ' ' || content ILIKE '%постов%';

/*
Результаты этих двух запросов будут отличаться, потому что они используют разные механизмы поиска:
- полнотекстовый поиск (FTS)
- поиск по фиксированному шаблону (подстроке)
*/

/*
2. Ранжирование и сниппеты. Для найденных постов отсортируйте выдачу по релевантности (ts_rank), выведите топ-3, а для
каждого — сниппет через ts_headline с подсветкой <mark>. Сравните ts_rank и ts_rank_cd.
*/

WITH
    _query AS (
        SELECT plainto_tsquery('russian', 'постов') AS query
    ),
    _posts AS (
        SELECT
            *,
            to_tsvector('russian', title || ' ' || content) AS vector
        FROM posts
    ),
    _posts_top3 AS (
        SELECT
            p.id,
            p.title,
            p.content,
            ts_rank(p.vector, q.query) AS rank,
            ts_rank_cd(p.vector, q.query) AS rank_cd
        FROM _posts p
            CROSS JOIN _query q
        WHERE p.vector @@ q.query
        ORDER BY rank DESC
        LIMIT 3
    )

SELECT
    p.*,
    ts_headline(
        'russian',
        p.content,
        q.query,
        'StartSel=<mark>, StopSel=</mark>, HighlightAll=TRUE'
    ) AS headline
FROM _posts_top3 p CROSS JOIN _query q;

-- ts_rank и ts_rank_cd дают разные результаты, тк ts_rank учитывает частоту слов, ts_rank_cd — насколько близко
-- слова расположены друг к другу.

/*
3. Индекс и EXPLAIN. Добавьте сгенерированную tsvector-колонку и создайте GIN-индекс. Затем:
вставьте не менее 1000 постов через generate_series;
выполните EXPLAIN (ANALYZE) для поискового запроса до и после создания индекса;
опишите в комментарии разницу в плане (Seq Scan → Bitmap Index Scan) и во времени.
*/

EXPLAIN (ANALYZE)
SELECT * FROM posts
WHERE to_tsvector('russian', title || ' ' || content) @@ plainto_tsquery('russian', 'пост');

/*
До индекса:
Seq Scan on posts  (cost=0.00..303.50 rows=5 width=249) (actual time=0.101..23.009 rows=500 loops=1)
Planning Time: 0.136 ms
Execution Time: 22.972 ms
*/

ALTER TABLE posts
    ADD COLUMN search_vector tsvector
        GENERATED ALWAYS AS (to_tsvector('russian', title || ' ' || content)) STORED;

CREATE INDEX posts_search_idx ON posts USING GIN (search_vector);

EXPLAIN (ANALYZE)
SELECT * FROM posts_with_index
WHERE search_vector @@ plainto_tsquery('russian', 'пост');

/*
После индекса:
Bitmap Heap Scan on posts  (cost=8.58..25.68 rows=5 width=281) (actual time=0.058..0.227 rows=500 loops=1)
- Bitmap Index Scan on posts_search_idx  (cost=0.00..8.58 rows=5 width=0) (actual time=0.048..0.048 rows=500 loops=1)
Planning Time: 0.064 ms
Execution Time: 0.238 ms
*/

-- Оценка общей стоимости уменьшилась с 303.50 до 25.68
-- Время выполнения уменьшилось с 23.009 до 0.227 мс

/*
4. ⭐ websearch_to_tsquery и русский язык. Изучите websearch_to_tsquery('russian', ...): кавычки для точной фразы
("точная фраза"), -слово для исключения, OR и * для префикса. Напишите запрос, который ищет по фразе с исключением слова,
и проверьте результат. Затем установите русский конфиг по умолчанию для базы (ALTER DATABASE … SET
default_text_search_config = 'russian';) и запишите в комментарии, зачем это нужно (чтобы не указывать конфиг в каждом
вызове и чтобы конфигурация поиска совпадала с индексом).
*/

SELECT * FROM posts
WHERE to_tsvector('russian', title || ' ' || content)
        @@ websearch_to_tsquery('russian', '"новые посты" OR блог* -архив');

-- Не нужно каждый раз писать 'russian' в вызовах to_tsquery, to_tsvector и т.д.
-- Если GIN-индекс создан без явного указания конфига, то он использует default_text_search_config на момент создания
-- индекса в текущем сеансе. Для вступления в силу изменений необходимо переподключиться к базе.
ALTER DATABASE db_name SET default_text_search_config = 'russian';

/*
5. ⭐⭐ JSONB + индекс. Добавьте в posts колонку meta JSONB, заполните её данными (автор, теги, просмотры, произвольные
поля) и напишите запросы с операторами ->, ->>, @>. Создайте GIN-индекс по meta, выполните EXPLAIN для запроса с @> до
и после индекса и опишите разницу.
*/

ALTER TABLE posts ADD COLUMN meta JSONB;

-- структура данных в meta: {author: str, tags: [str], views: int, published: str}
-- published — произвольное поле

SELECT
    id,
    meta -> 'author' AS author_json,
    meta ->> 'author' AS author_text,
    meta -> 'tags' -> 0 AS first_tag_json,
    meta -> 'tags' ->> 0 AS first_tag_text,
    (meta ->> 'views')::int AS views,
    meta ? 'published' AS is_published -- если нет поля published, то false
FROM posts
WHERE (meta ->> 'views')::int > 9900
ORDER BY views DESC;

SELECT id, title FROM posts WHERE meta @> '{"tags": ["архив"]}';
SELECT id, title FROM posts WHERE meta @> '{"author": "Иван Петров"}';
SELECT id, title FROM posts WHERE meta @> '{"tags": ["jsonb", "практика"]}';
SELECT id, title FROM posts WHERE meta @> '{"published": "2026-01-02"}'; -- если NULL, то строка отбрасывается

-- EXPLAIN до индекса
EXPLAIN (ANALYZE)
SELECT * FROM posts WHERE meta @> '{"tags": ["архив"]}';

/*
До индекса:
Seq Scan on posts  (cost=0.00..103.50 rows=20 width=407) (actual time=0.072..0.513 rows=20 loops=1)
Planning Time: 0.255 ms
Execution Time: 0.530 ms
*/

CREATE INDEX posts_meta_idx ON posts USING GIN (meta);

-- EXPLAIN после индекса
ANALYZE posts;
EXPLAIN (ANALYZE)
SELECT * FROM posts WHERE meta @> '{"tags": ["архив"]}';

/*
После индекса:
Bitmap Heap Scan on posts  (cost=13.10..63.30 rows=20 width=407) (actual time=0.035..0.089 rows=20 loops=1)
Bitmap Index Scan on posts_meta_idx  (cost=0.00..13.09 rows=20 width=0) (actual time=0.021..0.021 rows=20 loops=1)
Planning Time: 0.499 ms
Execution Time: 0.120 ms
*/

-- Оценка общей стоимости уменьшилась с 103.50 до 63.30
-- Время выполнения — с 0.5 до 0.12 мс.

