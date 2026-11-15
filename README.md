# 📚 Polyglot Library - Municipal Library Network

**Polyglot Persistence Capstone Project** - A modern multi-model public library system built with two specialized databases.

## 🎯 The Project in One Sentence
A multi-branch public library network (Constantine, El Khroub, Ain Smara):
- **PostgreSQL 16**: Transactional System of Record (ACID) for loans, patrons, inventory availability, financial fines, and strict security isolation.
- **MongoDB 7**: High-throughput Catalog Store (BASE) for read-intensive book discovery, embedded copies, user reviews, ratings, and analytics without table JOINs.

## 📁 Repository Structure
```
polyglot-library/
├── sql/
│   ├── 01_schema.sql        # 3NF tables, composite types, arrays, inheritance, views
│   ├── 02_plpgsql.sql       # Business functions, triggers, borrow_book procedure
│   ├── 03_security.sql      # 3 RBAC roles + Row-Level Security (RLS)
│   ├── 04_seed.sql          # 10 canonical reference books & baseline test data
│   └── 05_performance.sql   # 200,000 loans, 1,000 members, 10,000 books & index benchmarks
├── mongo/
│   ├── seed.js              # 20,002 rich catalog documents (batched insertMany)
│   └── queries.js           # 5 queries ($unwind, $group aggregation, $elemMatch, text search)
├── docs/
│   ├── rapport.md           # Comprehensive 7-chapter academic technical report
│   ├── slides.md            # 13-slide Marp defense presentation deck
│   └── rapport_plan.md      # Initial drafting outline
└── docker-compose.yml       # Standard containerized lab environment
```

## 🚀 Quickstart Guide (5 Minutes)

```bash
# 1. Start containers with a clean volume reset
docker compose down -v
docker compose up -d

# 2. Copy SQL scripts into PostgreSQL container
docker cp sql/01_schema.sql polyglot_postgres:/tmp/01_schema.sql
docker cp sql/02_plpgsql.sql polyglot_postgres:/tmp/02_plpgsql.sql
docker cp sql/03_security.sql polyglot_postgres:/tmp/03_security.sql
docker cp sql/04_seed.sql polyglot_postgres:/tmp/04_seed.sql
docker cp sql/05_performance.sql polyglot_postgres:/tmp/05_performance.sql

# 3. Execute baseline relational scripts
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/01_schema.sql"
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/02_plpgsql.sql"
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/03_security.sql"
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/04_seed.sql"

# Run full performance benchmark (200,000 loans, 10,000 books, 1,000 patrons):
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/05_performance.sql"
```

### MongoDB (Catalog & Analytics)
```bash
# 1. Copy MongoDB scripts into container
docker cp mongo/seed.js polyglot_mongo:/tmp/seed.js
docker cp mongo/queries.js polyglot_mongo:/tmp/queries.js

# 2. Seed MongoDB collection (20,002 documents in 1,000-document batches)
docker exec -it polyglot_mongo mongosh --file /tmp/seed.js

# 3. Execute the 5 analytical, embedded, and full-text queries
docker exec -it polyglot_mongo mongosh --file /tmp/queries.js
```

## 🔑 Verification 1: Concurrency & Lost Update Prevention

### Testing the Transaction-Safe `borrow_book` Stored Procedure
```sql
-- Patron 1 borrows copy 1 (located at branch 1) -> Success
CALL library.borrow_book(1, 1, 1, 14);

-- Verify copy availability status immediately toggles to false
SELECT copy_id, is_available FROM library.copy WHERE copy_id = 1; -- f

-- Concurrent checkout attempt by Patron 2 on the same copy -> Blocked
CALL library.borrow_book(2, 1, 1, 14);
-- ERROR: Copy 1 already borrowed (lost-update prevented)
-- CONTEXT: PL/pgSQL function borrow_book line 31 at RAISE

-- Direct database invariant (bypassing the procedure):
-- Prevents having two active loans on the same physical copy simultaneously:
INSERT INTO library.loan(member_id, copy_id, branch_id, borrowed_on, due_on)
VALUES (3, 1, 1, CURRENT_DATE, CURRENT_DATE + 14);
-- ERROR: duplicate key value violates unique constraint "uq_active_copy_loan"
-- DETAIL: Key (copy_id)=(1) already exists.
```

## 🔒 Verification 2: Security & Row-Level Security (RLS)

```sql
-- Test under restricted reader role
SET ROLE app_read;

-- 1. Patron isolation: Patron 1 only sees their own historical loans
SET app.member_id = '1';
SELECT count(*) FROM library.loan;
-- Result: 200 rows (exact partition for member 1 out of 200,000)

-- 2. Strict isolation test: Unset / empty session parameter leaks zero rows
SET app.member_id = '';
SELECT count(*) FROM library.loan;
-- Result: 0 rows (zero data leakage)

-- Reset session role
RESET ROLE;
```

## ⚡ Performance: Real Benchmarks (Before vs. After Indexing)

* **Dataset Scale:** 200,000 loans, 10,010 books, 1,000 patrons
* **Measured with `EXPLAIN (ANALYZE, BUFFERS)` in PostgreSQL 16:**

| Query | BEFORE Index Plan | AFTER Index Plan | BEFORE Time | AFTER Time | Performance Gain |
| :--- | :--- | :--- | :---: | :---: | :---: |
| **Q1: Patron Loans** (`member_id = 42`) | `Seq Scan` (1,471 blocks) | `Bitmap Index Scan` (`idx_loan_member_perf`) | **19.29 ms** | **0.46 ms** | **⚡ 41.5x faster** (-97.6% CPU time) |
| **Q2: Overdue Loans** (`due_on < CURRENT_DATE`) | `Bitmap Scan` (`uq_active_copy`) | `Bitmap Index Scan` (`idx_loan_overdue`) | **2.17 ms** | **1.54 ms** | **⚡ 29% faster** (only 7 blocks read) |
| **Q3: Tag Search** (`tags @> '{database}'`) | `Seq Scan on book` (327 blocks) | `Bitmap Index Scan` (`idx_book_tags_gin`) | **6.10 ms** | **2.59 ms** | **⚡ 2.35x faster** (only 4 index blocks) |

## 📄 Project Deliverables
* **Comprehensive Academic Report (7 Chapters):** [docs/rapport.md](file:///e:/BDA/polyglot-library/docs/rapport.md)
* **Defense Presentation Slide Deck (13 Marp Slides):** [docs/slides.md](file:///e:/BDA/polyglot-library/docs/slides.md)

## 👥 Authors & Academic Context
Capstone project completed for the **Polyglot Persistence / Advanced Database Systems** course (UEF11), Master Big Data Architecture, Constantine 2 University.
