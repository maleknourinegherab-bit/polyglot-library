
// 5 requetes MongoDB
// Q1 : livres par tag
db.catalog.find({tags:"database"}).limit(10);
// Q2 : Aggregation - moyenne des notes par categorie (aggregation demandee)
db.catalog.aggregate([
  {$unwind:"$categories"},
  {$group:{_id:"$categories", avgRating:{$avg:"$stats.avg_rating"}, totalLoans:{$sum:"$stats.total_loans"}, count:{$sum:1}}},
  {$sort:{totalLoans:-1}}
]);
// Q3 : Top 10 livres les plus empruntes
db.catalog.find().sort({"stats.total_loans":-1}).limit(10);
// Q4 : Copies disponibles dans une branche
db.catalog.find({"copies.branch":"Ain Smara Branch","copies.available":true},{title:1, copies:1});
// Q5 : Recherche texte + filtre note
db.catalog.createIndex({title:"text", tags:"text"});
db.catalog.find({$text:{$search:"database"}}, {score:{$meta:"textScore"}}).sort({score:{$meta:"textScore"}}).limit(10);
