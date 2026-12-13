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
│   ├── 05_performance.sql   # 200,000 loans, 1,000 members, 10,000 books & index benchmarks
│   └── 06_citus_bonus.sql   # Optional Bonus: Citus distributed sharding benchmark (500k rows)
├── mongo/
│   ├── seed.js              # 20,004 rich catalog documents (batched insertMany)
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

# 2. Seed MongoDB collection (20,004 documents in 1,000-document batches)
docker exec -it polyglot_mongo mongosh --file /tmp/seed.js

# 3. Execute the 5 analytical, embedded, and full-text queries
docker exec -it polyglot_mongo mongosh --file /tmp/queries.js
```

### Polyglot Consistency & Error Handling
- PostgreSQL is authoritative for member identity, physical copies, availability, loans, due dates, and fines.
- MongoDB is a catalog enrichment layer keyed by ISBN. Missing MongoDB documents do not prevent PostgreSQL catalog browsing or borrowing.
- MongoDB embedded availability is descriptive only; it must never override PostgreSQL copy status.
- The current repository has no automatic PostgreSQL-to-MongoDB synchronization or CDC pipeline. Catalog changes are seeded or synchronized manually, so temporary inconsistency is possible.
- Database outages are surfaced as connection errors. Missing loan IDs and invalid procedure inputs are rejected by the existing routines where implemented; `return_book` currently silently updates zero rows when the loan ID does not exist.

### Optional Citus Distributed Cluster (Bonus Profile)
```bash
# 1. Start Citus Coordinator + 2 Workers + Manager
docker compose --profile citus up -d

# 2. Copy and execute the distributed sharding benchmark (500,000 rows)
docker cp sql/06_citus_bonus.sql citus_coordinator:/tmp/06_citus_bonus.sql
docker exec -it citus_coordinator psql -U postgres -d library_db -c "\i /tmp/06_citus_bonus.sql"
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
-- Current baseline result: 0 rows (no loans currently belong to member 1)

-- 2. Strict isolation test: Unset / empty session parameter leaks zero rows
SET app.member_id = '';
SELECT count(*) FROM library.loan;
-- Result: 0 rows (zero data leakage)

-- Reset session role
RESET ROLE;
```

## ⚡ Performance: Real Benchmarks (Before vs. After Indexing)

* **Dataset Scale:** 200,000 loans, 10,010 books, 1,000 patrons
* **Fresh non-persistent verification with `EXPLAIN (ANALYZE, BUFFERS)` in PostgreSQL 16**
  on temporary 200,000-loan / 10,000-book tables:

| Query | BEFORE Index Plan | AFTER Index Plan | BEFORE Time | AFTER Time | Performance Gain |
| :--- | :--- | :--- | :---: | :---: | :---: |
| **Q1: Patron Loans** (`member_id = 42`) | `Seq Scan` (1,662 local reads) | `Bitmap Index Scan` (`tmp_loan_member_idx`) | **14.063 ms** | **0.434 ms** | **32.4x faster** |
| **Q2: Overdue Loans** (`due_on < CURRENT_DATE`) | `Seq Scan` (1,662 local reads) | `Bitmap Index Scan` (`tmp_loan_overdue_idx`) | **16.337 ms** | **0.884 ms** | **18.5x faster** |
| **Q3: Tag Search** (`tags @> '{database}'`) | `Seq Scan on book` (112 local reads) | `Bitmap Index Scan` (`tmp_book_tags_idx`) | **4.342 ms** | **1.029 ms** | **4.2x faster** |

> The persistent `05_performance.sql` benchmark dataset and its four indexes are not installed in the current live database. This table is a fresh temporary-table verification; run `05_performance.sql` when persistent benchmark evidence is required.

## 🌟 Optional Bonus: Citus Distributed Table Sharding

The repository includes a **Citus Distributed Cluster** script and Compose profile (1 Coordinator + 2 Workers via `citusdata/citus:12.1`). The optional cluster is not currently running, and its 500,000-row benchmark has not been live-verified in this environment.

### Architectural Design:
* **Sharding Key:** `member_id` via `SELECT create_distributed_table('library.loan_distributed', 'member_id');`
  * *Reasoning:* Aligns with patron access patterns; co-locates all loans for any given patron within a single worker shard, enabling distributed joins and partition-routed queries without cross-worker network hops.
* **Shard Topology:** The Citus script requests a distributed table; the live shard count and balance are not currently verified.

### Scripted Benchmark (500,000 Rows Analytics — Live Verification Pending):
Query: `SELECT branch_id, COUNT(*) AS total_loans, ROUND(AVG(fine_amount), 2) AS avg_fine FROM ... GROUP BY branch_id ORDER BY total_loans DESC;`

| Dimension | Single-Node PostgreSQL (`loan_single`) | Citus Distributed Cluster (`loan_distributed`) |
| :--- | :--- | :--- |
| **Execution Plan** | `Parallel Seq Scan` (2 workers) $\to$ `Partial HashAggregate` $\to$ `Gather Merge` | `Custom Scan (Citus Adaptive)` (live plan pending) |
| **Execution Mechanics** | Local multi-core shared buffer scan | Pushed-down aggregation is scripted; worker transfer volume is not live-verified |
| **Cluster Topology** | 1 monolithic container (port 5432) | 1 Coordinator (port 5433) + 2 Worker nodes (internal 5432) |
| **Measured Time** | **Not live-verified** | **Not live-verified** |

## 📄 Project Deliverables & How to Run / View Them

* **Comprehensive Academic Report (8 Chapters):** [docs/rapport.md](file:///e:/BDA/polyglot-library/docs/rapport.md)
* **Defense Presentation Slide Deck (14 Marp Slides):** [docs/slides.md](file:///e:/BDA/polyglot-library/docs/slides.md)

### 🖥️ How to Run & Present the Slides (`docs/slides.md`)

The slide deck is built with **[Marp](https://marp.app/)** and can be rendered interactively or compiled into standalone presentation formats:

#### Option 1: Via Docker (Recommended — Zero NPM Installation)
Run the official Marp Docker image without needing local Node.js or npm packages:
```powershell
# Generate Standalone Interactive HTML
docker run --rm -v "${PWD}:/home/marp/app" marpteam/marp-cli docs/slides.md -o docs/slides.html

