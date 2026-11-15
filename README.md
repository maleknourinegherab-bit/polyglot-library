# 📚 Polyglot Library - Library Network

**Polyglot Persistence Capstone** - Un système de bibliothèque avec 2 bases de données.

## 🎯 Le projet en 1 phrase
Une bibliothèque avec plusieurs branches (Constantine, El Khroub, Ain Smara). 
- **PostgreSQL** : pour les emprunts, les membres, l'argent (il faut que ce soit juste à 100%)
- **MongoDB** : pour afficher les livres avec copies + avis (il faut que ce soit rapide)

## 📁 Structure
```
polyglot-library/
├── sql/
│   ├── 01_schema.sql        # Tables, types composites, array, héritage, views
│   ├── 02_plpgsql.sql       # Fonctions, triggers, procédure borrow_book
│   ├── 03_security.sql      # 3 rôles + RLS
│   ├── 04_seed.sql          # Données de test
│   └── 05_performance.sql   # 200 000 loans + index
├── mongo/
│   ├── seed.js              # 20 002 documents catalogue
│   └── queries.js           # 5 requêtes dont agrégation
├── docs/
│   ├── rapport.md           # Rapport technique complet (7 chapitres académiques)
│   ├── slides.md            # Présentation de soutenance Marp (13 slides)
│   └── rapport_plan.md      # Plan initial
└── docker-compose.yml
```

## 🚀 Comment lancer (5 min)

```bash
# 1. Lancer les conteneurs (reinitialisation propre)
docker compose down -v
docker compose up -d

# 2. Copier les scripts SQL dans le conteneur PostgreSQL
docker cp sql/01_schema.sql polyglot_postgres:/tmp/01_schema.sql
docker cp sql/02_plpgsql.sql polyglot_postgres:/tmp/02_plpgsql.sql
docker cp sql/03_security.sql polyglot_postgres:/tmp/03_security.sql
docker cp sql/04_seed.sql polyglot_postgres:/tmp/04_seed.sql
docker cp sql/05_performance.sql polyglot_postgres:/tmp/05_performance.sql

# 3. Executer les scripts dans PostgreSQL
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/01_schema.sql"
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/02_plpgsql.sql"
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/03_security.sql"
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/04_seed.sql"

# Pour executer le benchmark complet Before/After (200 000 prets + 10 000 livres) :
docker exec -it polyglot_postgres psql -U postgres -d library_db -c "\i /tmp/05_performance.sql"
```

### MongoDB (Catalogue & Requetes)
```bash
# 1. Copier les scripts dans le conteneur MongoDB
docker cp mongo/seed.js polyglot_mongo:/tmp/seed.js
docker cp mongo/queries.js polyglot_mongo:/tmp/queries.js

# 2. Peupler la base MongoDB (20 002 documents par lots de 1 000)
docker exec -it polyglot_mongo mongosh --file /tmp/seed.js

# 3. Executer les 5 requetes analytiques et textuelles
docker exec -it polyglot_mongo mongosh --file /tmp/queries.js
```

## 🔑 Verification 1 : Concurrence & Lost Update Impossible

### Test de la procedure transaction-safe `borrow_book`
```sql
-- Emprunt par l'adherent 1 de la copie 1 (branche 1) -> OK
CALL library.borrow_book(1, 1, 1, 14);

-- Verification de l'indisponibilite immediate
SELECT copy_id, is_available FROM library.copy WHERE copy_id = 1; -- is_available: false

-- Tentative d'emprunt concurrent par l'adherent 2 sur la meme copie -> Bloque
CALL library.borrow_book(2, 1, 1, 14);
-- ERROR: Copy 1 already borrowed (lost-update prevented)

-- Invariant direct en base de donnees (meme sans passer par la procedure)
-- Impossible d'avoir deux prets actifs simultanes pour la meme copie :
INSERT INTO library.loan(member_id, copy_id, branch_id, borrowed_on, due_on)
VALUES (3, 1, 1, CURRENT_DATE, CURRENT_DATE + 14);
-- ERROR: duplicate key value violates unique constraint "uq_active_copy_loan"
```

## 🔒 Verification 2 : Securite & Row-Level Security (RLS)

```sql
-- Test sous le role applicatif de lecture restreinte
SET ROLE app_read;

-- 1. Isolation par adherent : l'adherent 1 ne voit que ses propres emprunts
SET app.member_id = '1';
SELECT loan_id, member_id, copy_id FROM library.loan;
-- Resultat : Uniquement les prets associes a member_id = 1

-- 2. Verification de l'etancheite : aucune variable positionnee -> 0 ligne (aucun leak)
SET app.member_id = '';
SELECT count(*) FROM library.loan; -- Retourne 0

-- Reinitialisation de session
RESET ROLE;
```

## ⚡ Performance - Résultats Réels (Before vs. After Indexing)

* **Volume de test :** 200 000 emprunts, 10 010 livres, 1 000 adhérents
* **Résultats obtenus avec `EXPLAIN (ANALYZE, BUFFERS)` :**

| Requête | Plan AVANT | Plan APRÈS | Temps AVANT | Temps APRÈS | Gain |
| :--- | :--- | :--- | :---: | :---: | :---: |
| **Q1 : Prêts Adhérent** (`member_id = 42`) | `Seq Scan` (1 471 blocs) | `Bitmap Index Scan` (`idx_loan_member_perf`) | **19.29 ms** | **0.46 ms** | **⚡ 41.5x plus rapide** (-97.6%) |
| **Q2 : Prêts en Retard** (`due_on < CURRENT_DATE`) | `Bitmap Scan` (`uq_active_copy`) | `Bitmap Index Scan` (`idx_loan_overdue`) | **2.17 ms** | **1.54 ms** | **⚡ Gain de 29%** (7 blocs lus) |
| **Q3 : Recherche par Tag** (`tags @> '{database}'`) | `Seq Scan on book` (327 blocs) | `Bitmap Index Scan` (`idx_book_tags_gin`) | **6.10 ms** | **2.59 ms** | **⚡ 2.35x plus rapide** (4 blocs index) |

## 📄 Livrables du Projet
* **Rapport technique complet (7 chapitres) :** [docs/rapport.md](file:///e:/BDA/polyglot-library/docs/rapport.md)
* **Support de soutenance Marp (13 slides) :** [docs/slides.md](file:///e:/BDA/polyglot-library/docs/slides.md)

## 👥 Équipe
Projet réalisé dans le cadre du cours Polyglot Persistence / Databases.
