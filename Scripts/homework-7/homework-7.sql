/*
Процент роста/падения и скользящее среднее (LAG, AVG OVER с рамкой окна):
Изучите определение рамки окна ROWS BETWEEN 2 PRECEDING AND CURRENT ROW.
Для всех опубликованных постов в хронологическом порядке (ORDER BY created_at, id) выведите: id, title, views,
moving_avg_3 — скользящее среднее просмотров по текущему и двум предыдущим постам, а также next_post_title — заголовок
следующего по дате поста (LEAD(title)).
*/

SELECT
    id,
    title,
    views,
    ROUND((views - LAG(views) OVER w) * 100.0 / NULLIF(LAG(views) OVER w, 0), 2) AS views_change_pct,
    ROUND(
        AVG(views) OVER (
            ORDER BY created_at, id
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ), 2
    ) AS moving_avg_3,
    LEAD(title) OVER w AS next_post_title
FROM posts
WHERE is_published
WINDOW w AS (ORDER BY created_at, id)
ORDER BY created_at, id;

/*
FIRST_VALUE / LAST_VALUE и ловушка рамки по умолчанию:
Изучите поведение LAST_VALUE(...) OVER (PARTITION BY ... ORDER BY ...): почему по умолчанию LAST_VALUE возвращает
значение текущей строки, а не последней строки всего раздела (из-за рамки RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT
ROW)?
Напишите запрос, который выводит каждый пост рядом с названием самого первого и самого последнего (по дате создания)
поста своего автора, используя правильную рамку ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING.
*/

SELECT
    p.id,
    p.title,
    a.name AS author,
    FIRST_VALUE(p.title) OVER w AS first_post_title,
    LAST_VALUE(p.title) OVER w AS last_post_title
FROM posts p
    JOIN authors a ON a.id = p.author_id
WINDOW w AS (
    PARTITION BY p.author_id
    ORDER BY p.created_at, p.id
    ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
)
ORDER BY p.author_id, p.created_at, p.id;

-- Вместо комментария дам ссылку на статью по этой теме: https://habr.com/ru/companies/otus/articles/1087296/
-- Там есть про first_value и last_value

/*
Топ-1 тег каждого автора через LATERAL:
Используя authors LEFT JOIN LATERAL (...) ON TRUE, найдите для каждого автора его главный (самый часто используемый)
тег в опубликованных постах (a.username, top_tag_name, uses_count), а при равенстве частоты — по алфавиту t.name ASC.
*/

SELECT
    a.name AS author_name,
    top.top_tag_name,
    top.uses_count
FROM authors a
    LEFT JOIN LATERAL (
        SELECT
            t.name AS top_tag_name,
            COUNT(p.id) AS uses_count
        FROM posts p
            JOIN post_tags pt ON pt.post_id = p.id
            JOIN tags t ON t.id = pt.tag_id
        WHERE p.author_id = a.id
          AND p.is_published
        GROUP BY t.id, t.name
        ORDER BY uses_count DESC, t.name
        LIMIT 1
    ) top ON TRUE
ORDER BY author_name, a.id;

/*
Поисковый рейтинг внутри категории (FTS + JSONB + оконная функция):
Объедините возможности Занятий 6 и 7: найдите все посты по поисковому запросу websearch_to_tsquery('russian', ...) с
фильтрацией по metadata (@>), выведите их ts_rank_cd, место этого поста в поисковой выдаче (RANK() OVER (ORDER BY
ts_rank_cd(...) DESC)) и сниппет ts_headline.
*/

WITH _q AS (
    SELECT WEBSEARCH_TO_TSQUERY('russian', 'postgresql OR индексы OR запрос') AS query
)
SELECT
    p.id,
    p.title,
    c.name AS category_name,
    TS_RANK_CD(p.search_vector, _q.query) AS rank_cd,
    RANK() OVER (ORDER BY TS_RANK_CD(p.search_vector, _q.query) DESC) AS search_place,
    TS_HEADLINE(
        'russian',
        COALESCE(p.content, p.title),
        _q.query,
        'StartSel=<mark>, StopSel=</mark>, HighlightAll=true'
    ) AS snippet
FROM posts p
    CROSS JOIN _q
    LEFT JOIN categories c ON c.id = p.category_id
