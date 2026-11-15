
SET search_path TO library;

-- ============================================================
-- Component C : Benchmarks de Performance & Indexation (Echelle Reelle)
-- ============================================================

-- 1. Generation de 1 000 adherents (members) pour une distribution realiste
INSERT INTO member(full_name, contact, address, membership_no, branch_id, status)
SELECT
  'Adherent ' || g,
  ROW('adherent.' || g || '@univ-constantine2.dz', '0550' || LPAD(g::text, 6, '0'))::contact_t,
  ROW('Rue ' || (g % 100), CASE (g % 3) WHEN 0 THEN 'Constantine' WHEN 1 THEN 'El Khroub' ELSE 'Ain Smara' END, '250' || LPAD((g % 30)::text, 2, '0'))::address_t,
  'M-' || LPAD(g::text, 5, '0'),
  1 + (g % 3),
  'active'
FROM generate_series(6, 1000) g
ON CONFLICT (membership_no) DO NOTHING;

-- 2. Generation de 10 000 livres aux titres academiques et litteraires realistes
WITH prefixes AS (
  SELECT ARRAY[
    'Introduction to', 'Principles of', 'Advanced Concepts in', 'Foundations of', 'The Art of',
    'Traite de', 'Les Fondements de', 'Manuel de', 'Histoire Critique de', 'Architectures Modernes de',
    'The Design of', 'Essai sur', 'The Engineering of', 'The Science of', 'Pratique de'
  ] AS arr
),
topics AS (
  SELECT ARRAY[
    'Distributed Databases', 'Operating Systems', 'Litterature Algerienne', 'Quantum Physics', 'Civilisations Antiques',
    'Cloud Architecture', 'Machine Learning Systems', 'Data Engineering', 'Philosophie Moderne', 'Algorithmes et Complexite',
    'Reseaux Informatiques', 'Histoire Contemporaine', 'Astrophysique Moderne', 'Microservices & DevOps', 'Genie Logiciel Avance'
  ] AS arr
)
INSERT INTO book(isbn, title, category_id, published_year, tags, metadata)
SELECT
  '978' || LPAD((2000000000 + g)::text, 10, '0'),
  (p.arr)[1 + (g % 15)] || ' ' || (t.arr)[1 + ((g / 15) % 15)] || ' (Vol. ' || (1 + (g % 5)) || ')',
  1 + (g % 5),
  1980 + (g % 45),
  CASE (g % 5)
    WHEN 0 THEN ARRAY['database', 'sql', 'systems', 'backend']
    WHEN 1 THEN ARRAY['roman', 'litterature', 'fiction', 'classique']
    WHEN 2 THEN ARRAY['science', 'physique', 'recherche', 'astronomie']
    WHEN 3 THEN ARRAY['histoire', 'patrimoine', 'algerie', 'civilisation']
    ELSE ARRAY['computer', 'algorithms', 'ai', 'database']
  END,
  jsonb_build_object(
    'pages', 120 + (g % 880),
    'lang', CASE WHEN g % 2 = 0 THEN 'fr' ELSE 'en' END,
    'editeur', CASE WHEN g % 3 = 0 THEN 'Dunod' WHEN g % 3 = 1 THEN 'O''Reilly' ELSE 'Seuil' END,
    'rating', ROUND((3.5 + (g % 15) * 0.1)::numeric, 1)
  )
FROM generate_series(11, 10010) g, prefixes p, topics t
ON CONFLICT (isbn) DO NOTHING;

-- Creation d'exemplaires correspondants pour alimenter les emprunts
INSERT INTO copy(book_id, branch_id, barcode, condition, is_available)
SELECT
  b.book_id,
  1 + (b.book_id % 3),
  'BC-PERF-' || LPAD(b.book_id::text, 7, '0'),
  'good',
  true
FROM book b
WHERE b.book_id > 10
ON CONFLICT (barcode) DO NOTHING;

-- 3. Insertion en volume de 200 000 emprunts distribues sur les 1 000 membres
-- Desactivation temporaire du trigger pour eviter 200k updates de copies et le bloat
ALTER TABLE loan DISABLE TRIGGER trg_loan_insert;

INSERT INTO loan(member_id, copy_id, branch_id, borrowed_on, due_on, returned_on)
SELECT
  1 + (g % 1000),                           -- Repartition uniforme sur 1 000 adherents (200 prets par membre)
  1 + (g % 10000),                          -- Repartition sur les 10 000 copies
  1 + (g % 3),                              -- Repartition sur les 3 branches
  DATE '2024-01-01' + ((g * 7) % 500),      -- Date d'emprunt
  DATE '2024-01-15' + ((g * 7) % 500),      -- Date d'echeance (+14 jours)
  CASE
    -- 5 000 emprunts actifs non retournes et en retard (due_on dans le passe)
    -- Une copie distincte par emprunt actif pour respecter l'index unique uq_active_copy_loan
    WHEN g <= 5000 THEN NULL
    ELSE DATE '2024-01-16' + ((g * 7) % 500)
  END
FROM generate_series(1, 200000) g;

-- Reactivation du trigger metier
ALTER TABLE loan ENABLE TRIGGER trg_loan_insert;

-- Mise a jour des statistiques du planificateur
ANALYZE member;
ANALYZE book;
ANALYZE copy;
ANALYZE loan;

-- ============================================================
-- MESURES AVANT INDEXATION (Seq Scans attendus)
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'BEFORE 1 : Emprunts d un adherent (member_id = 42) - SANS INDEX B-TREE'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE member_id = 42;

\echo '------------------------------------------------------------'
\echo 'BEFORE 2 : Emprunts en retard non retournes - SANS INDEX PARTIEL'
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
\echo 'AFTER 1 : Emprunts d un adherent (member_id = 42) - AVEC B-TREE'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE member_id = 42;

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
    'mv_popular_books', 'idx_mv_popular', 'member'
  )
ORDER BY pg_total_relation_size(oid) DESC;
