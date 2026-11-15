---
marp: true
theme: default
paginate: true
header: "UEF11 - Persistance Polyglotte : Polyglot Library"
footer: "Université Constantine 2 - Master Big Data Architecture"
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
### Architecture de Persistance Polyglotte pour Réseau de Bibliothèques
**Projet Capstone UEF11 - Systèmes de Données Avancés**

**Équipe :** Polyglot Library  
**Supervision :** Département d'Informatique, Université Constantine 2

---

## 1. Contexte & Problématique Métier

* **Réseau multi-succursales :** Central Library (Constantine), El Khroub, Ain Smara.
* **Le dilemme du « One Size Fits All » :**
  * **Inventaire & Prêts :** Zéro tolérance aux incohérences (intégrité financière et physique stricte).
  * **Catalogue Public :** Trafic de consultation massif (ratio 100:1 par rapport aux écritures), recherche plein-texte, avis et notes d'usagers.
* **Objectif architectural :**
  Concevoir et benchmarker une solution découplée garantissant à la fois les garanties **ACID** et la réactivité **BASE**.

---

## 2. Architecture Polyglotte : ACID vs. BASE

```
                ┌──────────────────────────────────────────────┐
                │        Client / Web / Mobile App             │
                └───────┬──────────────────────────────┬───────┘
    Writes / Prets (ACID)                              │ Read Catalogue (BASE)
                        ▼                              ▼
        ┌────────────────────────────┐   ┌────────────────────────────┐
        │   PostgreSQL 16 (Core)     │   │     MongoDB 7 (Catalog)    │
        ├────────────────────────────┤   ├────────────────────────────┤
        │ • 3NF + Objet-Relationnel  │   │ • Documents dénormalisés   │
        │ • SELECT ... FOR UPDATE    │   │ • 20 002 livres et avis    │
        │ • Triggers & Procédures    │   │ • Pipeline d'agrégation    │
        │ • Row-Level Security (RLS) │   │ • Recherche texte scoree   │
        └────────────────────────────┘   └────────────────────────────┘
```

---

## 3. PostgreSQL : Modèle Objet-Relationnel (3NF)

* **Types Composites :**
  * `address_t (street, city, zip)` et `contact_t (email, phone)`.
  * Utilisés dans `branch`, `person`, `member` et `staff`.
* **Collections & Semi-structuré :**
  * `book.tags TEXT[]` pour le classement thématique sans table associative.
  * `book.metadata JSONB` pour les caractéristiques éditoriales.
* **Héritage de Tables & Solution d'Ingénierie :**
  * `member` et `staff` héritent de la table `person`.
  * *Attention PostgreSQL :* Clés primaires et contraintes non héritées automatiquement.
  * *Correction apportée :* `PRIMARY KEY (person_id)` explicite sur `member` pour autoriser la clé étrangère `loan(member_id) REFERENCES member(person_id)`.

---

## 4. Procédures PL/pgSQL & Démonstration Critique

* **Anomalie ciblée :** *Lost Update / Double Booking* (deux usagers empruntant le même exemplaire simultanément).
* **Mécanisme :** Verrouillage pessimiste de niveau ligne `SELECT ... FOR UPDATE` sous isolation `READ COMMITTED`.

```sql
CALL library.borrow_book(1, 1, 1, 14); -- Usager 1 emprunte l'exemplaire 1
-- Succes : is_available bascule a FALSE via trigger

CALL library.borrow_book(2, 1, 1, 14); -- Usager 2 tente d'emprunter la meme copie
-- BLOQUE puis leve l'exception :
-- ERROR: Copy 1 already borrowed (lost-update prevented)
```

* **Validations intégrées :** Adhérent existant et actif (`status = 'active'`) + concordance territoriale succursale/exemplaire.

---

## 5. Invariants au Niveau Moteur

* **Le code applicatif ne suffit pas :** Si une requête contourne la procédure via un `INSERT INTO loan` direct, la base doit rejeter l'anomalie.
* **L'invariant matériel :** Index partiel unique sur les prêts actifs.

```sql
CREATE UNIQUE INDEX uq_active_copy_loan 
ON loan(copy_id) WHERE returned_on IS NULL;
```

* **Preuve expérimentale de rejet moteur :**
```sql
INSERT INTO library.loan(member_id, copy_id, branch_id, borrowed_on, due_on)
VALUES (3, 1, 1, CURRENT_DATE, CURRENT_DATE + 14);

-- ERROR: duplicate key value violates unique constraint "uq_active_copy_loan"
-- DETAIL: Key (copy_id)=(1) already exists.
```

---

## 6. Sécurité Multi-Rôles & Row-Level Security (RLS)

* **Rôles Applicatifs :**
  * `app_read` (consultation usager), `app_write` (guichets, sans droit `DELETE`), `admin` (`BYPASSRLS`).
* **Politique d'isolation RLS sur les emprunts :**
```sql
ALTER TABLE loan ENABLE ROW LEVEL SECURITY;
CREATE POLICY loan_member_policy ON loan FOR SELECT TO app_read
USING (member_id = NULLIF(current_setting('app.member_id', true), '')::INT);
ALTER TABLE loan FORCE ROW LEVEL SECURITY;
```
* **Preuve d'étanchéité absolue (Zero-Leak) :**
  * Session usager 1 : `SET app.member_id = '1';` $\to$ **200 lignes** visibles.
  * Session vide : `SET app.member_id = '';` $\to$ **0 ligne** visible (aucun risque de fuite).

