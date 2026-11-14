
SET search_path TO library;
-- Component C : generer volume
-- 200 000 loans : assez pour que Seq Scan coute des centaines de ms
INSERT INTO loan(member_id, copy_id, branch_id, borrowed_on, due_on, returned_on)
SELECT
  1 + (random()*2)::int,
  1 + (random()*4)::int,
  1 + (random()*2)::int,
  DATE '2024-01-01' + (random()*600)::int,
  DATE '2024-01-15' + (random()*600)::int,
  DATE '2024-01-20' + (random()*600)::int
FROM generate_series(1, 200000);
ANALYZE loan;

-- Q1 : loans d'un membre (avant index -> Seq Scan)
-- EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM loan WHERE member_id = 2;
-- Q2 : overdue (avant index)
-- EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM loan WHERE returned_on IS NULL AND due_on < CURRENT_DATE;
-- Q3 : recherche par tag (GIN)
-- EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM book WHERE tags @> ARRAY['database'];

-- Apres mesure BEFORE, creer les index :
CREATE INDEX IF NOT EXISTS idx_loan_member_perf ON loan(member_id);
CREATE INDEX IF NOT EXISTS idx_loan_overdue ON loan(due_on) WHERE returned_on IS NULL;
CREATE INDEX IF NOT EXISTS idx_book_tags_gin ON book USING GIN(tags);
CREATE INDEX IF NOT EXISTS idx_book_metadata_gin ON book USING GIN(metadata);
ANALYZE loan; ANALYZE book;
-- Re-mesurer les 3 requetes et remplir le tableau before/after dans le rapport.
REFRESH MATERIALIZED VIEW mv_popular_books;