# Generate High-Resolution PDF
docker run --rm -v "${PWD}:/home/marp/app" marpteam/marp-cli docs/slides.md --pdf -o docs/slides.pdf
```
*Open `docs/slides.html` in your browser. Navigate with **Space** / **Arrow keys** and press **F** for full-screen presentation mode.*

#### Option 2: Via NPX / Node.js
If Node.js is installed locally:
```bash
# Compile to HTML
npx @marp-team/marp-cli docs/slides.md -o docs/slides.html

# Live local preview server with auto-reload (http://localhost:8080/slides.md)
npx @marp-team/marp-cli -s docs/ --preview
```

> **Troubleshooting (npm error `ECOMPROMISED` / `Lock compromised` on Windows):**  
> If npm halts with a cache lock error, run:
> ```powershell
> npm cache clean --force
> # If the lock persists:
> Remove-Item -Recurse -Force "$env:LOCALAPPDATA\npm-cache"
> ```
> Or simply use **Option 1 (Docker)** to bypass npm entirely.

#### Option 3: Inside the IDE (VS Code / Antigravity IDE)
1. Install the **Marp for VS Code** extension (`marp-team.marp-vscode`).
2. Open `docs/slides.md` and press `Ctrl + Shift + V` for live side-by-side rendering.
3. Click the **Marp icon** in the top-right toolbar to launch **Presenter Mode** or export directly to HTML/PDF.

---

### 📖 How to View & Export the Technical Report (`docs/rapport.md` & `docs/rapport.html`)

We provide a self-contained, high-resolution HTML report with vector Mermaid diagrams at [docs/rapport.html](file:///e:/BDA/polyglot-library/docs/rapport.html):

#### 1. Generate PDF via Browser (Recommended — 100% Vector Quality):
1. Open the interactive HTML report in your browser:
   ```powershell
   Start-Process "docs\rapport.html"
   ```
2. Click the blue **🖨️ Print / Save to PDF** button in the top navigation bar (or press `Ctrl + P`).
3. Set **Destination** to `Save as PDF`, check **Background graphics**, and click **Save** as `docs/rapport.pdf`!

#### 2. Headless PDF Export via Microsoft Edge / Chrome (One Command):
```powershell
& "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --headless --disable-gpu --print-to-pdf="docs\rapport.pdf" "file:///$((Get-Location).Path)\docs\rapport.html"
```

#### 3. Inside the IDE:
* Open [docs/rapport.md](file:///e:/BDA/polyglot-library/docs/rapport.md) and press `Ctrl + Shift + V` to view the formatted Markdown directly in your editor.
* With the **Markdown PDF** extension (`yzane.markdown-pdf`), right-click anywhere in `docs/rapport.md` and select **Markdown PDF: Export (pdf)**.

## 👥 Authors & Academic Context
Capstone project completed for the **Polyglot Persistence / Advanced Database Systems** course (UEF11), Master Big Data Architecture, Constantine 2 University.
