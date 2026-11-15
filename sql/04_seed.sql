
SET search_path TO library;

-- 1. Branches de la bibliotheque
INSERT INTO branch(name, address, phone) VALUES
 ('Central Library', ROW('1 Didouche Mourad','Constantine','25000')::address_t, '031000001'),
 ('El Khroub Branch', ROW('Rue 1er Novembre','El Khroub','25100')::address_t, '031000002'),
 ('Ain Smara Branch', ROW('Cite 1200','Ain Smara','25010')::address_t, '031000003')
ON CONFLICT (name) DO NOTHING;

-- 2. Categories documentaires
INSERT INTO category(name, description) VALUES
 ('Novel','Litterature & Fiction'),
 ('Science','Sciences Fondamentales & Appliquees'),
 ('History','Histoire, Patrimoine & Sociologie'),
 ('Computer Science','Informatique, Bases de Donnees & Architectures'),
 ('Children','Jeunesse & Bandes Dessinees')
ON CONFLICT (name) DO NOTHING;

-- 3. Auteurs de reference
INSERT INTO author(full_name, birth_year, country) VALUES
 ('Kateb Yacine', 1929, 'Algeria'),
 ('Mohammed Dib', 1920, 'Algeria'),
 ('Mouloud Mammeri', 1917, 'Algeria'),
 ('Assia Djebar', 1936, 'Algeria'),
 ('Abraham Silberschatz', 1947, 'USA'),
 ('Martin Kleppmann', 1983, 'UK'),
 ('Victor Hugo', 1802, 'France'),
 ('Albert Camus', 1913, 'France'),
 ('Stephen Hawking', 1942, 'UK'),
 ('Mahfoud Kaddache', 1921, 'Algeria')
ON CONFLICT DO NOTHING;

-- 4. Adherents initiaux (avec heritage person)
INSERT INTO member(full_name, contact, address, membership_no, branch_id, status) VALUES
 ('Rania Guerfi', ROW('rania.guerfi@univ-constantine2.dz','0550100001')::contact_t, ROW('Ain Smara','Constantine','25010')::address_t, 'M-00001', 3, 'active'),
 ('Yasmine Bouaziz', ROW('yasmine.bouaziz@univ-constantine2.dz','0550100002')::contact_t, ROW('Khroub Centre','Constantine','25100')::address_t, 'M-00002', 2, 'active'),
 ('Amine Khelifi', ROW('amine.khelifi@univ-constantine2.dz','0550100003')::contact_t, ROW('Belouizdad','Constantine','25000')::address_t, 'M-00003', 1, 'active'),
 ('Meriem Saidi', ROW('meriem.saidi@univ-constantine2.dz','0550100004')::contact_t, ROW('Sidi Mabrouk','Constantine','25005')::address_t, 'M-00004', 1, 'active'),
 ('Karim Mansouri', ROW('karim.mansouri@univ-constantine2.dz','0550100005')::contact_t, ROW('Zouaghi Slimane','Constantine','25015')::address_t, 'M-00005', 2, 'active')
ON CONFLICT (membership_no) DO NOTHING;

-- 5. Livres de reference avec ISBN authentiques a 13 chiffres
INSERT INTO book(isbn, title, category_id, published_year, tags, metadata) VALUES
 ('9782020053754', 'Nedjma', 1, 1956,
  ARRAY['roman','algerien','classique'],
  jsonb_build_object('pages', 280, 'lang', 'fr', 'editeur', 'Seuil')),

 ('9782020309721', 'La Grande Maison', 1, 1952,
  ARRAY['roman','algerien','trilogie'],
  jsonb_build_object('pages', 200, 'lang', 'fr', 'editeur', 'Seuil')),

 ('9782266045438', 'L''Opium et le Baton', 1, 1965,
  ARRAY['roman','guerre','resistance'],
  jsonb_build_object('pages', 380, 'lang', 'fr', 'editeur', 'Plon')),

 ('9782226085856', 'L''Amour, la fantasia', 1, 1985,
  ARRAY['roman','histoire','memoire'],
  jsonb_build_object('pages', 260, 'lang', 'fr', 'editeur', 'Albin Michel')),

 ('9780078022159', 'Database System Concepts', 4, 2019,
  ARRAY['database','sql','systems','academic'],
  jsonb_build_object('pages', 1376, 'lang', 'en', 'editeur', 'McGraw-Hill')),

 ('9781449373320', 'Designing Data-Intensive Applications', 4, 2017,
  ARRAY['distributed','systems','storage','scalability'],
  jsonb_build_object('pages', 616, 'lang', 'en', 'editeur', 'O''Reilly')),

 ('9782070409228', 'Les Miserables', 1, 1862,
  ARRAY['classique','francais','chef-d-oeuvre'],
  jsonb_build_object('pages', 1488, 'lang', 'fr', 'editeur', 'Folio')),

 ('9782070360024', 'L''Etranger', 1, 1942,
  ARRAY['classique','philosophie','algerie'],
  jsonb_build_object('pages', 184, 'lang', 'fr', 'editeur', 'Folio')),

 ('9780553380163', 'A Brief History of Time', 2, 1988,
  ARRAY['cosmology','physics','universe'],
  jsonb_build_object('pages', 256, 'lang', 'en', 'editeur', 'Bantam')),

 ('9789961623879', 'L''Algerie durant la periode ottomane', 3, 1998,
  ARRAY['histoire','patrimoine','algerie'],
  jsonb_build_object('pages', 350, 'lang', 'fr', 'editeur', 'SNED'))
ON CONFLICT (isbn) DO NOTHING;

-- 6. Relations Livre <-> Auteurs
INSERT INTO book_author(book_id, author_id) VALUES
 (1,1), (2,2), (3,3), (4,4), (5,5),
 (6,6), (7,7), (8,8), (9,9), (10,10)
ON CONFLICT (book_id, author_id) DO NOTHING;

-- 7. Exemplaires physiques des livres de reference
INSERT INTO copy(book_id, branch_id, barcode, condition, is_available) VALUES
 (1, 1, 'BC-001', 'good', true),
 (1, 3, 'BC-002', 'new', true),
 (2, 2, 'BC-003', 'good', true),
 (3, 1, 'BC-004', 'worn', true),
 (3, 2, 'BC-005', 'good', true),
 (4, 3, 'BC-006', 'good', true),
 (5, 1, 'BC-007', 'new', true),
 (5, 2, 'BC-008', 'good', true),
 (6, 1, 'BC-009', 'new', true),
 (6, 3, 'BC-010', 'good', true),
 (7, 2, 'BC-011', 'worn', true),
 (8, 1, 'BC-012', 'good', true),
 (8, 3, 'BC-013', 'good', true),
 (9, 2, 'BC-014', 'good', true),
 (10, 1, 'BC-015', 'new', true),
 (10, 3, 'BC-016', 'good', true)
ON CONFLICT (barcode) DO NOTHING;
