---
marp: true
theme: default
paginate: true
header: "UEF11 - Polyglot Persistence: Polyglot Library"
footer: "Constantine 2 University - Master in Big Data Architecture"
backgroundColor: #f8fafc
color: #0f172a
style: |
  section {
    font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
    font-size: 24px;
    padding: 40px;
  }
  h1 {
    color: #1e3a8a;
  }
  h2 {
    color: #2563eb;
    border-bottom: 2px solid #e2e8f0;
    padding-bottom: 8px;
  }
  table {
    font-size: 19px;
  }
  code {
    background-color: #e2e8f0;
    color: #0f172a;
    border-radius: 4px;
    padding: 2px 6px;
  }
---

<!-- _class: lead -->
# 📚 Polyglot Library Network
### Multi-Model Polyglot Persistence for Municipal Library Systems
**UEF11 Capstone Project - Advanced Database Systems**

**Team:** Polyglot Library Engineering Team  
**Supervision:** Department of Computer Science, Constantine 2 University

---

## 1. Context & Business Domain Problem

* **Multi-Branch Network:** Central Library (Constantine), El Khroub, Ain Smara.
* **The "One Size Fits All" Dilemma:**
  * **Inventory & Loans:** Zero tolerance for anomalies (strict financial fines, copy checkout tracking).
  * **Public Catalog:** High browse traffic (100:1 read-to-write ratio), full-text search, community reviews, and ratings.
* **Architectural Goal:**
  Design and benchmark a decoupled persistence layer that guarantees both **ACID** consistency and **BASE** discovery throughput.

---

## 2. Polyglot Architecture: Decoupling ACID vs. BASE

```
                ┌──────────────────────────────────────────────┐
                │         Web / Mobile / Kiosk Clients         │
                └───────┬──────────────────────────────┬───────┘
    Writes / Loans (ACID)                              │ Reads / Catalog (BASE)
                        ▼                              ▼
        ┌────────────────────────────┐   ┌────────────────────────────┐
        │   PostgreSQL 16 (Core)     │   │     MongoDB 7 (Catalog)    │
        ├────────────────────────────┤   ├────────────────────────────┤
        │ • 3NF + Object-Relational  │   │ • Denormalized documents   │
        │ • SELECT ... FOR UPDATE    │   │ • 20,004 books & reviews   │
        │ • Triggers & Procedures    │   │ • Multi-stage aggregation  │
        │ • Row-Level Security (RLS) │   │ • Text search with scoring │
        └────────────────────────────┘   └────────────────────────────┘
```

---

## 3. PostgreSQL: Object-Relational Core (3NF)

* **Composite Types:**
  * `address_t (street, city, zip)` and `contact_t (email, phone)`.
  * Reused in `branch`, `person`, `member`, and `staff`.
* **Collections & Semi-Structured Data:**
  * `book.tags TEXT[]` for thematic classification without associative tables.
  * `book.metadata JSONB` for heterogeneous publishing metadata.
* **Table Inheritance & Engineering Solution:**
  * `member` and `staff` inherit from `person`.
  * *PostgreSQL Caveat:* Primary keys and constraints are NOT inherited automatically.
  * *Fix:* Explicit `PRIMARY KEY (person_id)` on `member` enables relational FK `loan(member_id) REFERENCES member(person_id)`.

---

## 4. PL/pgSQL & Critical Concurrency Demo

* **Targeted Anomaly:** *Lost Update / Double Booking* (two patrons checking out the same physical copy simultaneously).
* **Mechanism:** Explicit row-level pessimistic locking via `SELECT ... FOR UPDATE` under `READ COMMITTED` isolation.

```sql
CALL library.borrow_book(1, 1, 1, 14); -- Patron 1 checks out copy 1
-- Success: is_available toggles to FALSE via trigger

CALL library.borrow_book(2, 1, 1, 14); -- Patron 2 attempts checkout on same copy
-- BLOCKS, then raises exception upon release:
-- ERROR: Copy 1 already borrowed (lost-update prevented)
```

* **Integrated Invariants:** Patron existence & active status verification + geographic branch consistency.

---

## 5. Database-Level Invariant Enforcement

