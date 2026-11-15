SET search_path TO library;

-- ============================================================
-- Component C : Performance & Indexing Benchmarks (Real Scale)
-- ============================================================

-- 1. Generate 1,000 library members for realistic patron distribution
INSERT INTO member(full_name, contact, address, membership_no, branch_id, status)
SELECT
  'Member ' || g,
  ROW('member.' || g || '@univ-constantine2.dz', '0550' || LPAD(g::text, 6, '0'))::contact_t,
  ROW('Street ' || (g % 100), CASE (g % 3) WHEN 0 THEN 'Constantine' WHEN 1 THEN 'El Khroub' ELSE 'Ain Smara' END, '250' || LPAD((g % 30)::text, 2, '0'))::address_t,
  'M-' || LPAD(g::text, 5, '0'),
  1 + (g % 3),
  'active'
FROM generate_series(6, 1000) g
ON CONFLICT (membership_no) DO NOTHING;

-- 2. Generate 10,000 books with realistic academic and literary titles
WITH prefixes AS (
  SELECT ARRAY[
    'Introduction to', 'Principles of', 'Advanced Concepts in', 'Foundations of', 'The Art of',
    'Treatise on', 'Fundamentals of', 'Handbook of', 'Critical History of', 'Modern Architectures of',
    'The Design of', 'Essays on', 'The Engineering of', 'The Science of', 'Applied Practice of'
  ] AS arr
),
topics AS (
  SELECT ARRAY[
    'Distributed Databases', 'Operating Systems', 'Algerian Literature', 'Quantum Physics', 'Ancient Civilizations',
    'Cloud Architecture', 'Machine Learning Systems', 'Data Engineering', 'Modern Philosophy', 'Algorithms & Complexity',
    'Computer Networks', 'Contemporary History', 'Nuclear Astrophysics', 'Microservices & DevOps', 'Advanced Software Engineering'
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
    WHEN 1 THEN ARRAY['novel', 'literature', 'fiction', 'classic']
    WHEN 2 THEN ARRAY['science', 'physics', 'research', 'astronomy']
    WHEN 3 THEN ARRAY['history', 'heritage', 'algeria', 'civilization']
    ELSE ARRAY['computer', 'algorithms', 'ai', 'database']
  END,
  jsonb_build_object(
    'pages', 120 + (g % 880),
    'lang', CASE WHEN g % 2 = 0 THEN 'en' ELSE 'fr' END,
    'publisher', CASE WHEN g % 3 = 0 THEN 'Dunod' WHEN g % 3 = 1 THEN 'O''Reilly' ELSE 'Seuil' END,
    'rating', ROUND((3.5 + (g % 15) * 0.1)::numeric, 1)
  )
FROM generate_series(11, 10010) g, prefixes p, topics t
ON CONFLICT (isbn) DO NOTHING;

-- Generate corresponding copies for loans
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

-- 3. Bulk insert 200,000 loan records distributed across all 1,000 members
-- Temporarily disable trigger to avoid 200k updates on table copy and dead-tuple bloat
ALTER TABLE loan DISABLE TRIGGER trg_loan_insert;

INSERT INTO loan(member_id, copy_id, branch_id, borrowed_on, due_on, returned_on)
SELECT
  1 + (g % 1000),                           -- Uniform distribution across 1,000 patrons (200 loans per member)
  1 + (g % 10000),                          -- Uniform distribution across 10,000 copies
  1 + (g % 3),                              -- Distributed across 3 branches
  DATE '2024-01-01' + ((g * 7) % 500),      -- Borrow date
  DATE '2024-01-15' + ((g * 7) % 500),      -- Due date (+14 days)
  CASE
    -- 5,000 active, overdue loans (due_on in the past)
    -- One distinct copy per active loan to strictly satisfy uq_active_copy_loan
    WHEN g <= 5000 THEN NULL
    ELSE DATE '2024-01-16' + ((g * 7) % 500)
  END
FROM generate_series(1, 200000) g;

-- Re-enable business logic trigger
ALTER TABLE loan ENABLE TRIGGER trg_loan_insert;

-- Update optimizer statistics
ANALYZE member;
ANALYZE book;
ANALYZE copy;
ANALYZE loan;

-- ============================================================
-- BENCHMARKS BEFORE INDEXING (Sequential Scans Expected)
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'BEFORE 1 : Loans of a member (member_id = 42) - WITHOUT B-TREE'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE member_id = 42;

\echo '------------------------------------------------------------'
\echo 'BEFORE 2 : Active overdue loans - WITHOUT PARTIAL INDEX'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE returned_on IS NULL AND due_on < CURRENT_DATE;

\echo '------------------------------------------------------------'
\echo 'BEFORE 3 : Search by array tag - WITHOUT GIN INDEX'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM book WHERE tags @> ARRAY['database'];

-- ============================================================
-- INDEX CREATION
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'CREATING B-TREE, PARTIAL, AND GIN INDEXES...'
\echo '------------------------------------------------------------'
-- Standard B-tree index on foreign key loan(member_id)
CREATE INDEX IF NOT EXISTS idx_loan_member_perf ON loan(member_id);

-- Partial B-tree index on active overdue loans only
CREATE INDEX IF NOT EXISTS idx_loan_overdue ON loan(due_on) WHERE returned_on IS NULL;

-- GIN index on text[] array tags
CREATE INDEX IF NOT EXISTS idx_book_tags_gin ON book USING GIN(tags);

-- GIN index on semi-structured JSONB metadata
CREATE INDEX IF NOT EXISTS idx_book_metadata_gin ON book USING GIN(metadata);

ANALYZE loan;
ANALYZE book;
REFRESH MATERIALIZED VIEW mv_popular_books;

-- ============================================================
-- BENCHMARKS AFTER INDEXING (Index / Bitmap Scans Expected)
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'AFTER 1 : Loans of a member (member_id = 42) - WITH B-TREE'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE member_id = 42;

\echo '------------------------------------------------------------'
\echo 'AFTER 2 : Active overdue loans - WITH PARTIAL INDEX'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM loan WHERE returned_on IS NULL AND due_on < CURRENT_DATE;

\echo '------------------------------------------------------------'
\echo 'AFTER 3 : Search by array tag - WITH GIN INDEX'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM book WHERE tags @> ARRAY['database'];

-- ============================================================
-- STORAGE COST MEASUREMENT (Table vs. Index Trade-Off)
-- ============================================================

\echo '------------------------------------------------------------'
\echo 'STORAGE FOOTPRINT COMPARISON: TABLE VS INDEXES'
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
