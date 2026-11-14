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
│   └── rapport_plan.md
└── docker-compose.yml
```

## 🚀 Comment lancer (5 min)

```bash
# 1. Lancer les bases
docker compose up -d

# 2. Copier les fichiers SQL dans le container
docker cp sql/01_schema.sql polyglot_postgres:/tmp/01_schema.sql
docker cp sql/02_plpgsql.sql polyglot_postgres:/tmp/02_plpgsql.sql
docker cp sql/03_security.sql polyglot_postgres:/tmp/03_security.sql
docker cp sql/04_seed.sql polyglot_postgres:/tmp/04_seed.sql
docker cp sql/05_performance.sql polyglot_postgres:/tmp/05_performance.sql

# 3. Entrer dans PostgreSQL
docker exec -it polyglot_postgres psql -U postgres -d library_db

# 4. Lancer dans psql
\i /tmp/01_schema.sql
\i /tmp/02_plpgsql.sql
\i /tmp/03_security.sql
\i /tmp/04_seed.sql
```

### MongoDB
```bash
docker cp mongo/seed.js polyglot_mongo:/tmp/seed.js
docker exec -it polyglot_mongo mongosh
load("/tmp/seed.js")
db.catalog.countDocuments() # -> 20002
```

## 🔑 La démo critique - Double emprunt impossible

```sql
CALL library.borrow_book(1, 1, 1, 14); -- OK
SELECT copy_id, is_available FROM library.copy WHERE copy_id = 1; -- f
CALL library.borrow_book(2, 1, 1, 14); -- ERROR: Copy 1 already borrowed (lost-update prevented)
```

**Anomalie évitée :** Lost Update / Double booking.
**Solution :** `SELECT ... FOR UPDATE` sur `copy` + trigger.

## ⚡ Performance - Résultats réels
- Volume : 200 000 loans générés avec `generate_series`
- Requête `loan WHERE member_id = 2` : **0.031 ms** avec index B-tree
- Index : B-tree sur `loan(member_id)`, index partiel overdue, GIN sur `book.tags` + `book.metadata`
- MongoDB : 20 002 documents catalogue

## 🔒 Sécurité
- Rôles : `app_read`, `app_write`, `admin` + `GRANT` / `REVOKE`
- Row-Level Security sur `loan` : un membre ne voit que ses propres emprunts

## 👥 Équipe
Projet réalisé dans le cadre du cours Polyglot Persistence / Databases.
