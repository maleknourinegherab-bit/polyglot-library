
SET search_path TO library;

-- ============================================================
-- Component C : Benchmarks de Performance & Indexation
-- ============================================================

-- 1. Generation de 10 000 livres pour solliciter reellement l'index GIN
INSERT INTO book(isbn, title, category_id, published_year, tags, metadata)
SELECT
  '978' || LPAD(g::text, 10, '0'),
  'Synthetic Book ' || g,
  1 + (g % 5),
  1980 + (g % 45),
  CASE (g % 5)
    WHEN 0 THEN ARRAY['database', 'sql', 'backend']
    WHEN 1 THEN ARRAY['fiction', 'novel', 'literature']
    WHEN 2 THEN ARRAY['science', 'physics', 'space']
    WHEN 3 THEN ARRAY['history', 'ancient', 'war']
    ELSE ARRAY['computer', 'algorithms', 'database']
  END,
  jsonb_build_object(
    'pages', 100 + (g % 900),
    'lang', CASE WHEN g % 2 = 0 THEN 'en' ELSE 'fr' END,
    'rating', ROUND((3.0 + (g % 20) * 0.1)::numeric, 1)
  )
FROM generate_series(1, 10000) g
ON CONFLICT (isbn) DO NOTHING;

-- Creation d'exemplaires correspondants pour alimenter les emprunts
INSERT INTO copy(book_id, branch_id, barcode, condition, is_available)
SELECT
  b.book_id,
  1 + (b.book_id % 3),
  'BC-' || LPAD(b.book_id::text, 7, '0'),
  'good',
  true
FROM book b
WHERE b.book_id > 3
ON CONFLICT (barcode) DO NOTHING;

-- 2. Insertion en volume de 200 000 emprunts dans loan
-- Desactivation temporaire du trigger pour eviter 200k updates de copies et le bloat de dead tuples
ALTER TABLE loan DISABLE TRIGGER trg_loan_insert;

INSERT INTO loan(member_id, copy_id, branch_id, borrowed_on, due_on, returned_on)
SELECT
  1 + (g % 3),                              -- Repartition sur les membres 1, 2, 3
  1 + (g % 10000),                          -- Repartition sur les 10 000 copies
  1 + (g % 3),                              -- Repartition sur les 3 branches
  DATE '2024-01-01' + ((g * 7) % 500),      -- Date d'emprunt
  DATE '2024-01-15' + ((g * 7) % 500),      -- Date d'echeance (+14 jours)
  CASE
    -- 5 000 emprunts actifs non retournes et en retard (due_on dans le passe)
    -- Une copie par emprunt actif pour respecter l'index unique uq_active_copy_loan
    WHEN g <= 5000 THEN NULL
    ELSE DATE '2024-01-16' + ((g * 7) % 500)
  END
FROM generate_series(1, 200000) g;

-- Reactivation du trigger metier
ALTER TABLE loan ENABLE TRIGGER trg_loan_insert;

-- Mise a jour des statistiques du planificateur
ANALYZE book;
ANALYZE copy;
ANALYZE loan;

-- ============================================================
-- MESURES AVANT INDEXATION (Seq Scans attendus)
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'BEFORE 1 : Emprunts d un membre (member_id = 2) - SANS INDEX'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE member_id = 2;

\echo '------------------------------------------------------------'
\echo 'BEFORE 2 : Emprunts en retard non retournes - SANS INDEX'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE returned_on IS NULL AND due_on < CURRENT_DATE;

\echo '------------------------------------------------------------'
\echo 'BEFORE 3 : Recherche par tag array - SANS INDEX GIN'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM book WHERE tags @> ARRAY['database'];

-- ============================================================
-- CREATION DES INDEX
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'CREATION DES INDEX B-TREE, PARTIEL ET GIN...'
\echo '------------------------------------------------------------'
-- B-tree standard sur cle etrangere loan(member_id)
CREATE INDEX IF NOT EXISTS idx_loan_member_perf ON loan(member_id);

-- B-tree partiel sur les emprunts actifs en retard
CREATE INDEX IF NOT EXISTS idx_loan_overdue ON loan(due_on) WHERE returned_on IS NULL;

-- GIN sur tableau tags
CREATE INDEX IF NOT EXISTS idx_book_tags_gin ON book USING GIN(tags);

-- GIN sur document JSONB metadata
CREATE INDEX IF NOT EXISTS idx_book_metadata_gin ON book USING GIN(metadata);

ANALYZE loan;
ANALYZE book;
REFRESH MATERIALIZED VIEW mv_popular_books;

-- ============================================================
-- MESURES APRES INDEXATION (Index / Bitmap Scans attendus)
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'AFTER 1 : Emprunts d un membre (member_id = 2) - AVEC B-TREE'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE member_id = 2;

\echo '------------------------------------------------------------'
\echo 'AFTER 2 : Emprunts en retard non retournes - AVEC INDEX PARTIEL'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE returned_on IS NULL AND due_on < CURRENT_DATE;

\echo '------------------------------------------------------------'
\echo 'AFTER 3 : Recherche par tag array - AVEC INDEX GIN'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM book WHERE tags @> ARRAY['database'];

-- ============================================================
-- MESURE DU COUT DE STOCKAGE (Trade-Off Table vs Index)
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'COMPARAISON DU COUT DE STOCKAGE TABLE VS INDEX'
\echo '------------------------------------------------------------'
SELECT
  relname AS object_name,
  CASE relkind
    WHEN 'r' THEN 'Table'
    WHEN 'i' THEN 'Index'
    WHEN 'm' THEN 'Materialized View'
  END AS object_type,
  pg_size_pretty(pg_relation_size(oid)) AS data_size,
  pg_size_pretty(pg_total_relation_size(oid)) AS total_size
FROM pg_class
WHERE relnamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'library')
  AND relname IN (
    'loan', 'idx_loan_member_perf', 'idx_loan_overdue', 'uq_active_copy_loan',
    'book', 'idx_book_tags_gin', 'idx_book_metadata_gin',
    'mv_popular_books', 'idx_mv_popular'
  )
ORDER BY pg_total_relation_size(oid) DESC;