---

## 7. MongoDB : Modèle Document Dénormalisé

* **20 002 documents riches** générés par lots de 1 000 via `insertMany()`.
* Élimination complète de **6 jointures relationnelles** pour l'affichage fiche livre :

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

## 8. Requêtes Avancées MongoDB

1. **Recherche par Tag :** `db.catalog.find({tags: "database"}).limit(3)`
2. **Agrégation multi-étapes ($unwind, $group, $sort) :**
   * *Science :* 4 000 ouvrages, note moyenne `4.05`, 1 006 000 prêts cumulés.
   * *Computer Science :* 4 002 ouvrages, note moyenne `3.98`, 998 805 prêts.
3. **Top 5 Prêts :** Tri instantané sur `stats.total_loans` sans calcul dynamique.
4. **Disponibilité locale avec `$elemMatch` :**
   `copies: {$elemMatch: {branch: "Ain Smara Branch", available: true}}`
   *(Garantit que la branche et l'état disponible ciblent le même exemplaire).*
5. **Recherche Texte & Note :** Index full-text combiné à `avg_rating >= 4.0`.

---

## 9. Performance Expérimentale : B-tree & Index Partiel

Tests exécutés sur **200 000 emprunts** et **10 000 ouvrages** avec `EXPLAIN (ANALYZE, BUFFERS)` :

| Requête | Plan AVANT | Plan APRÈS | Temps AVANT | Temps APRÈS | Facteur de Gain |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Q1 : Prêts Adhérent**<br>`WHERE member_id = 42` | Seq Scan<br>(1 471 blocs) | Bitmap Index Scan<br>(idx_loan_member_perf) | **19.29 ms** | **0.46 ms** | **⚡ 41.5x plus rapide**<br>(-97.6% temps CPU) |
| **Q2 : Prêts en Retard**<br>`WHERE returned_on IS NULL` | Bitmap Scan<br>(uq_active_copy) | Bitmap Index Scan<br>(idx_loan_overdue) | **2.17 ms** | **1.54 ms** | **⚡ Gain de 29%**<br>(7 blocs mémoire) |

> **Analyse Q1 :** Sur 200 000 lignes, le scan séquentiel éliminait 199 800 lignes. L'index B-tree isole les 200 lignes en 0.1 ms.

---

## 10. Performance Expérimentale : Index Inversé GIN

Recherche par étiquettes sur tableau : `SELECT * FROM book WHERE tags @> ARRAY['database']`

| Métrique | AVANT Index GIN | APRÈS Index GIN (`idx_book_tags_gin`) |
| :--- | :---: | :---: |
| **Plan d'exécution** | `Seq Scan on book` | `Bitmap Index Scan on idx_book_tags_gin` |
| **Coût planificateur** | `0.00 .. 452.12` | `33.66 .. 410.68` |
| **Temps d'exécution** | **6.101 ms** | **2.592 ms** (⚡ Accélération 2.35x) |
| **Pages d'index lues** | Aucune (scan de 327 blocs) | **4 blocs seulement** |

* **Index GIN sur JSONB :** `idx_book_metadata_gin` permet également l'indexation arbitraire des paires clés/valeurs du document semi-structuré.

---

## 11. Analyse des Compromis (*Trade-Offs*)

L'optimisation des lectures engendre deux coûts incompressibles :

1. **Empreinte Mémoire & Stockage Disque (`pg_relation_size`) :**
   * Table `loan` brute : **11 MB** $\to$ Taille totale avec index : **19 MB**.
   * Les index représentent **42% du stockage total** (B-tree à lui seul : 1.35 MB).
2. **Pénalité d'Écriture (*Write Amplification*) :**
   * Chaque `INSERT` dans `loan` met à jour 4 index simultanément.
   * Risque de saturation en cas d'ingestion massive (d'où la désactivation temporaire du trigger lors du bulk loading initial).

---

## 12. Perspectives : CDC Kafka & Sharding Citus

Pour le passage à l'échelle industrielle :

* **Synchronisation Temps Réel sans Couplage (CDC) :**
  * Remplacement des scripts par **Debezium + Apache Kafka**.
  * Capture des modifications du journal WAL PostgreSQL $\to$ diffusion événementielle $\to$ mise à jour asynchrone des documents MongoDB en < 10 ms.
* **Mise à l'échelle horizontale (Citus Distributed DB) :**
  * Partitionnement de `loan` sur `member_id` via `create_distributed_table()`.
  * Routage distribué des requêtes adhérents sur un cluster multi-nœuds.

---

<!-- _class: lead -->
## 13. Conclusion

* **Mission accomplie :** 100% des exigences du Cahier des Charges UEF11 implémentées et validées.
* **Le bon outil pour la bonne tâche :**
  * **PostgreSQL :** Rigueur ACID, verrous fins, sécurité RLS étanche.
  * **MongoDB :** Rapidité du catalogue dénormalisé, agrégations et recherche plein-texte.

### ❓ Questions & Discussion
*Dépôt de code :* [github.com/polyglot-library](file:///e:/BDA/polyglot-library)
