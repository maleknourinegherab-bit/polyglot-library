
// Component B : 5 Requetes MongoDB
db = db.getSiblingDB('library');

// Q1 : Recherche par tag de classification
print("--- Q1 : Livres par tag (database) ---");
printjson(db.catalog.find({tags: "database"}, {title: 1, tags: 1, _id: 0}).limit(3).toArray());

// Q2 : Aggregation multi-etapes - moyenne des notes et total des prets par categorie
print("--- Q2 : Aggregation par categorie ---");
printjson(db.catalog.aggregate([
  {$unwind: "$categories"},
  {$group: {
    _id: "$categories",
    avgRating: {$avg: "$stats.avg_rating"},
    totalLoans: {$sum: "$stats.total_loans"},
    bookCount: {$sum: 1}
  }},
  {$sort: {totalLoans: -1}}
]).toArray());

// Q3 : Top 5 des livres les plus empruntes
print("--- Q3 : Top 5 des livres les plus empruntes ---");
printjson(db.catalog.find({}, {title: 1, "stats.total_loans": 1, _id: 0})
  .sort({"stats.total_loans": -1})
  .limit(5).toArray());

// Q4 : Copies disponibles dans une branche donnee ($elemMatch pour cibler le meme exemplaire)
print("--- Q4 : Copies disponibles a Ain Smara Branch ---");
printjson(db.catalog.find(
  {copies: {$elemMatch: {branch: "Ain Smara Branch", available: true}}},
  {title: 1, copies: 1, _id: 0}
).limit(2).toArray());

// Q5 : Recherche textuelle plein-texte combinee avec un filtre de qualite (note >= 4.0)
print("--- Q5 : Recherche texte 'database' avec filtre note >= 4.0 ---");
db.catalog.createIndex({title: "text", tags: "text"});
printjson(db.catalog.find(
  {
    $text: {$search: "database"},
    "stats.avg_rating": {$gte: 4.0}
  },
  {
    title: 1,
    "stats.avg_rating": 1,
    score: {$meta: "textScore"},
    _id: 0
  }
).sort({score: {$meta: "textScore"}}).limit(3).toArray());
