SET search_path TO library;

-- ===== Function 1: Late Fine Calculation =====
CREATE OR REPLACE FUNCTION calc_fine(p_due DATE, p_returned DATE)
RETURNS NUMERIC(8,2) LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE v_days INT;
BEGIN
  IF p_returned IS NULL OR p_returned <= p_due THEN RETURN 0; END IF;
  v_days := p_returned - p_due;
  -- 50 DA per overdue day, capped at 2,000 DA
  RETURN LEAST(v_days * 50, 2000);
END $$;

-- ===== Function 2: Real-time Copy Availability by Branch =====
CREATE OR REPLACE FUNCTION available_copies(p_book INT, p_branch INT)
RETURNS INT LANGUAGE plpgsql STABLE SET search_path = library AS $$
BEGIN
  RETURN (SELECT COUNT(*) FROM copy
          WHERE book_id = p_book AND branch_id = p_branch AND is_available);
END $$;

-- ===== Trigger 1: Mark copy unavailable after loan insertion =====
CREATE OR REPLACE FUNCTION trg_loan_after_insert()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = library AS $$
BEGIN
  UPDATE copy SET is_available = FALSE WHERE copy_id = NEW.copy_id;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_loan_insert ON loan;
CREATE TRIGGER trg_loan_insert AFTER INSERT ON loan
FOR EACH ROW EXECUTE FUNCTION trg_loan_after_insert();

-- ===== Trigger 2: Calculate fine and release copy on return =====
CREATE OR REPLACE FUNCTION trg_loan_after_return()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = library AS $$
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

-- ===== Stored Procedure: Transaction-Safe Book Borrowing =====
-- Prevented Anomaly: Lost Update / Double Booking on the same physical copy.
-- Two patrons cannot check out the same copy simultaneously.
-- Solution: PostgreSQL default READ COMMITTED isolation with explicit
-- row-level pessimistic locking (SELECT ... FOR UPDATE on copy) + atomic availability check.
-- Timeline when Tx1 and Tx2 concurrently target the same copy:
-- 1. Tx1 acquires exclusive X-Lock on the copy row.
-- 2. Tx2 blocks waiting for Tx1 to commit or rollback.
-- 3. Tx1 inserts loan (trigger sets is_available = FALSE) and commits.
-- 4. Tx2 unblocks, re-evaluates the updated row, reads is_available = FALSE, and raises exception.
CREATE OR REPLACE PROCEDURE borrow_book(
  p_member INT, p_copy INT, p_branch INT, p_days INT DEFAULT 14)
LANGUAGE plpgsql SET search_path = library AS $$
DECLARE
  v_avail BOOLEAN;
  v_member_status TEXT;
  v_copy_branch INT;
BEGIN
  -- 1. Validate patron: must exist and have 'active' status
  SELECT status INTO v_member_status FROM member WHERE person_id = p_member;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member % does not exist', p_member;
  END IF;
  IF v_member_status <> 'active' THEN
    RAISE EXCEPTION 'Member % is not active (status: %)', p_member, v_member_status;
  END IF;

  -- 2. Explicit pessimistic row locking on target copy
  SELECT is_available, branch_id INTO v_avail, v_copy_branch
  FROM copy WHERE copy_id = p_copy FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Copy % not found', p_copy;
  END IF;

  -- 3. Geographic consistency: copy must belong to the requested branch
  IF v_copy_branch <> p_branch THEN
    RAISE EXCEPTION 'Copy % belongs to branch %, not requested branch %', p_copy, v_copy_branch, p_branch;
  END IF;

  -- 4. Availability check
  IF NOT v_avail THEN
    RAISE EXCEPTION 'Copy % already borrowed (lost-update prevented)', p_copy;
  END IF;

  -- 5. Insert loan record (trigger trg_loan_insert sets copy.is_available = FALSE)
  INSERT INTO loan(member_id, copy_id, branch_id, borrowed_on, due_on)
  VALUES (p_member, p_copy, p_branch, CURRENT_DATE, CURRENT_DATE + p_days);
END $$;

-- ===== Stored Procedure: Book Return =====
CREATE OR REPLACE PROCEDURE return_book(p_loan INT, p_return_date DATE DEFAULT CURRENT_DATE)
LANGUAGE plpgsql SET search_path = library AS $$
BEGIN
  UPDATE loan SET returned_on = p_return_date WHERE loan_id = p_loan;
END $$;
