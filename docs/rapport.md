# Rapport Technique : Architecture Polyglotte d'un Réseau de Bibliothèques
**Projet Capstone UEF11 - Persistance Polyglotte & Systèmes de Données Avancés**

**Auteur :** Équipe Polyglot Library  
**Date :** Novembre 2026  
**Établissement :** Université Constantine 2 - Abdelhamid Mehri  
**Dépôt :** `polyglot-library`

---

## Table des Matières
1. [Introduction & Contexte Métier](#1-introduction--contexte-métier)
2. [Modélisation Conceptuelle & Domaine (Diagramme ER)](#2-modélisation-conceptuelle--domaine-diagramme-er)
3. [Noyau Objet-Relationnel PostgreSQL (Chapitre 3)](#3-noyau-objet-relationnel-postgresql-chapitre-3)
4. [Logique Procédurale & Contrôle de Concurrence](#4-logique-procédurale--contrôle-de-concurrence)
5. [Modèle de Sécurité Multi-Rôles & Row-Level Security (RLS)](#5-modèle-de-sécurité-multi-rôles--row-level-security-rls)
6. [Persistance Polyglotte & Justification NoSQL MongoDB](#6-persistance-polyglotte--justification-nosql-mongodb)
7. [Étude Expérimentale des Performances & Indexation](#7-étude-expérimentale-des-performances--indexation)
8. [Rétrospective Critique & Perspectives d'Ingénierie](#8-rétrospective-critique--perspectives-dingénierie)

---

## 1. Introduction & Contexte Métier

Dans les architectures logicielles contemporaines, le paradigme du stockage universel unique (« *One Size Fits All* ») a atteint ses limites opérationnelles. Les plateformes modernes doivent arbitrer entre des exigences antagonistes :
* **Une intégrité transactionnelle stricte (ACID)** pour la gestion des inventaires physiques, le respect des règles d'emprunt, la solvabilité et la traçabilité des pénalités financières.
* **Un débit de lecture massif et une latence ultra-faible (BASE)** pour la consultation publique du catalogue, la recherche plein-texte multicritère, l'agrégation de notes et les recommandations documentaires.

Le présent projet implémente une solution de **Persistance Polyglotte** (*Polyglot Persistence*) appliquée au cas concret d'un réseau intercommunal de bibliothèques publiques (composé de trois succursales pilotes : *Central Library Constantine*, *El Khroub Branch*, et *Ain Smara Branch*). 

L'architecture découple formellement deux moteurs spécialisés au sein d'un environnement virtualisé Docker :
1. **PostgreSQL 16 (Système de Référence / Record Core)** : Garant de la vérité transactionnelle, structuré en 3NF et enrichi de fonctionnalités objet-relationnelles (types composites, héritage de tables, types tableaux, JSONB, triggers, procédures stockées transactionnelles et sécurité fine RLS).
2. **MongoDB 7 (Magasin Documentaire / Read Store)** : Optimisé pour les patterns d'accès du catalogue public, éliminant les jointures relationnelles coûteuses par dénormalisation et encapsulation des métadonnées, des exemplaires et des avis lecteurs.

---

## 2. Modélisation Conceptuelle & Domaine (Diagramme ER)

Le domaine modélise la vie courante d'un réseau de lecture publique : catalogage des ouvrages, gestion des exemplaires physiques rattachés aux succursales, adhérents, personnel et cycle de vie complet des emprunts avec pénalités de retard.

```mermaid
erDiagram
    BRANCH ||--o{ COPY : "abrite"
    BRANCH ||--o{ MEMBER : "inscrit"
    BRANCH ||--o{ STAFF : "emploie"
    BRANCH ||--o{ LOAN : "localise"

    CATEGORY ||--o{ BOOK : "classifie"
    
    BOOK ||--|{ BOOK_AUTHOR : "est ecrit par"
    AUTHOR ||--|{ BOOK_AUTHOR : "redige"
    
    BOOK ||--o{ COPY : "possede des exemplaires"

    PERSON ||--|| MEMBER : "specialise (heritage)"
    PERSON ||--|| STAFF : "specialise (heritage)"

    MEMBER ||--o{ LOAN : "souscrit"
    COPY ||--o{ LOAN : "fait l'objet de"

    PERSON {
        int person_id PK
        string full_name
        contact_t contact
        address_t address
        timestamptz created_at
    }

    MEMBER {
        int person_id PK, FK
        string membership_no UK
        string status
        date joined_on
        int branch_id FK
    }

    STAFF {
        int person_id PK, FK
        string role
        numeric salary
        date hired_on
        int branch_id FK
    }

    BRANCH {
        int branch_id PK
        string name UK
        address_t address
        string phone
        date opened_on
    }

    BOOK {
        int book_id PK
        string isbn UK
        string title
        int category_id FK
        int published_year
        text_array tags
        jsonb metadata
    }

    COPY {
        int copy_id PK
        int book_id FK
        int branch_id FK
        string barcode UK
        string condition
        boolean is_available
    }

    LOAN {
        int loan_id PK
        int member_id FK
        int copy_id FK
        int branch_id FK
        date borrowed_on
        date due_on
        date returned_on
        numeric fine_amount
    }
```

### Justification de la Forme Normale (3NF)
Le schéma relationnel est rigoureusement normalisé en 3NF :
* **1NF** : Chaque cellule contient des valeurs scalaires atomiques (les attributs structurés `address_t` et `contact_t` constituent des types composites SQL conformes à l'extension objet-relationnelle).
* **2NF** : Aucune dépendance partielle ; dans la table de liaison `book_author`, la clé est composite `(book_id, author_id)` et ne dépend d'aucun attribut satellite.
* **3NF** : Absence totale de dépendance transitive. Par exemple, l'adresse d'un adhérent ou d'une succursale n'est pas modélisée par une clé externe vers une table de villes dénormalisée redondante ; l'état `is_available` est maintenu directement sur l'exemplaire (`copy`) et synchronisé par triggers atomiques.

---

## 3. Noyau Objet-Relationnel PostgreSQL (Chapitre 3)

### 3.1. Types Composites (`Composite Types`)
Dans un contexte municipal ou universitaire, les adresses postales et les coordonnées de contact présentent une structure invariante à travers plusieurs entités distinctes (`branch`, `person`, `member`, `staff`). Plutôt que de multiplier les colonnes scalaires orphelines (`street_1`, `city_1`, `zip_1`, `email_1`, etc.), le schéma déclare deux types composites distincts :

```sql
CREATE TYPE address_t AS (
  street TEXT,
  city   TEXT,
  zip    TEXT
);

CREATE TYPE contact_t AS (
  email TEXT,
  phone TEXT
);
```

**Bénéfice architectural :** Garantit la cohésion spatiale et de communication, tout en permettant la réutilisation et l'accès direct aux sous-attributs via la notation pointée (ex. `(m.address).city`).

### 3.2. Types Collections & Semi-Structurés (`ARRAY` et `JSONB`)
L'entité `book` tire profit des capacités objet-relationnelles avancées :
* `tags TEXT[] NOT NULL DEFAULT '{}'` : Tableau d'étiquettes sémantiques (`novel`, `algerian`, `database`, `systems`). L'utilisation du type natif array évite la création d'une table de jointure ternaire `tag` / `book_tag` tout en autorisant l'interrogation par inclusion d'ensembles (`tags @> ARRAY['database']`).
* `metadata JSONB NOT NULL DEFAULT '{}'::jsonb` : Stockage binaire de métadonnées bibliographiques hétérogènes (nombre de pages, langue d'édition, maison d'édition, avis de révision) permettant une indexation fine par décomposition lexicale.

### 3.3. Héritage de Tables & Traitement des Limitations PostgreSQL
Le schéma implémente l'héritage objet :
```sql
CREATE TABLE person ( ... );
CREATE TABLE member ( ... ) INHERITS (person);
CREATE TABLE staff ( ... ) INHERITS (person);
```

#### Limitation Critique Identifiée :
Sous PostgreSQL, **les contraintes d'intégrité (`PRIMARY KEY`, `UNIQUE`, `FOREIGN KEY`) ne sont pas héritées automatiquement de la table parente aux tables enfants**. Si l'on omet de redéfinir la clé primaire sur la table enfant :
1. `member.person_id` n'est pas une clé primaire sur `member`, interdisant l'établissement d'une clé étrangère stricte depuis `loan(member_id) REFERENCES member(person_id)`.
2. L'unicité globale n'est pas assurée nativement entre la table parente et les enfants.

#### Solution d'Ingénierie Appliquée :
Nous avons explicitement déclaré `PRIMARY KEY (person_id)` sur les tables filles `member` et `staff` dans [`sql/01_schema.sql`](file:///e:/BDA/polyglot-library/sql/01_schema.sql) :
```sql
CREATE TABLE member (
  membership_no TEXT NOT NULL UNIQUE,
  status        TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','closed')),
  joined_on     DATE NOT NULL DEFAULT CURRENT_DATE,
  branch_id     INT NOT NULL REFERENCES branch(branch_id),
  PRIMARY KEY (person_id)
) INHERITS (person);
```
Cette correction rend possible l'application d'une contrainte référentielle matérielle stricte au niveau moteur :
```sql
ALTER TABLE loan ADD CONSTRAINT fk_loan_member FOREIGN KEY (member_id) REFERENCES member(person_id);
```

---

## 4. Logique Procédurale & Contrôle de Concurrence

### 4.1. Fonctions & Triggers Métier
Deux fonctions scalaires et deux triggers automatisent le cycle de vie documentaire :
* `calc_fine(p_due DATE, p_returned DATE)` : Fonction pure (`IMMUTABLE`) appliquant une pénalité financière de 50 DA par jour de dépassement, plafonnée à 2 000 DA.
* `available_copies(p_book INT, p_branch INT)` : Fonction `STABLE` calculant l'inventaire immédiat en rayon par succursale.
* `trg_loan_insert` (`AFTER INSERT ON loan`) : Bascule immédiatement l'exemplaire emprunté à `is_available = FALSE`.
* `trg_loan_return` (`BEFORE UPDATE ON loan`) : Intercepte la saisie de `returned_on`, liquide l'amende due via `calc_fine` et restitue l'exemplaire (`is_available = TRUE`).

### 4.2. Concurrence Critique : Prévention de l'Anomalie Lost Update / Double Booking
Le risque majeur dans un système de bibliothèque multi-succursales est le **Double Booking (Lost Update)** : deux usagers ou deux guichets tentant d'enregistrer simultanément le prêt du même exemplaire physique (`copy_id`).

#### Modèle de Concurrence Retenu :
PostgreSQL exécute par défaut sous le niveau d'isolation **READ COMMITTED**. Si deux transactions concurrently exécutent un `SELECT is_available` suivi d'un `INSERT INTO loan`, elles peuvent toutes deux lire `is_available = true` avant que l'autre n'ait validé, provoquant un double emprunt concurrent.

Pour éradiquer cette anomalie, la procédure `borrow_book()` applique un **verrouillage pessimiste explicite de niveau ligne** via `SELECT ... FOR UPDATE` :

```sql
CREATE OR REPLACE PROCEDURE library.borrow_book(
  p_member INT, p_copy INT, p_branch INT, p_days INT DEFAULT 14)
LANGUAGE plpgsql SET search_path = library AS $$
DECLARE
  v_avail BOOLEAN;
  v_member_status TEXT;
  v_copy_branch INT;
BEGIN
  -- 1. Validation de l'adherent (existence et statut actif)
  SELECT status INTO v_member_status FROM member WHERE person_id = p_member;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member % does not exist', p_member;
  END IF;
  IF v_member_status <> 'active' THEN
    RAISE EXCEPTION 'Member % is not active (status: %)', p_member, v_member_status;
  END IF;

  -- 2. Verrouillage exclusif pessimiste de l'exemplaire cible
  SELECT is_available, branch_id INTO v_avail, v_copy_branch
  FROM copy WHERE copy_id = p_copy FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Copy % not found', p_copy;
  END IF;

  -- 3. Coherence territoriale (l'exemplaire doit appartenir a la branche de pret)
  IF v_copy_branch <> p_branch THEN
    RAISE EXCEPTION 'Copy % belongs to branch %, not requested branch %', p_copy, v_copy_branch, p_branch;
  END IF;

  -- 4. Verification atomique de disponibilite
  IF NOT v_avail THEN
    RAISE EXCEPTION 'Copy % already borrowed (lost-update prevented)', p_copy;
  END IF;

  -- 5. Enregistrement transactionnel
  INSERT INTO loan(member_id, copy_id, branch_id, borrowed_on, due_on)
  VALUES (p_member, p_copy, p_branch, CURRENT_DATE, CURRENT_DATE + p_days);
END $$;
```

#### Déroulement Temporel de la Concurrence :

```mermaid
sequenceDiagram
    autonumber
    actor UsagerA as Guichet 1 (Adhérent 1)
    participant PG as PostgreSQL Engine
    actor UsagerB as Guichet 2 (Adhérent 2)

    UsagerA->>PG: CALL borrow_book(1, 1, 1, 14)
    Note over PG: SELECT ... FOR UPDATE sur copy_id=1
    PG-->>UsagerA: Verrou exclusif X-Lock accordé à Guichet 1

    UsagerB->>PG: CALL borrow_book(2, 1, 1, 14)
    Note over PG: Guichet 2 tente SELECT ... FOR UPDATE sur copy_id=1
    Note over PG: Guichet 2 BLOQUÉ (attente libération du verrou)

    Note over PG: Guichet 1 insère dans loan<br/>Trigger met is_available = FALSE
    UsagerA->>PG: Fin de procédure (COMMIT implicite)
    PG-->>UsagerA: Prêt validé avec succès

    Note over PG: Verrou relâché -> Guichet 2 débloqué
    Note over PG: Guichet 2 réévalue la ligne : lit is_available = FALSE
    PG-->>UsagerB: ERROR: Copy 1 already borrowed (lost-update prevented)
```

### 4.3. Double Sécurité : L'Invariant Matériel au Niveau Moteur
Si un développeur ou un script tiers contourne la procédure en effectuant un `INSERT INTO loan` direct, le système d'information ne doit pas dépendre uniquement du code applicatif. Nous avons donc créé un **index unique partiel** :

```sql
CREATE UNIQUE INDEX uq_active_copy_loan ON loan(copy_id) WHERE returned_on IS NULL;
```
**Preuve expérimentale de blocage au moteur :**
```sql
INSERT INTO library.loan(member_id, copy_id, branch_id, borrowed_on, due_on)
VALUES (3, 1, 1, CURRENT_DATE, CURRENT_DATE + 14);
-- ERROR: duplicate key value violates unique constraint "uq_active_copy_loan"
-- DETAIL: Key (copy_id)=(1) already exists.
```

---

## 5. Modèle de Sécurité Multi-Rôles & Row-Level Security (RLS)

### 5.1. Rôles Applicatifs & Principe du Moindre Privilège
Le schéma [`sql/03_security.sql`](file:///e:/BDA/polyglot-library/sql/03_security.sql) implémente trois rôles strictement étanches :
1. `app_read` : Comptes usagers et bornes publiques d'affichage. Accès `SELECT` exclusif.
2. `app_write` : Services guichets et applications de prêt. Privilèges `SELECT`, `INSERT`, `UPDATE` avec révocation explicite du droit de destruction : `REVOKE DELETE ON loan FROM app_write;`.
3. `admin` : Administration centrale, maintenance et audits. Droit `BYPASSRLS`.

### 5.2. Isolation Cloisonnée par Row-Level Security (RLS)
Pour se conformer aux réglementations de protection de la vie privée (RGPD), un adhérent ne doit sous aucun prétexte consulter l'historique d'emprunt d'un autre usager.

```sql
ALTER TABLE loan ENABLE ROW LEVEL SECURITY;

CREATE POLICY loan_member_policy ON loan FOR SELECT TO app_read
USING (member_id = NULLIF(current_setting('app.member_id', true), '')::INT);

CREATE POLICY loan_write_all ON loan FOR ALL TO app_write
USING (true) WITH CHECK (true);

ALTER TABLE loan FORCE ROW LEVEL SECURITY;
ALTER ROLE admin BYPASSRLS;
```

#### Colmatage de la Vulnérabilité de Sécurité :
Dans la version initiale, la clause `OR current_setting('app.member_id', true) = ''` permettait à toute session sans paramètre configuré de contourner la politique et d'exposer l'intégralité des 200 000 lignes.  
En supprimant cette clause et en appliquant `NULLIF(...)`, toute session non initialisée évalue la condition `member_id = NULL` (faux en logique ternaire SQL), renvoyant strictement **0 ligne**.

#### Preuve d'Étanchéité Expérimentale :
```sql
SET ROLE app_read;
SET app.member_id = '1';
SELECT count(*) FROM library.loan;
-- Résultat : 200 lignes (uniquement les emprunts de l'adhérent 1)

SET app.member_id = '';
SELECT count(*) FROM library.loan;
-- Résultat : 0 ligne (étanchéité absolue, aucune fuite de données)
```

---

## 6. Persistance Polyglotte & Justification NoSQL MongoDB

### 6.1. Analyse des Patterns d'Accès du Catalogue Public
Dans une bibliothèque contemporaine, le rapport de trafic entre la consultation du catalogue et l'écriture d'un prêt est de l'ordre de **100:1**. Les usagers parcourent des fiches de livres, visualisent instantanément les succursales possédant des copies disponibles, consultent les critiques de pairs et recherchent par mots-clés thématiques.

### 6.2. Comparaison Architecturale : Pourquoi MongoDB ?

| Critère | PostgreSQL (Relationnel 3NF) | MongoDB (Document Dénormalisé) |
| :--- | :--- | :--- |
| **Complexité de lecture** | Nécessite la jointure de **6 tables** (`book`, `category`, `book_author`, `author`, `copy`, `branch`). | **1 seule lecture directe par clé** (`isbn` ou `_id`). |
| **Coût mémoire / CPU** | Reconstitution relationnelle dynamique par jointures répétées (`Hash Join` / `Nested Loop`). | Document JSON pré-agrégé prêt à l'emploi pour le client web / mobile. |
| **Flexibilité des avis** | Schéma rigide avec contraintes d'intégrité référentielle pour chaque note. | Tableau polymorphe `reviews: [{member, rating, text}]` évolutif sans migration de schéma. |
| **Concurrence & Verrous** | Les lectures massives du catalogue risquent d'entrer en contention avec les verrous d'écriture (`FOR UPDATE`) des prêts. | Découplage complet : le catalogue NoSQL absorbe le trafic web sans impacter le noyau ACID. |

### 6.3. Ce que l'on perdrait à maintenir cette charge sur PostgreSQL
Si le catalogue complet était maintenu sous PostgreSQL avec jointures temps réel :
1. **Érosion des performances sous forte charge** : La jointure systématique de six tables sous un trafic web de plusieurs milliers de requêtes par seconde saturerait le CPU du serveur SQL.
2. **Pollution du tampon partagé (`Buffer Cache`)** : Les scans de tables volumineuses chasseraient les pages de données critiques des tables transactionnelles `loan` et `copy`.
3. **Impossibilité de partitionnement élastique simple** : MongoDB permet un sharding horizontal natif basé sur l'`isbn`, distribuant la charge sur des nœuds de commodité.

### 6.4. Validation des 5 Requêtes Métier MongoDB ([`mongo/queries.js`](file:///e:/BDA/polyglot-library/mongo/queries.js))

#### Q1 : Recherche par Tag Sémantique
```javascript
db.catalog.find({tags: "database"}, {title: 1, tags: 1, _id: 0}).limit(3);
```
*Résultat :* Filtrage direct et rapide sur le tableau indexé de tags.

#### Q2 : Pipeline d'Agrégation Multi-Étapes (Analytics des Catégories)
```javascript
db.catalog.aggregate([
  {$unwind: "$categories"},
  {$group: {
    _id: "$categories",
    avgRating: {$avg: "$stats.avg_rating"},
    totalLoans: {$sum: "$stats.total_loans"},
    bookCount: {$sum: 1}
  }},
  {$sort: {totalLoans: -1}}
]);
```
*Résultat réel obtenu sur 20 000 documents :*
* `Science` : 4 000 titres, note moyenne 4.05, 1 006 000 prêts cumulés.
* `Computer Science` : 4 002 titres, note moyenne 3.98, 998 805 prêts cumulés.
* `Children` : 4 000 titres, note moyenne 4.18, 1 002 000 prêts cumulés.

#### Q3 : Top-5 des Livres les Plus Empruntés
```javascript
db.catalog.find({}, {title: 1, "stats.total_loans": 1, _id: 0})
  .sort({"stats.total_loans": -1})
  .limit(5);
```
*Résultat :* Exploitation directe des compteurs pré-agrégés sans exécuter de calcul lourd de groupement relationnel.

#### Q4 : Disponibilité Locale avec `$elemMatch`
```javascript
db.catalog.find(
  {copies: {$elemMatch: {branch: "Ain Smara Branch", available: true}}},
  {title: 1, copies: 1, _id: 0}
).limit(2);
```
*Intérêt :* L'opérateur `$elemMatch` garantit que la condition territoriale (`branch`) et la condition de disponibilité (`available = true`) ciblent **exactement le même sous-document exemplaire**.

#### Q5 : Recherche Plein-Texte Composée avec Score de Pertinence
```javascript
db.catalog.createIndex({title: "text", tags: "text"});
db.catalog.find(
  {$text: {$search: "database"}, "stats.avg_rating": {$gte: 4.0}},
  {title: 1, "stats.avg_rating": 1, score: {$meta: "textScore"}, _id: 0}
).sort({score: {$meta: "textScore"}}).limit(3);
```
*Résultat :* Retourne *Database System Concepts* avec un score de pertinence maximal de `1.67`, filtré sur les ouvrages hautement notés.

---

## 7. Étude Expérimentale des Performances & Indexation

### 7.1. Protocole Expérimental
* **Moteur :** PostgreSQL 16 officiel sous conteneur Linux Docker.
* **Volume de données synthétiques :**
  * `member` : 1 000 adhérents actifs.
  * `book` : 10 010 livres avec tableaux de tags variés et métadonnées JSONB.
  * `copy` : 10 016 exemplaires physiques.
  * `loan` : **200 000 lignes d'emprunts** réparties uniformément.
* **Méthodologie :** Exécution de requêtes instrumentées avec `EXPLAIN (ANALYZE, BUFFERS)` avant indexation (sur catalogue nu après `ANALYZE`), puis création des structures d'indexation, rafraîchissement des statistiques du planificateur et ré-exécution rigoureuse des mêmes requêtes.

### 7.2. Tableau Comparatif des Performances Réelles

| Requête | Métrique | AVANT Indexation | APRÈS Indexation | Facteur de Gain / Explication |
| :--- | :--- | :---: | :---: | :--- |
| **Q1 : Prêts d'un adhérent**<br>`SELECT * FROM loan WHERE member_id = 42;` | **Type de Scan**<br>**Coût estimé**<br>**Temps d'exécution**<br>**Buffers mémoires** | `Seq Scan`<br>`0.00..3971.00`<br>**19.294 ms**<br>`hit=1471 blocs` | `Bitmap Index Scan (idx_loan_member_perf)`<br>`5.84..556.30`<br>**0.465 ms**<br>`hit=200, read=3 blocs` | **Accélération de 41.5x (Gain de 97.6%)**.<br>Le scan séquentiel parcourait les 1 471 blocs de la table et éliminait 199 800 lignes. L'index B-tree cible directement les 200 lignes en 0.1 ms d'index scan. |
| **Q2 : Prêts en retard actifs**<br>`SELECT * FROM loan WHERE returned_on IS NULL AND due_on < CURRENT_DATE;` | **Type de Scan**<br>**Coût estimé**<br>**Temps d'exécution**<br>**Buffers lus** | `Bitmap Scan (uq_active_copy_loan)`<br>`90.78..1637.48`<br>**2.174 ms**<br>`hit=52 blocs` | `Bitmap Index Scan (idx_loan_overdue)`<br>`72.27..1620.65`<br>**1.546 ms**<br>`hit=37, read=7 blocs` | **Gain de 29%**.<br>L'index partiel `WHERE returned_on IS NULL` ne référence que les 5 000 lignes actives sur 200 000 (taille compacte de 64 kB). |
| **Q3 : Recherche par tag array**<br>`SELECT * FROM book WHERE tags @> ARRAY['database'];` | **Type de Scan**<br>**Coût estimé**<br>**Temps d'exécution**<br>**Buffers mémoires** | `Seq Scan`<br>`0.00..452.12`<br>**6.101 ms**<br>`hit=327 blocs` | `Bitmap Index Scan (idx_book_tags_gin)`<br>`33.66..410.68`<br>**2.592 ms**<br>`hit=331, index hit=4 blocs` | **Accélération de 2.35x**.<br>L'index inversé GIN décompose les éléments du tableau et retrouve les 4 001 livres sans dépaqueter les 6 009 lignes non concernées. |

### 7.3. Analyse des Compromis de l'Indexation (*Trade-Offs*)

L'optimisation des lectures ne s'opère jamais à coût nul. L'analyse des compromis révèle deux impacts majeurs :

#### 1. Coût de Stockage Disque & RAM :
Mesure exacte extraite de `pg_relation_size()` :
* Table brute `loan` : **11 MB** (données pures) pour un total disque de **19 MB**.
* Les index auxiliaires représentent **8 MB**, soit **42% de l'empreinte disque totale de la table**.
* L'index B-tree `idx_loan_member_perf` consomme à lui seul **1.35 MB** de mémoire vive dans le cache de PostgreSQL pour indexer les 200 000 pointeurs de clés.

#### 2. Pénalité d'Écriture (*Write Amplification*) :
Chaque opération `INSERT`, `UPDATE` ou `DELETE` sur `loan` impose désormais au moteur :
* La mise à jour synchrone de l'index B-tree `idx_loan_member_perf`.
* La réévaluation du prédicat de l'index partiel `idx_loan_overdue`.
* La vérification d'unicité de l'index `uq_active_copy_loan`.
* La mise à jour de l'index de clé étrangère `idx_loan_copy`.

Dans un scénario de batch d'insertion massive, cette surcharge d'écriture multiplie le temps d'ingestion par un facteur 3 à 5, justifiant notre stratégie de désactivation temporaire des triggers et la parcimonie dans la sélection des colonnes à indexer.

---

## 8. Rétrospective Critique & Perspectives d'Ingénierie

Si ce système devait être déployé en environnement de production à l'échelle d'une région métropolitaine, deux évolutions d'infrastructure s'imposeraient :

### 8.1. Synchronisation Événementielle par CDC (Change Data Capture)
Dans notre prototype, les données de référence initiales sont dérivées par scripts. En production industrielle :
* **Problématique :** La mise à jour d'un livre ou la réévaluation de sa disponibilité dans PostgreSQL doit se répercuter dans MongoDB sans couplage synchrone bloquant.
* **Solution recommandée :** Mettre en place un pipeline de **Change Data Capture (CDC)** basé sur **Debezium** et **Apache Kafka**. Debezium lit le journal de transactions WAL (*Write-Ahead Log*) de PostgreSQL et publie les événements de mutation sur un topic Kafka. Un microservice consommateur met à jour de façon asynchrone les documents MongoDB correspondants en quelques millisecondes, garantissant une cohérence éventuelle (*Eventual Consistency*) sans impacter les performances de commit ACID.

### 8.2. Sharding Horizontal Distribué (Extension Citus)
Pour un réseau national gérant des dizaines de millions d'emprunts :
* La table `loan` atteindra une taille interdisant son maintien sur un nœud unique.
* L'adoption de l'extension **Citus** permettrait de convertir `loan` en table distribuée (`create_distributed_table('loan', 'member_id')`). Les requêtes `WHERE member_id = X` seraient alors routées instantanément vers le nœud shard spécifique, offrant une scalabilité horizontale linéaire.

---

## Conclusion

Le projet démontre avec succès la pertinence d'une architecture de **Persistance Polyglotte**. En assignant à PostgreSQL la responsabilité absolue de la cohérence transactionnelle, de l'isolation concurrentielle et de la sécurité RLS, et à MongoDB la haute performance du catalogue documentaire et des requêtes d'agrégation, le système répond parfaitement aux exigences rigoureuses du Cahier des Charges UEF11.