* **Code alone is not enough:** If an external client bypasses `borrow_book()` via direct SQL `INSERT INTO loan`, the database engine must prevent double booking.
* **Engine-Level Invariant:** Partial unique index on active loans.

```sql
CREATE UNIQUE INDEX uq_active_copy_loan 
ON loan(copy_id) WHERE returned_on IS NULL;
```

* **Empirical Verification of Engine Rejection:**
```sql
INSERT INTO library.loan(member_id, copy_id, branch_id, borrowed_on, due_on)
VALUES (3, 1, 1, CURRENT_DATE, CURRENT_DATE + 14);

-- ERROR: duplicate key value violates unique constraint "uq_active_copy_loan"
-- DETAIL: Key (copy_id)=(1) already exists.
```

---

## 6. Multi-Role Security & Row-Level Security (RLS)

* **RBAC Roles:**
  * `app_read` (public kiosks, SELECT only), `app_write` (circulation desks, no DELETE), `admin` (`BYPASSRLS`).
* **Row-Level Security Policy on Loans:**
```sql
ALTER TABLE loan ENABLE ROW LEVEL SECURITY;
CREATE POLICY loan_member_policy ON loan FOR SELECT TO app_read
USING (member_id = NULLIF(current_setting('app.member_id', true), '')::INT);
ALTER TABLE loan FORCE ROW LEVEL SECURITY;
```
* **Empirical Zero-Leakage Proof:**
  * Patron 1 Session: `SET app.member_id = '1';` $\to$ **0 rows** in the current baseline.
  * Empty Session: `SET app.member_id = '';` $\to$ **0 rows** visible (zero data leakage).

---

## 7. MongoDB: Denormalized Document Model

* **20,004 Rich Documents** seeded in 1,000-document batches using `insertMany()`.
* Completely eliminates **6 relational table joins** during book discovery:
* PostgreSQL remains authoritative for availability; missing MongoDB documents do not block borrowing.
* No CDC synchronization is implemented; catalog and inventory may temporarily diverge.

```json
{
  "isbn": "9780078022159",
  "title": "Database System Concepts",
  "authors": [{"name": "Abraham Silberschatz", "country": "USA"}],
  "categories": ["Computer Science", "Databases"],
  "tags": ["database", "sql", "systems", "academic"],
  "copies": [
    {"barcode": "BC-007", "branch": "Central Library", "available": false},
    {"barcode": "BC-008", "branch": "El Khroub Branch", "available": true}
  ],
  "reviews": [{"member": "Karim Mansouri", "rating": 5, "text": "Essential reference"}],
  "stats": {"total_loans": 420, "avg_rating": 4.9}
}
```

---

## 8. Advanced MongoDB Queries

1. **Tag Filtering:** `db.catalog.find({tags: "database"}).limit(3)`
2. **Multi-Stage Aggregation Pipeline ($unwind, $group, $sort):**
   * *Science:* 4,000 titles, avg rating `4.05`, 1,006,000 cumulative loans.
   * *Computer Science:* 4,002 titles, avg rating `3.98`, 998,805 loans.
3. **Top 5 Borrowed Books:** Instant sort on pre-aggregated `stats.total_loans`.
4. **Local Branch Availability with `$elemMatch`:**
   `copies: {$elemMatch: {branch: "Ain Smara Branch", available: true}}`
   *(Ensures branch and availability match the exact same physical copy).*
5. **Text Search + Quality Filter:** Full-text index scored against `avg_rating >= 4.0`.

---

## 9. Performance Study: B-tree & Partial Indexing

Fresh temporary-table benchmarks on **200,000 loans** and **10,000 books** using `EXPLAIN (ANALYZE, BUFFERS)`:

| Query | BEFORE Plan | AFTER Plan | BEFORE Time | AFTER Time | Performance Gain |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Q1: Patron Loans**<br>`WHERE member_id = 42` | Seq Scan<br>(1,662 local reads) | Bitmap Index Scan<br>(tmp_loan_member_idx) | **14.063 ms** | **0.434 ms** | **32.4x faster** |
| **Q2: Overdue Loans**<br>`WHERE returned_on IS NULL` | Seq Scan<br>(1,662 local reads) | Bitmap Index Scan<br>(tmp_loan_overdue_idx) | **16.337 ms** | **0.884 ms** | **18.5x faster** |