WHERE p.search_vector @@ _q.query
  AND p.meta @> '{"lang": "ru", "published": true}'::jsonb
ORDER BY search_place, p.title;

/*
**ИИ-практика: декомпозиция и ревью сложного SQL (* со звёздочкой):**
Попросите любого ИИ-ассистента написать запрос на нашей схеме blog: «Выведи авторов, чей суммарный рейтинг/просмотры за
последний месяц вошли в топ-50% (медиана или NTILE(2)), вместе с их лучшим постом и числом уникальных комментаторов под
их постами».
Вставьте в homework7.sql:
ваш точный промпт (в комментарии);
исходный запрос, который выдал ИИ;
ваш разбор: какие ошибки или неточности (если были — имена колонок, NULL, LEFT JOIN, умножение строк, устаревшие приёмы)
вы нашли и исправленную проверенную версию запроса, которая реально работает на вашей БД blog.
*/

/*
Так как работаю с ИИ через JetBrains DataGrip, то он имеет доступ к схеме blog и сам анализирует структуру таблиц, то
запрос он, по сути, делает правильным. Использовались модели Claude Sonnet 5.5 и OpenAI GPT-6.2 Astra.

Точный промпт:
В схеме blog проанализируй таблицы и напиши такой запрос: Выведи авторов, чей суммарный
рейтинг/просмотры за последний месяц вошли в топ-50% (медиана или NTILE(2)), вместе с их лучшим постом
и числом уникальных комментаторов под их постами. Используй дату создания последнего
поста как опорную дату для поиска авторов в топе.
*/

WITH
    ref AS (
        SELECT max(created_at) AS ref_ts FROM posts
    ),
    month_posts AS (
        -- SELECT p.* -- вместо * перечислил нужные поля для задачи
        SELECT
            p.id,
            p.author_id,
            p.title,
            p.rating,
            p.views
        FROM posts p
            CROSS JOIN ref r
        WHERE p.is_published
          AND (p.created_at > r.ref_ts - INTERVAL '1 month' AND p.created_at <= r.ref_ts)
    ),
    author_totals AS (
        SELECT
            author_id,
            sum(views) AS total_views,
            sum(rating) AS total_rating
            -- count(*) AS posts_count -- лишнее поле для задачи
        FROM month_posts
        GROUP BY author_id
    ),
    author_tiles AS (
        SELECT
            t.*,
            ntile(2) OVER (ORDER BY t.total_views DESC, t.author_id) AS half
        FROM author_totals t
    ),
    best_posts AS (
    /*  при анализе EXPLAIN ANALYZE этот запрос выполняется медленнее.
        для маленького количества данных незаметно, но для большого - предположительно, заметно
        SELECT
            author_id, id AS post_id, title, rating, views
        FROM (
                 SELECT
                     mp.*,
                     row_number() OVER (
                         PARTITION BY mp.author_id
                         ORDER BY mp.rating DESC, mp.views DESC, mp.id
                         ) AS rn
                 FROM month_posts mp
             ) ranked
        WHERE rn = 1
     */
        -- Читается лучше, чем предыдущий запрос
        SELECT
            DISTINCT ON (author_id) author_id,
            id,
            title,
            rating,
            views
        FROM month_posts
        ORDER BY author_id, rating DESC, views DESC, id
    ),
    commenters AS (
        SELECT
            p.author_id,
            count(DISTINCT c.author_id) AS unique_commenters
        FROM posts p
            JOIN post_comments pc ON pc.post_id = p.id
            JOIN comments c ON c.id = pc.comment_id
        GROUP BY p.author_id
    )
SELECT
    a.id AS author_id,
    a.name,
    -- t.total_views,
    -- t.total_rating,
    -- t.posts_count,
    b.title AS best_post_title,
    b.rating AS best_post_rating,
    b.views AS best_post_views,
    coalesce(cm.unique_commenters, 0) AS unique_commenters
FROM author_tiles t
    JOIN authors a ON a.id = t.author_id
    JOIN best_posts b ON b.author_id = t.author_id
    LEFT JOIN commenters cm ON cm.author_id = t.author_id
WHERE t.half = 1
ORDER BY t.total_views DESC, a.id;