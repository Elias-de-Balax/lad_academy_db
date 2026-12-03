DROP TABLE IF EXISTS posts, categories, authors;

CREATE TABLE authors (
    id          SERIAL PRIMARY KEY,
    name        VARCHAR(100) NOT NULL,
    email       VARCHAR(255) UNIQUE,
    created_at  TIMESTAMP DEFAULT now()
);

CREATE TABLE categories (
    id     SERIAL PRIMARY KEY,
    title  VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE posts (
    id          SERIAL PRIMARY KEY,
    title       VARCHAR(200) NOT NULL,
    content     TEXT,
    author_id   INT NOT NULL REFERENCES authors(id),
    category_id INT REFERENCES categories(id),
    published   BOOLEAN DEFAULT FALSE,
    views       INT DEFAULT 0,
    created_at  TIMESTAMP DEFAULT now()
);