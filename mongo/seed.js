
// Component B : MongoDB - Catalog documents
// Un document = un livre + ses copies + reviews + tags
// Derive de PostgreSQL : meme ISBN, meme titre
db = db.getSiblingDB('library');
db.catalog.drop();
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
// Generer ~20k docs pour volume (boucle en shell)
for (let i=0;i<20000;i++){
  db.catalog.insertOne({
    isbn: "9789"+String(100000+i), title: "Generated Book "+i,
    authors: [{name:"Author "+(i%500), country:"Algeria"}],
    categories: ["Novel"], tags: ["novel","generated"],
    copies: [{barcode:"GEN-"+i, branch:"Central Library", available: i%2==0}],
    reviews: [], stats: {total_loans: Math.floor(Math.random()*500), avg_rating: 3+Math.random()*2}
  });
}
