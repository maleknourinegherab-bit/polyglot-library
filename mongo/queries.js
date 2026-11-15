// Component B : 5 MongoDB Analytical & Search Queries
db = db.getSiblingDB('library');

// Q1: Query by Classification Tag
print("--- Q1: Books by Tag ('database') ---");
printjson(db.catalog.find({tags: "database"}, {title: 1, tags: 1, _id: 0}).limit(3).toArray());

// Q2: Multi-Stage Aggregation Pipeline: Average Rating & Total Loans by Category
print("--- Q2: Category Analytics Aggregation Pipeline ---");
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

// Q3: Top 5 Most Borrowed Books (Direct Projection from Pre-Aggregated Metrics)
print("--- Q3: Top 5 Most Borrowed Books ---");
printjson(db.catalog.find({}, {title: 1, "stats.total_loans": 1, _id: 0})
  .sort({"stats.total_loans": -1})
  .limit(5).toArray());

// Q4: Available Copies in a Specific Branch using $elemMatch
print("--- Q4: Available Copies at Ain Smara Branch ($elemMatch) ---");
printjson(db.catalog.find(
  {copies: {$elemMatch: {branch: "Ain Smara Branch", available: true}}},
  {title: 1, copies: 1, _id: 0}
).limit(2).toArray());

// Q5: Full-Text Search combined with Quality Rating Filter (Rating >= 4.0)
print("--- Q5: Full-Text Search for 'database' with Minimum Rating >= 4.0 ---");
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
