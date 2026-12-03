/*
Спроектировать схему «блог» полностью (authors, posts, categories, tags, post_tags) в одной БД blog: правильные
первичные ключи, внешние ключи для связей 1:N и M:N, промежуточная таблица с составным первичным ключом. Записать все
CREATE TABLE в файл lesson5.sql.

*/

DROP TABLE IF EXISTS post_tags, posts, tags, categories, authors;

CREATE TABLE authors (
    id          SERIAL PRIMARY KEY,
    name        VARCHAR(100),
    email       VARCHAR(255),
    created_at  TIMESTAMP DEFAULT now()
);

CREATE TABLE categories (
    id     SERIAL PRIMARY KEY,
    name   VARCHAR(100),
    slug   VARCHAR(100)
);

CREATE TABLE tags (
    id    SERIAL PRIMARY KEY,
    name  VARCHAR(50)
);

CREATE TABLE posts (
    id           SERIAL PRIMARY KEY,
    title        VARCHAR(200),
    content      TEXT,
    author_id    INT REFERENCES authors (id),
    category_id  INT REFERENCES categories (id),
    views        INT DEFAULT 0,
    rating       NUMERIC(2, 1) DEFAULT 0,
    is_published BOOLEAN DEFAULT FALSE,
    created_at   TIMESTAMP DEFAULT now()
);

CREATE TABLE post_tags (
    post_id INT REFERENCES posts (id),
    tag_id  INT REFERENCES tags (id),
    PRIMARY KEY (post_id, tag_id)
);

/*
Добавить ограничения: NOT NULL на обязательные поля, UNIQUE на email, slug, name тегов; CHECK на неотрицательный views
и диапазон rating (0–5). Данные, нарушающие ограничения, должны не вставляться (проверьте на паре примеров).
*/

ALTER TABLE authors ALTER COLUMN name SET NOT NULL;
ALTER TABLE authors ALTER COLUMN email SET NOT NULL;
ALTER TABLE authors ALTER COLUMN created_at SET NOT NULL;
ALTER TABLE authors ADD CONSTRAINT authors_email_unique UNIQUE (email);

ALTER TABLE categories ALTER COLUMN slug SET NOT NULL;
ALTER TABLE categories ALTER COLUMN name SET NOT NULL;
ALTER TABLE categories ADD CONSTRAINT categories_name_unique UNIQUE (name);
ALTER TABLE categories ADD CONSTRAINT categories_slug_unique UNIQUE (slug);

ALTER TABLE tags ALTER COLUMN name SET NOT NULL;
ALTER TABLE tags ADD CONSTRAINT tags_name_unique UNIQUE (name);

ALTER TABLE posts ALTER COLUMN title SET NOT NULL;
ALTER TABLE posts ALTER COLUMN rating SET NOT NULL;
ALTER TABLE posts ALTER COLUMN views SET NOT NULL;
ALTER TABLE posts ALTER COLUMN is_published SET NOT NULL;
ALTER TABLE posts ALTER COLUMN created_at SET NOT NULL;
ALTER TABLE posts ALTER COLUMN author_id SET NOT NULL;
ALTER TABLE posts ADD CONSTRAINT posts_views_non_negative CHECK (views >= 0);
ALTER TABLE posts ADD CONSTRAINT posts_rating_range CHECK (rating BETWEEN 0 AND 5);

ALTER TABLE post_tags ALTER COLUMN post_id SET NOT NULL;
ALTER TABLE post_tags ALTER COLUMN tag_id SET NOT NULL;

/*
Задать осознанное ON DELETE для каждого внешнего ключа и письменно (комментарием в файле) объяснить выбор: почему для
автора — RESTRICT, для категории — SET NULL, для связей постов и тегов — CASCADE.
*/

-- ON DELETE RESTRICT: нельзя удалить автора, пока у него есть посты — иначе статьи потеряют смысл без владельца.
ALTER TABLE posts DROP CONSTRAINT IF EXISTS posts_author_id_fkey;
ALTER TABLE posts DROP CONSTRAINT IF EXISTS posts_category_id_fkey;
ALTER TABLE posts
    ADD CONSTRAINT posts_author_id_fkey
        FOREIGN KEY (author_id) REFERENCES authors(id) ON DELETE RESTRICT;
-- ON DELETE SET NULL: категорию можно удалить; посты остаются, просто без категории (NULL).
ALTER TABLE posts
    ADD CONSTRAINT posts_category_id_fkey
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL;
-- ON DELETE CASCADE: при удалении поста или тега связи удаляются автоматически.
ALTER TABLE post_tags DROP CONSTRAINT IF EXISTS post_tags_post_id_fkey;
ALTER TABLE post_tags DROP CONSTRAINT IF EXISTS post_tags_tag_id_fkey;
ALTER TABLE post_tags
    ADD CONSTRAINT post_tags_post_id_fkey
        FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
ALTER TABLE post_tags
    ADD CONSTRAINT post_tags_tag_id_fkey
        FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE;

/*
Создать индексы на все внешние ключи и на часто искомые колонки (title). Использовать CREATE INDEX; приложить пару
запросов с SELECT, которые эти индексы ускоряют.
*/

-- индексы по внешним ключам
CREATE INDEX idx_posts_author_id ON posts (author_id);
CREATE INDEX idx_posts_category_id ON posts (category_id);
CREATE INDEX idx_posts_title ON posts (title);
-- post_id уже покрыт составным PK (post_id, tag_id), отдельно индексируем tag_id
CREATE INDEX idx_post_tags_tag_id ON post_tags (tag_id);

-- поиск постов автора (idx_posts_author_id)
SELECT id, title
FROM posts
WHERE author_id = 1;

