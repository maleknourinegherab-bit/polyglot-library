
SET search_path TO library;
INSERT INTO branch(name, address, phone) VALUES
 ('Central Library', ROW('1 Didouche Mourad','Constantine','25000'), '031000001'),
 ('El Khroub Branch', ROW('Rue 1er Novembre','El Khroub','25100'), '031000002'),
 ('Ain Smara Branch', ROW('Cite 1200','Ain Smara','25010'), '031000003')
ON CONFLICT DO NOTHING;

INSERT INTO category(name, description) VALUES
 ('Novel','Fiction'),('Science','Science books'),('History','History'),
 ('Computer Science','CS / Databases'),('Children','Kids')
ON CONFLICT DO NOTHING;

INSERT INTO author(full_name, birth_year, country) VALUES
 ('Kateb Yacine',1929,'Algeria'),('Assia Djebar',1936,'Algeria'),
 ('Victor Hugo',1802,'France'),('C.J. Date',1941,'USA')
ON CONFLICT DO NOTHING;

INSERT INTO member(full_name, contact, address, membership_no, branch_id) VALUES
 ('Rania G.', ROW('rania@mail.dz','0550000001'), ROW('Ain Smara','Constantine','25010'), 'M-0001', 3),
 ('Yasmine B.', ROW('yas@mail.dz','0550000002'), ROW('Khroub','Constantine','25100'), 'M-0002', 2),
 ('Amine K.', ROW('amine@mail.dz','0550000003'), ROW('Centre','Constantine','25000'), 'M-0003', 1)
ON CONFLICT DO NOTHING;

INSERT INTO book(isbn, title, category_id, published_year, tags, metadata) VALUES
 ('9781234567890','Nedjma',1,1956,'{novel,algerian,classic}','{"pages": 280, "lang":"fr"}'),
 ('9781234567891','Database System Concepts',4,2020,'{database,sql,university}','{"pages": 1376, "lang":"en"}'),
 ('9781234567892','Les Miserables',1,1862,'{classic,french}','{"pages": 1200, "lang":"fr"}')
ON CONFLICT DO NOTHING;

INSERT INTO book_author(book_id, author_id) VALUES (1,1),(2,4),(3,3) ON CONFLICT DO NOTHING;

INSERT INTO copy(book_id, branch_id, barcode, condition) VALUES
 (1,1,'BC-001','good'),(1,3,'BC-002','new'),(2,1,'BC-003','good'),
 (2,2,'BC-004','good'),(3,1,'BC-005','worn')
ON CONFLICT DO NOTHING;