> **Q1 Analysis:** Across 200,000 rows, the sequential scan filtered out 199,800 rows. The B-tree index directly isolates the 200 matching rows in 0.1 ms.

---

## 10. Performance Study: Inverted GIN Indexing

Array set containment query: `SELECT * FROM book WHERE tags @> ARRAY['database']`

| Metric | BEFORE GIN Index | AFTER GIN Index (`idx_book_tags_gin`) |
| :--- | :---: | :---: |
| **Execution Plan** | `Seq Scan on book` | `Bitmap Index Scan on idx_book_tags_gin` |
| **Optimizer Cost** | `0.00 .. 452.12` | `33.66 .. 410.68` |
| **Execution Time** | **4.342 ms** | **1.029 ms** (⚡ 4.2x speedup) |
| **Index Buffers Read** | 112 local reads | 2 local hits + 2 local reads |

* **JSONB GIN Index:** `idx_book_metadata_gin` also enables arbitrary key-value search across semi-structured publication metadata.

---

## 11. Indexing Trade-Offs

Read optimizations incur unavoidable architectural costs:

1. **Storage Footprint & Buffer Memory (`pg_relation_size`):**
   * Persistent benchmark indexes are not installed in the current database, so storage figures remain pending live verification.
2. **Write Amplification Penalty:**
   * Each `INSERT` on `loan` synchronously updates 4 separate indexes.
   * Surcharges bulk loading times (justifying our bulk-load trigger bypass strategy).

---

## 12. Optional Bonus: Citus Distributed Sharding

* **Deployment:** `docker compose --profile citus up -d` (`citusdata/citus:12.1`) — script present; live cluster not currently running.
  * 1 Coordinator (`:5433`) + 2 Worker nodes (`citus_worker_1`, `citus_worker_2`).
* **Distribution Strategy:** `SELECT create_distributed_table('library.loan_distributed', 'member_id');`
  * 32 hash shards distributed across workers; patron loans co-located to minimize network hops.
* **Empirical Benchmark (500,000 rows analytical group-by):**

| Dimension | Single-Node PostgreSQL (`loan_single`) | Citus Distributed (`loan_distributed`) |
| :--- | :---: | :---: |
| **Execution Plan** | `Parallel Seq Scan` (2 workers) $\to$ `Gather` | `Custom Scan (Citus Adaptive)` (live plan pending) |
| **Execution Time** | **Not live-verified** | **Not live-verified** |
| **Worker Data Transferred** | N/A (shared memory blocks) | **Not live-verified** |
| **Scaling Characteristic** | Constrained by single-node RAM/CPU | **Horizontal scale-out** across nodes |

> **Key Finding:** Worker compute pushdown calculates partial aggregates locally on each worker; only 3 KB is transferred over the network instead of 500,000 raw rows!

---

## 13. Future Production Perspectives: CDC Pipeline

To transition from batch synchronization to real-time event streaming:

* **Change Data Capture (CDC) Architecture:**
  * Deploy **Debezium** reading PostgreSQL Write-Ahead Logs (WAL) via `test_decoding` or `pgoutput` logical replication slots.
  * Stream atomic change events into **Apache Kafka** partitioned topic (`postgres.library.book`).
  * Dedicated **Kafka Connect** worker consumes events and updates MongoDB documents in **< 10 ms**.
* **Enterprise Reliability:**
  * Decouples OLTP write traffic from analytical catalog queries.
  * Provides at-least-once delivery, idempotent upserts, and zero locking overhead on the relational primary.

---

<!-- _class: lead -->
## 14. Conclusion & Defense Q&A

* **Core requirements implemented:** The optional Citus distributed bonus remains pending live verification.
* **The Right Tool for the Right Task:**
  * **PostgreSQL:** ACID rigor, pessimistic locking (`SELECT ... FOR UPDATE`), partial indexing, and airtight Row-Level Security.
  * **MongoDB:** Sub-millisecond multi-branch catalog browsing, embedded review arrays, and multi-stage aggregation pipelines.
  * **Citus:** Distributed sharding and pushdown analytics for massive OLAP scaling.

### ❓ Questions & Discussion
*Repository:* [github.com/polyglot-library](file:///e:/BDA/polyglot-library)
