// Component B: MongoDB - Catalog Documents
// Document Model: 1 Document = 1 Book + Embedded Copies + Embedded Reviews + Tags + Stats
// Derived from PostgreSQL: Identical ISBNs, Titles, and Canonical Authors
db = db.getSiblingDB('library');
db.catalog.drop();

// 1. Initial Reference Documents aligned with PostgreSQL Baseline
db.catalog.insertMany([
  {
    isbn: "9782020053754", title: "Nedjma",
    authors: [{name: "Kateb Yacine", country: "Algeria"}],
    categories: ["Novel", "Algerian Literature"],
    tags: ["novel", "algerian", "classic"],
    copies: [
      {barcode: "BC-001", branch: "Central Library", available: true},
      {barcode: "BC-002", branch: "Ain Smara Branch", available: true}
    ],
    reviews: [
      {member: "Rania Guerfi", rating: 5, text: "Absolute masterpiece of modern Algerian literature."},
      {member: "Amine Khelifi", rating: 4, text: "Complex polyphonic narrative, poetic and deeply moving."}
    ],
    stats: {total_loans: 142, avg_rating: 4.8}
  },
  {
    isbn: "9782020309721", title: "La Grande Maison",
    authors: [{name: "Mohammed Dib", country: "Algeria"}],
    categories: ["Novel", "Algerian Literature"],
    tags: ["novel", "algerian", "trilogy"],
    copies: [{barcode: "BC-003", branch: "El Khroub Branch", available: true}],
    reviews: [{member: "Yasmine Bouaziz", rating: 5, text: "Poignant testimony and masterful storytelling."}],
    stats: {total_loans: 98, avg_rating: 4.7}
  },
  {
    isbn: "9780078022159", title: "Database System Concepts",
    authors: [{name: "Abraham Silberschatz", country: "USA"}],
    categories: ["Computer Science", "Databases"],
    tags: ["database", "sql", "systems", "academic"],
    copies: [
      {barcode: "BC-007", branch: "Central Library", available: false},
      {barcode: "BC-008", branch: "El Khroub Branch", available: true}
    ],
    reviews: [
      {member: "Karim Mansouri", rating: 5, text: "The definitive academic textbook for database internals and SQL."},
      {member: "Meriem Saidi", rating: 5, text: "Comprehensive coverage of transaction isolation, recovery, and concurrency."}
    ],
    stats: {total_loans: 420, avg_rating: 4.9}
  },
  {
    isbn: "9781449373320", title: "Designing Data-Intensive Applications",
    authors: [{name: "Martin Kleppmann", country: "UK"}],
    categories: ["Computer Science", "Distributed Systems"],
    tags: ["distributed", "systems", "storage", "scalability"],
    copies: [
      {barcode: "BC-009", branch: "Central Library", available: true},
      {barcode: "BC-010", branch: "Ain Smara Branch", available: true}
    ],
    reviews: [
      {member: "Amine Khelifi", rating: 5, text: "The best book on distributed data systems, replication, and partitioning."}
    ],
    stats: {total_loans: 385, avg_rating: 4.9}
  }
]);

// 2. Batched Volume Generation (20,000 Documents in Chunks of 1,000)
const branches = ["Central Library", "El Khroub Branch", "Ain Smara Branch"];
const categoriesList = [
  ["Novel", "Literature"],
  ["Computer Science", "Databases"],
  ["Science", "Physics"],
  ["History", "Heritage"],
  ["Children", "Education"]
];
const tagsList = [
  ["novel", "fiction", "bestseller", "classic"],
  ["database", "sql", "systems", "scalability"],
  ["science", "physics", "research", "space"],
  ["history", "algeria", "heritage", "civilization"],
  ["children", "illustrated", "stories", "pedagogy"]
];

const titlePrefixes = [
  "Introduction to", "Principles of", "Advanced Concepts in", "Foundations of", "The Art of",
  "Treatise on", "Fundamentals of", "Handbook of", "Critical History of", "Modern Architectures of",
  "The Design of", "Essays on", "The Engineering of", "The Science of", "Applied Practice of"
];
const titleTopics = [
  "Distributed Databases", "Modern Operating Systems", "Algerian Literature", "Quantum Physics", "Ancient Civilizations",
  "Cloud Architecture", "Machine Learning Systems", "Data Engineering", "Contemporary Philosophy", "Algorithms & Complexity",
  "Computer Networks", "Medieval History", "Nuclear Astrophysics", "Microservices & DevOps", "Advanced Software Engineering"
];

const reviewPool = [
  {member: "Rania Guerfi", rating: 5, text: "Remarkable book; complex concepts presented with brilliant clarity."},
  {member: "Amine Khelifi", rating: 4, text: "Highly practical reference, rich in real-world architectural examples."},
  {member: "Yasmine Bouaziz", rating: 5, text: "An indispensable cornerstone reference for researchers and university students."},
  {member: "Karim Mansouri", rating: 4, text: "Essential reading featuring rigorous mathematical and theoretical foundations."},
  {member: "Meriem Saidi", rating: 5, text: "Outstanding pedagogy and deep analytical insights into distributed engineering."}
];

const batchSize = 1000;
const totalDocs = 20000;

for (let batch = 0; batch < totalDocs / batchSize; batch++) {
  const docs = [];
  for (let i = 0; i < batchSize; i++) {
    const id = batch * batchSize + i;
    const catIdx = id % categoriesList.length;
    const branchPrimary = branches[id % branches.length];
    const branchSecondary = branches[(id + 1) % branches.length];
    const hasReview = (id % 3 === 0); // ~33% of catalog books populated with user reviews

    const generatedTitle = titlePrefixes[id % titlePrefixes.length] + " " +
      titleTopics[Math.floor(id / titlePrefixes.length) % titleTopics.length] +
      " (Vol. " + (1 + (id % 5)) + ")";

    docs.push({
      isbn: "978" + String(3000000000 + id),
      title: generatedTitle,
      authors: [{name: "Author " + (id % 500), country: (id % 2 === 0 ? "Algeria" : "UK")}],
      categories: categoriesList[catIdx],
      tags: tagsList[catIdx],
      copies: [
        {barcode: "GEN-" + id + "-A", branch: branchPrimary, available: (id % 2 === 0)},
        {barcode: "GEN-" + id + "-B", branch: branchSecondary, available: true}
      ],
      reviews: hasReview ? [reviewPool[id % reviewPool.length]] : [],
      stats: {
        total_loans: (id * 7) % 500,
        avg_rating: hasReview ? Number((3.8 + ((id % 12) * 0.1)).toFixed(1)) : Number((3.0 + ((id % 20) * 0.1)).toFixed(1))
      }
    });
  }
  db.catalog.insertMany(docs);
}

// 3. Secondary Indexes on Catalog Collection
db.catalog.createIndex({ tags: 1 });
db.catalog.createIndex({ "copies.branch": 1, "copies.available": 1 });
db.catalog.createIndex({ "stats.total_loans": -1 });
