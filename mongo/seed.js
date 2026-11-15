
// Component B : MongoDB - Catalog documents
// Un document = un livre + ses copies + reviews + tags
// Derive de PostgreSQL : meme ISBN, meme titre
db = db.getSiblingDB('library');
db.catalog.drop();

// 1. Documents initiaux alignes sur le seed PostgreSQL
db.catalog.insertMany([
  {
    isbn: "9781234567890", title: "Nedjma",
    authors: [{name:"Kateb Yacine", country:"Algeria"}],
    categories: ["Novel","Algerian"],
    tags: ["novel","algerian","classic"],
    copies: [
      {barcode:"BC-001", branch:"Central Library", available:true},
      {barcode:"BC-002", branch:"Ain Smara Branch", available:true}
    ],
    reviews: [{member:"Rania", rating:5, text:"Chef-d'oeuvre"}, {member:"Amine", rating:4, text:"Difficile mais beau"}],
    stats: {total_loans: 128, avg_rating: 4.5}
  },
  {
    isbn: "9781234567891", title: "Database System Concepts",
    authors: [{name:"C.J. Date", country:"USA"}],
    categories: ["Computer Science"],
    tags: ["database","sql","university"],
    copies: [{barcode:"BC-003", branch:"Central Library", available:false}],
    reviews: [{member:"Yasmine", rating:5, text:"Reference pour BDD"}],
    stats: {total_loans: 342, avg_rating: 4.8}
  }
]);

// 2. Insertion en volume par lots de 1 000 (20 000 documents au total)
const branches = ["Central Library", "El Khroub Branch", "Ain Smara Branch"];
const categoriesList = [
  ["Novel", "Literature"],
  ["Computer Science", "Databases"],
  ["Science", "Physics"],
  ["History", "Heritage"],
  ["Children", "Education"]
];
const tagsList = [
  ["novel", "fiction", "bestseller"],
  ["database", "sql", "systems"],
  ["science", "physics", "research"],
  ["history", "algeria", "ancient"],
  ["children", "illustrated", "stories"]
];
const reviewPool = [
  {member: "Rania", rating: 5, text: "Excellente lecture, tres bien documente."},
  {member: "Amine", rating: 4, text: "Ouvrage complet et clair."},
  {member: "Yasmine", rating: 5, text: "Un classique indispensable pour notre bibliotheque."},
  {member: "Karim", rating: 3, text: "Interessant mais dense par moments."}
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
    const hasReview = (id % 3 === 0); // ~33% de livres avec avis

    docs.push({
      isbn: "9789" + String(100000 + id),
      title: "Synthetic Book " + id,
      authors: [{name: "Author " + (id % 500), country: (id % 2 === 0 ? "Algeria" : "France")}],
      categories: categoriesList[catIdx],
      tags: tagsList[catIdx],
      copies: [
        {barcode: "GEN-" + id + "-A", branch: branchPrimary, available: (id % 2 === 0)},
        {barcode: "GEN-" + id + "-B", branch: branchSecondary, available: true}
      ],
      reviews: hasReview ? [reviewPool[id % reviewPool.length]] : [],
      stats: {
        total_loans: (id * 7) % 500,
        avg_rating: hasReview ? (3.5 + ((id % 15) * 0.1)) : (3.0 + ((id % 20) * 0.1))
      }
    });
  }
  db.catalog.insertMany(docs);
}
