
SET search_path TO library;

-- ===== Fonction 1 : calcul amende =====
CREATE OR REPLACE FUNCTION calc_fine(p_due DATE, p_returned DATE)
RETURNS NUMERIC(8,2) LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE v_days INT;
BEGIN
  IF p_returned IS NULL OR p_returned <= p_due THEN RETURN 0; END IF;
  v_days := p_returned - p_due;
  -- 50 DA par jour, plafonne a 2000 DA
  RETURN LEAST(v_days * 50, 2000);
END $$;

-- ===== Fonction 2 : disponibilite d'un livre dans une branche =====
CREATE OR REPLACE FUNCTION available_copies(p_book INT, p_branch INT)
RETURNS INT LANGUAGE plpgsql STABLE AS $$
BEGIN
  RETURN (SELECT COUNT(*) FROM copy
          WHERE book_id = p_book AND branch_id = p_branch AND is_available);
END $$;

-- ===== Trigger : apres insert loan -> copy indisponible =====
CREATE OR REPLACE FUNCTION trg_loan_after_insert()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  UPDATE copy SET is_available = FALSE WHERE copy_id = NEW.copy_id;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_loan_insert ON loan;
CREATE TRIGGER trg_loan_insert AFTER INSERT ON loan
FOR EACH ROW EXECUTE FUNCTION trg_loan_after_insert();

-- ===== Trigger : apres retour -> calcul amende + liberer copy =====
CREATE OR REPLACE FUNCTION trg_loan_after_return()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.returned_on IS NULL AND NEW.returned_on IS NOT NULL THEN
    NEW.fine_amount := calc_fine(NEW.due_on, NEW.returned_on);
    UPDATE copy SET is_available = TRUE WHERE copy_id = NEW.copy_id;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_loan_return ON loan;
CREATE TRIGGER trg_loan_return BEFORE UPDATE ON loan
FOR EACH ROW EXECUTE FUNCTION trg_loan_after_return();

-- ===== Procedure : emprunt transaction-safe =====
-- Anomaly evitee : Lost Update / Double booking du meme exemplaire.
-- Deux membres ne peuvent pas emprunter la meme copy en meme temps.
-- Solution : SELECT ... FOR UPDATE sur copy + isolation REPEATABLE READ
-- + CHECK is_available. Si 2 transactions concurrentes, la 2eme attend
-- le verrou puis voit is_available = FALSE et echoue.
CREATE OR REPLACE PROCEDURE borrow_book(
  p_member INT, p_copy INT, p_branch INT, p_days INT DEFAULT 14)
LANGUAGE plpgsql AS $$
DECLARE v_avail BOOLEAN;
BEGIN
  -- Verrouillage explicite : on verrouille la ligne copy
  SELECT is_available INTO v_avail FROM copy
  WHERE copy_id = p_copy FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Copy % not found', p_copy;
  END IF;
  IF NOT v_avail THEN
    RAISE EXCEPTION 'Copy % already borrowed (lost-update prevented)', p_copy;
  END IF;

  INSERT INTO loan(member_id, copy_id, branch_id, borrowed_on, due_on)
  VALUES (p_member, p_copy, p_branch, CURRENT_DATE, CURRENT_DATE + p_days);
  -- Le trigger trg_loan_insert met is_available = FALSE
  COMMIT;
END $$;

-- ===== Procedure : retour =====
CREATE OR REPLACE PROCEDURE return_book(p_loan INT, p_return_date DATE DEFAULT CURRENT_DATE)
LANGUAGE plpgsql AS $$
BEGIN
  UPDATE loan SET returned_on = p_return_date WHERE loan_id = p_loan;
  COMMIT;
END $$;
