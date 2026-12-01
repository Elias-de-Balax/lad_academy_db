/*
Подзапрос. Напишите запрос, который выводит все посты, у которых число просмотров выше среднего по всем постам.
Подсказка: среднее посчитайте подзапросом в WHERE (views > (SELECT AVG(views) FROM posts)), а само среднее можно
округлить через ROUND.
*/

SELECT *
FROM posts
WHERE views > (SELECT ROUND(AVG(views), 2) FROM posts);

/*
CASE. Добавьте к выборке постов колонку с пометкой «новинка» / «обычный» / «популярный» по числу просмотров (например:
меньше 100 — «новинка», от 100 до 299 — «обычный», 300 и больше — «популярный»). Подсказка: используйте поисковую
форму CASE (без значения после CASE).
*/

SELECT
    title,
    content,
    views,
    CASE WHEN views < 100 THEN 'новинка'
         WHEN views BETWEEN 100 AND 299 THEN 'обычный'
         ELSE 'популярный' END AS mark
FROM posts;

/*
COALESCE. Выведите для каждого автора имя, email и название его «псевдонима» в соцсети. Если email отсутствует,
покажите «выслать на почту нельзя»; если имени нет — «аноним». Подсказка: CONCAT + COALESCE.
*/

SELECT
    COALESCE(name, 'аноним') AS name,
    COALESCE(email, 'выслать на почту нельзя') AS email,
    -- || - оператор конкатенации тут больше подходит, чем CONCAT, ибо с NULL будет NULL, а CONCAT выставит @
    COALESCE('@' || REPLACE(name, ' ', ''), 'Псевдоним не указан') AS nickname
FROM authors;

/*
Функции строк/дат. Выведите заголовок поста в верхнем регистре, длину заголовка и год публикации, отсортировав
результат по году (по убыванию). Подсказки: UPPER, LENGTH, EXTRACT(YEAR FROM …), ORDER BY.
*/

SELECT
    UPPER(title) AS title,
    LENGTH(title) AS len_title,
    EXTRACT(YEAR FROM created_at) AS post_year
FROM posts
ORDER BY post_year DESC;

/*
⭐ Звёздочка (коррелированный подзапрос). Для каждой категории выведите её название и заголовок поста с наибольшим
числом просмотров внутри этой категории. Подсказка: задайте алиасы (FROM posts p JOIN categories c ON
p.category_id = c.id) и используйте коррелированный подзапрос в WHERE вида WHERE p.views = (SELECT MAX(views)
FROM posts p2 WHERE p2.category_id = p.category_id). Помните: для коррелированного подзапроса явно указывайте, что
сравниваете посты p из внешнего запроса с постами p2 из подзапроса.
*/

SELECT
    c.name,
    p.title,
    p.views
FROM posts p
    JOIN categories c ON p.category_id = c.id
WHERE p.views = (
        SELECT MAX(views) FROM posts p2 WHERE p2.category_id = p.category_id
    );

-- Примечание:
-- Если у постов будет более 1 записи с максимальным числом просмотров в категории, то будет выведено несколько строк

/*
⭐⭐ Звёздочка (NULLIF/COALESCE, защита от деления на ноль). Для каждого автора выведите количество его постов и долю
опубликованных постов в процентах (только опубликованные от всех постов автора). У автора без постов количество равно
0 — значит, делить на него нельзя, и это нужно обработать через NULLIF. Подсказка: используйте LEFT JOIN authors → posts,
количество постов посчитайте как COUNT(p.id) (считаются только реальные посты, а не NULL-строки), а проценты — как
COALESCE(100.0 * COUNT(CASE WHEN p.is_published THEN 1 END) / NULLIF(COUNT(p.id), 0), 0). Так деление на ноль
превратится в NULL, а COALESCE подставит 0 для авторов без постов.
*/

SELECT
    a.name,
    COUNT(p.id) AS posts_count,
    COUNT(NULLIF(p.is_published, FALSE)) AS published_count,
    ROUND(
        COALESCE(
            100.0 * COUNT(NULLIF(p.is_published, FALSE)::INT) / NULLIF(COUNT(p.id), 0), 0
        ), 2
    ) AS published_percent
FROM authors a
    LEFT JOIN posts p ON a.id = p.author_id
WHERE a.name IS NOT NULL
GROUP BY a.name;
