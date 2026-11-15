
-- ============================================================
-- Polyglot Persistence Capstone - Library Network
-- Component A : PostgreSQL Object-Relational Core
-- Domaine : Library Network (branches, members, books, loans)
-- ============================================================

DROP SCHEMA IF EXISTS library CASCADE;
CREATE SCHEMA library;
SET search_path TO library;

-- ---------- Composite type ----------
CREATE TYPE address_t AS (
  street TEXT,
  city   TEXT,
  zip    TEXT
);

CREATE TYPE contact_t AS (
  email TEXT,
  phone TEXT
);

-- ---------- Tables (3NF, >=6) ----------

CREATE TABLE branch (
  branch_id   SERIAL PRIMARY KEY,
  name        TEXT NOT NULL UNIQUE,
  address     address_t NOT NULL,
  phone       TEXT NOT NULL,
  opened_on   DATE NOT NULL DEFAULT CURRENT_DATE,
  CHECK (char_length(phone) >= 9)
);

CREATE TABLE category (
  category_id SERIAL PRIMARY KEY,
  name        TEXT NOT NULL UNIQUE,
  description TEXT
);

CREATE TABLE author (
  author_id  SERIAL PRIMARY KEY,
  full_name  TEXT NOT NULL,
  birth_year INT CHECK (birth_year BETWEEN 1500 AND 2026),
  country    TEXT
);

-- Table de base pour heritage : person
CREATE TABLE person (
  person_id  SERIAL PRIMARY KEY,
  full_name  TEXT NOT NULL,
  contact    contact_t NOT NULL,
  address    address_t,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE member (
  -- heritage : member herite de person
  membership_no TEXT NOT NULL UNIQUE,
  status        TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','suspended','closed')),
  joined_on     DATE NOT NULL DEFAULT CURRENT_DATE,
  branch_id     INT NOT NULL REFERENCES branch(branch_id),
  PRIMARY KEY (person_id)
) INHERITS (person);

CREATE TABLE staff (
  role        TEXT NOT NULL CHECK (role IN ('librarian','manager','assistant')),
  branch_id   INT NOT NULL REFERENCES branch(branch_id),
  hired_on    DATE NOT NULL DEFAULT CURRENT_DATE,
  salary      NUMERIC(10,2) CHECK (salary > 0),
  PRIMARY KEY (person_id)
) INHERITS (person);

CREATE TABLE book (
  book_id       SERIAL PRIMARY KEY,
  isbn          TEXT NOT NULL UNIQUE,
  title         TEXT NOT NULL,
  category_id   INT NOT NULL REFERENCES category(category_id),
  published_year INT CHECK (published_year BETWEEN 1500 AND 2026),
  tags          TEXT[] NOT NULL DEFAULT '{}', -- array / collection
  metadata      JSONB NOT NULL DEFAULT '{}'::jsonb, -- pour GIN
  CHECK (char_length(isbn) IN (10,13))
);

-- Table de liaison N-N book <-> author
CREATE TABLE book_author (
  book_id   INT NOT NULL REFERENCES book(book_id) ON DELETE CASCADE,
  author_id INT NOT NULL REFERENCES author(author_id) ON DELETE CASCADE,
  PRIMARY KEY (book_id, author_id)
);

CREATE TABLE copy (
  copy_id    SERIAL PRIMARY KEY,
  book_id    INT NOT NULL REFERENCES book(book_id),
  branch_id  INT NOT NULL REFERENCES branch(branch_id),
  barcode    TEXT NOT NULL UNIQUE,
  condition  TEXT NOT NULL DEFAULT 'good'
    CHECK (condition IN ('new','good','worn','damaged')),
  is_available BOOLEAN NOT NULL DEFAULT TRUE,
  UNIQUE (book_id, barcode)
);

CREATE TABLE loan (
  loan_id     SERIAL PRIMARY KEY,
  member_id   INT NOT NULL REFERENCES member(person_id),
  copy_id     INT NOT NULL REFERENCES copy(copy_id),
  branch_id   INT NOT NULL REFERENCES branch(branch_id),
  borrowed_on DATE NOT NULL DEFAULT CURRENT_DATE,
  due_on      DATE NOT NULL,
  returned_on DATE,
  fine_amount NUMERIC(8,2) NOT NULL DEFAULT 0 CHECK (fine_amount >= 0),
  CHECK (due_on > borrowed_on),
  CHECK (returned_on IS NULL OR returned_on >= borrowed_on),
  CHECK (member_id > 0)
);

-- Invariant de concurrence au niveau base de donnees :
-- Une copie ne peut avoir qu'un seul emprunt actif (non retourne) a la fois.
CREATE UNIQUE INDEX uq_active_copy_loan ON loan(copy_id) WHERE returned_on IS NULL;

-- Note : idx_loan_member est supprime d'ici pour permettre a 05_performance.sql
-- de mesurer legitimement un Seq Scan avant l'indexation B-tree.
CREATE INDEX idx_loan_copy ON loan(copy_id);
CREATE INDEX idx_copy_book ON copy(book_id);
CREATE INDEX idx_book_category ON book(category_id);

-- ---------- Views ----------
CREATE VIEW v_active_loans AS
SELECT l.loan_id, m.full_name AS member_name, b.title, br.name AS branch_name,
       l.borrowed_on, l.due_on,
       (l.due_on < CURRENT_DATE AND l.returned_on IS NULL) AS is_overdue
FROM loan l
JOIN member m ON m.person_id = l.member_id
JOIN copy c ON c.copy_id = l.copy_id
JOIN book b ON b.book_id = c.book_id
JOIN branch br ON br.branch_id = l.branch_id
WHERE l.returned_on IS NULL;

CREATE MATERIALIZED VIEW mv_popular_books AS
SELECT b.book_id, b.title, COUNT(l.loan_id) AS total_loans
FROM book b
JOIN copy c ON c.book_id = b.book_id
JOIN loan l ON l.copy_id = c.copy_id
GROUP BY b.book_id, b.title
ORDER BY total_loans DESC;

CREATE INDEX idx_mv_popular ON mv_popular_books(total_loans DESC);