-- поиск по заголовку (idx_posts_title)
SELECT id, title, author_id
FROM posts
WHERE title = 'Hello World';

-- посты с конкретным тегом (idx_post_tags_tag_id + PK по post_id)
SELECT p.id, p.title
FROM posts p
    JOIN post_tags pt ON pt.post_id = p.id
WHERE pt.tag_id = 2;

/*
⭐ Звёздочка: возьмите нарушающий нормализацию пример (например, bad_posts с авторами и тегами в одной ячейке) и
приведите его к 3НФ. Покажите два варианта: исходную «плохую» таблицу и нормализованную. Письменно объясните, какие
именно нарушения (1НФ/2НФ/3НФ) были и как они исправлены. Отдельно приведите пример осознанной денормализации и
объясните, зачем она могла бы понадобиться.
*/

DROP TABLE IF EXISTS bad_posts, cool_posts;

CREATE TABLE bad_posts (
    id           INT,
    title        VARCHAR(200) NOT NULL,
    author_name  VARCHAR(100) NOT NULL,  -- имя автора внутри строки поста
    author_email VARCHAR(20) NOT NULL,   -- email автора внутри строки поста
    tags         VARCHAR(500) NOT NULL,  -- 'SQL, PostgreSQL' — несколько значений в одной ячейке
    PRIMARY KEY (id, tags)               -- составной ключ: id — только его часть
);

CREATE TABLE cool_posts (
    id         SERIAL PRIMARY KEY,
    title      VARCHAR(200) NOT NULL,
    author_id  INT NOT NULL REFERENCES authors (id),
    tags_count INT DEFAULT 0 -- пример денормализации
);

/*
 1НФ: убрал tags и создал отдельную таблицу tags и связующую таблицу post_tags, в которой post_id и tag_id ссылаются
      на таблицы posts и tags соответственно
 2НФ: PRIMARY KEY (id, tags) => PRIMARY KEY (id), title и author_... зависят только от id, а не от всего составного ключа
 3НФ: убрал author_name и author_email, создал отдельную таблицу authors, вместо author_... задал внешний ключ на authors
*/

/*
⭐⭐ Звёздочка: протестируйте разные ON DELETE на маленьких примерах. Создайте три копии одной пары таблиц с RESTRICT,
CASCADE, SET NULL, вставьте данные и удалите «родителя» в каждом случае. Запишите, что произошло с «зависимыми» строками
(ошибка / удаление / NULL) для каждого из трёх вариантов.
*/

DROP TABLE
    IF EXISTS
        posts_restrict,
        posts_cascade,
        posts_setnull,
        authors_restrict,
        authors_cascade,
        authors_setnull;

CREATE TABLE authors_restrict (id SERIAL PRIMARY KEY, name VARCHAR(100) NOT NULL);
CREATE TABLE posts_restrict (
    id        SERIAL PRIMARY KEY,
    title     VARCHAR(200) NOT NULL,
    author_id INT NOT NULL REFERENCES authors_restrict(id) ON DELETE RESTRICT
);

CREATE TABLE authors_cascade (id SERIAL PRIMARY KEY, name VARCHAR(100) NOT NULL);
CREATE TABLE posts_cascade (
    id        SERIAL PRIMARY KEY,
    title     VARCHAR(200) NOT NULL,
    author_id INT NOT NULL REFERENCES authors_cascade(id) ON DELETE CASCADE
);

CREATE TABLE authors_setnull (id SERIAL PRIMARY KEY, name VARCHAR(100) NOT NULL);
CREATE TABLE posts_setnull (
    id        SERIAL PRIMARY KEY,
    title     VARCHAR(200) NOT NULL,
    author_id INT REFERENCES authors_setnull(id) ON DELETE SET NULL
);

INSERT INTO authors_restrict (name) VALUES ('Анна');
INSERT INTO posts_restrict (title, author_id) VALUES ('Пост A', 1);

INSERT INTO authors_cascade (name) VALUES ('Анна');
INSERT INTO posts_cascade (title, author_id) VALUES ('Пост B', 1);

INSERT INTO authors_setnull (name) VALUES ('Анна');
INSERT INTO posts_setnull (title, author_id) VALUES ('Пост C', 1);

DO $$
DECLARE
    v_count INT;
BEGIN
    RAISE NOTICE '=== RESTRICT ===';
    BEGIN
        DELETE FROM authors_restrict WHERE id = 1;
    EXCEPTION
        WHEN foreign_key_violation THEN
            RAISE NOTICE 'RESTRICT: ошибка %, %', SQLSTATE, SQLERRM;
    END;
    SELECT count(author_id) INTO v_count FROM posts_restrict WHERE author_id = 1;
    RAISE NOTICE 'RESTRICT: зависимых строк: %, author_id = 1', v_count;

    RAISE NOTICE '=== CASCADE ===';
    DELETE FROM authors_cascade WHERE id = 1;
    SELECT count(author_id) INTO v_count FROM posts_cascade WHERE author_id = 1;
    RAISE NOTICE 'CASCADE: родитель удалён, зависимых строк: %, author_id = 1', v_count;

    RAISE NOTICE '=== SET NULL ===';
    DELETE FROM authors_setnull WHERE id = 1;
    SELECT count(author_id) INTO v_count FROM posts_setnull WHERE author_id = 1;
    RAISE NOTICE 'SET NULL: родитель удалён, зависимых строк: %, author_id = 1', v_count;
END $$;

/*
RESTRICT нельзя удалить автора, пока на него ссылаются посты. Если у автора нет постов, удаление разрешается.
CASCADE уместен там, где дочерняя строка не имеет смысла без родителя
SET NULL сохраняет сам пост, но разрывает связь с автором; author_id должен быть nullable, иначе будет ошибка NOT NULL.
*/