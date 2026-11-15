
// Component B : MongoDB - Catalog documents
// Un document = un livre + ses copies + reviews + tags
// Derive de PostgreSQL : meme ISBN, meme titre, references authentiques
db = db.getSiblingDB('library');
db.catalog.drop();

// 1. Documents initiaux de reference alignes sur le seed PostgreSQL
db.catalog.insertMany([
  {
    isbn: "9782020053754", title: "Nedjma",
    authors: [{name:"Kateb Yacine", country:"Algeria"}],
    categories: ["Novel","Algerian Literature"],
    tags: ["roman","algerien","classique"],
    copies: [
      {barcode:"BC-001", branch:"Central Library", available:true},
      {barcode:"BC-002", branch:"Ain Smara Branch", available:true}
    ],
    reviews: [
      {member:"Rania Guerfi", rating:5, text:"Chef-d'oeuvre absolu de la litterature algerienne."},
      {member:"Amine Khelifi", rating:4, text:"Polyphonique, difficile mais sublime."}
    ],
    stats: {total_loans: 142, avg_rating: 4.8}
  },
  {
    isbn: "9782020309721", title: "La Grande Maison",
    authors: [{name:"Mohammed Dib", country:"Algeria"}],
    categories: ["Novel","Algerian Literature"],
    tags: ["roman","algerien","trilogie"],
    copies: [{barcode:"BC-003", branch:"El Khroub Branch", available:true}],
    reviews: [{member:"Yasmine Bouaziz", rating:5, text:"Témoignage poignant et écriture magistrale."}],
    stats: {total_loans: 98, avg_rating: 4.7}
  },
  {
    isbn: "9780078022159", title: "Database System Concepts",
    authors: [{name:"Abraham Silberschatz", country:"USA"}],
    categories: ["Computer Science","Databases"],
    tags: ["database","sql","systems","academic"],
    copies: [
      {barcode:"BC-007", branch:"Central Library", available:false},
      {barcode:"BC-008", branch:"El Khroub Branch", available:true}
    ],
    reviews: [
      {member:"Karim Mansouri", rating:5, text:"The definitive academic textbook for database internals and SQL."},
      {member:"Meriem Saidi", rating:5, text:"Comprehensive coverage of transaction isolation and concurrency."}
    ],
    stats: {total_loans: 420, avg_rating: 4.9}
  },
  {
    isbn: "9781449373320", title: "Designing Data-Intensive Applications",
    authors: [{name:"Martin Kleppmann", country:"UK"}],
    categories: ["Computer Science","Distributed Systems"],
    tags: ["distributed","systems","storage","scalability"],
    copies: [
      {barcode:"BC-009", branch:"Central Library", available:true},
      {barcode:"BC-010", branch:"Ain Smara Branch", available:true}
    ],
    reviews: [
      {member:"Amine Khelifi", rating:5, text:"Best book on distributed data systems, replication, and partitioning."}
    ],
    stats: {total_loans: 385, avg_rating: 4.9}
  }
]);

// 2. Insertion en volume par lots de 1 000 (20 000 documents avec titres et avis realistes)
const branches = ["Central Library", "El Khroub Branch", "Ain Smara Branch"];
const categoriesList = [
  ["Novel", "Literature"],
  ["Computer Science", "Databases"],
  ["Science", "Physics"],
  ["History", "Heritage"],
  ["Children", "Education"]
];
const tagsList = [
  ["roman", "fiction", "bestseller", "classique"],
  ["database", "sql", "systems", "scalability"],
  ["science", "physique", "recherche", "espace"],
  ["histoire", "algerie", "patrimoine", "civilisation"],
  ["children", "illustrated", "stories", "pedagogy"]
];

const titlePrefixes = [
  "Introduction to", "Principles of", "Advanced Concepts in", "Foundations of", "The Art of",
  "Traite de", "Les Fondements de", "Manuel de", "Histoire Critique de", "Architectures Modernes de",
  "The Design of", "Essai sur", "The Engineering of", "The Science of", "Pratique de"
];
const titleTopics = [
  "Distributed Databases", "Modern Operating Systems", "Litterature Algerienne", "Quantum Physics", "Civilisations Antiques",
  "Cloud Architecture", "Machine Learning Systems", "Data Engineering", "Philosophie Contemporaine", "Algorithmes et Complexite",
  "Reseaux Informatiques", "Histoire Medievale", "Astrophysique Nucleaire", "Microservices & DevOps", "Genie Logiciel Avance"
];

const reviewPool = [
  {member: "Rania Guerfi", rating: 5, text: "Ouvrage remarquable, concepts presentes avec une grande clarte."},
  {member: "Amine Khelifi", rating: 4, text: "Très bonne référence technique, riche en exemples concrets."},
  {member: "Yasmine Bouaziz", rating: 5, text: "Un ouvrage indispensable pour tout chercheur ou etudiant."},
  {member: "Karim Mansouri", rating: 4, text: "Essential reading with rigorous analysis and solid theoretical foundations."},
  {member: "Meriem Saidi", rating: 5, text: "Excellent pédagogie et profondeur d'analyse incontestable."}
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

    const generatedTitle = titlePrefixes[id % titlePrefixes.length] + " " +
      titleTopics[Math.floor(id / titlePrefixes.length) % titleTopics.length] +
      " (Vol. " + (1 + (id % 5)) + ")";

    docs.push({
      isbn: "978" + String(3000000000 + id),
      title: generatedTitle,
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
        avg_rating: hasReview ? Number((3.8 + ((id % 12) * 0.1)).toFixed(1)) : Number((3.0 + ((id % 20) * 0.1)).toFixed(1))
      }
    });
  }
  db.catalog.insertMany(docs);
}
