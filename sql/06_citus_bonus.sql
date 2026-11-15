-- ============================================================
-- UEF11 Capstone Bonus : Citus Distributed Table Sharding
-- Architecture: Coordinator + 2 Workers (citusdata/citus:12.1)
-- Comparison: Single-Node (Un-sharded) vs. Distributed Sharding
-- ============================================================

CREATE EXTENSION IF NOT EXISTS citus;

CREATE SCHEMA IF NOT EXISTS library;
SET search_path TO library;

-- Check active worker cluster nodes
\echo '------------------------------------------------------------'
\echo 'ACTIVE CITUS WORKER NODES'
\echo '------------------------------------------------------------'
SELECT nodename, nodeport, isactive, nodecluster FROM pg_dist_node;

-- ============================================================
-- 1. SINGLE-NODE BASELINE TABLE (500,000 rows)
-- ============================================================
DROP TABLE IF EXISTS library.loan_single CASCADE;
CREATE TABLE library.loan_single (
  loan_id     BIGINT,
  member_id   INT NOT NULL,
  copy_id     INT NOT NULL,
  branch_id   INT NOT NULL,
  borrowed_on DATE NOT NULL,
  due_on      DATE NOT NULL,
  returned_on DATE,
  fine_amount NUMERIC(8,2) NOT NULL DEFAULT 0
);

\echo 'Populating single-node table with 500,000 loan rows...'
INSERT INTO library.loan_single (loan_id, member_id, copy_id, branch_id, borrowed_on, due_on, returned_on, fine_amount)
SELECT
  g,
  1 + (g % 1000),
  1 + (g % 20000),
  1 + (g % 3),
  DATE '2024-01-01' + ((g * 7) % 500),
  DATE '2024-01-15' + ((g * 7) % 500),
  CASE WHEN g % 10 = 0 THEN NULL ELSE DATE '2024-01-18' + ((g * 7) % 500) END,
  CASE WHEN g % 10 = 0 THEN 150.00 ELSE (g % 5) * 50.00 END
FROM generate_series(1, 500000) g;

ANALYZE library.loan_single;

\echo '------------------------------------------------------------'
\echo 'SINGLE-NODE PLAN: Analytical Aggregation (500,000 rows)'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT branch_id, COUNT(*) AS total_loans, ROUND(AVG(fine_amount), 2) AS avg_fine
FROM library.loan_single
GROUP BY branch_id
ORDER BY total_loans DESC;

-- ============================================================
-- 2. DISTRIBUTED CITUS SHARDED TABLE (500,000 rows)
-- ============================================================
DROP TABLE IF EXISTS library.loan_distributed CASCADE;
CREATE TABLE library.loan_distributed (
  loan_id     BIGINT,
  member_id   INT NOT NULL,
  copy_id     INT NOT NULL,
  branch_id   INT NOT NULL,
  borrowed_on DATE NOT NULL,
  due_on      DATE NOT NULL,
  returned_on DATE,
  fine_amount NUMERIC(8,2) NOT NULL DEFAULT 0
);

-- Shard across workers by member_id (co-location key for patron queries)
SELECT create_distributed_table('library.loan_distributed', 'member_id');

\echo 'Populating Citus distributed table with 500,000 loan rows...'
INSERT INTO library.loan_distributed (loan_id, member_id, copy_id, branch_id, borrowed_on, due_on, returned_on, fine_amount)
SELECT
  g,
  1 + (g % 1000),
  1 + (g % 20000),
  1 + (g % 3),
  DATE '2024-01-01' + ((g * 7) % 500),
  DATE '2024-01-15' + ((g * 7) % 500),
  CASE WHEN g % 10 = 0 THEN NULL ELSE DATE '2024-01-18' + ((g * 7) % 500) END,
  CASE WHEN g % 10 = 0 THEN 150.00 ELSE (g % 5) * 50.00 END
FROM generate_series(1, 500000) g;

ANALYZE library.loan_distributed;

\echo '------------------------------------------------------------'
\echo 'SHARD DISTRIBUTION ACROSS CITUS WORKERS'
\echo '------------------------------------------------------------'
SELECT
  table_name,
  shardid,
  shard_size,
  colocation_id
FROM citus_shards
WHERE table_name = 'library.loan_distributed'::regclass
ORDER BY shardid
LIMIT 8;

\echo '------------------------------------------------------------'
\echo 'DISTRIBUTED CITUS PLAN: Custom Scan Adaptive Across Workers'
\echo '------------------------------------------------------------'
EXPLAIN (ANALYZE, BUFFERS)
SELECT branch_id, COUNT(*) AS total_loans, ROUND(AVG(fine_amount), 2) AS avg_fine
FROM library.loan_distributed
GROUP BY branch_id
ORDER BY total_loans DESC;

