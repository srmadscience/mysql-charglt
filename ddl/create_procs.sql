USE charglt;

--
-- MySQL port of the SingleStore charglt procedures.
--
-- Every procedure that changes data:
--   * runs in its own READ COMMITTED transaction (START TRANSACTION ... COMMIT).
--     Under the default REPEATABLE READ, the range deletes and the delete-then-insert
--     on user_usage_table take gap locks that reach neighbouring users and deadlock
--     concurrent sessions. The FOR UPDATE lock on the user row already serializes
--     each user's work, so READ COMMITTED is enough.
--   * locks the user_table row first with SELECT ... FOR UPDATE, so all work for
--     one user is serialized
--   * rolls back and re-raises on any SQL error
--   * returns its status as the last result set, with the columns
--     l_status_byte and l_status_string
--
-- Status codes:
--   42 OK                      43 negative balance       44 some credit allocated
--   45 all credit allocated    46 txn already happened   50 user doesn't exist
--   53 already soft-locked     54 soft lock taken        56 credit added
--

DELIMITER //

DROP PROCEDURE IF EXISTS GetUsersWithMultipleSessions//
CREATE PROCEDURE GetUsersWithMultipleSessions()
READS SQL DATA
BEGIN
  SELECT * FROM users_sessions
  WHERE how_many > 1
  ORDER BY how_many, userid
  LIMIT 50;
END//


DROP PROCEDURE IF EXISTS showTransactions//
CREATE PROCEDURE showTransactions(p_userid BIGINT)
READS SQL DATA
BEGIN
  SELECT * FROM user_recent_transactions WHERE userid = p_userid ORDER BY txn_time, user_txn_id;
END//


DROP PROCEDURE IF EXISTS GetUser//
CREATE PROCEDURE GetUser(p_userid BIGINT)
READS SQL DATA
BEGIN
  SELECT * FROM user_table WHERE userid = p_userid;
  SELECT * FROM user_usage_table WHERE userid = p_userid ORDER BY sessionid;
  SELECT * FROM user_recent_transactions WHERE userid = p_userid ORDER BY txn_time, user_txn_id;
END//


DROP PROCEDURE IF EXISTS SendToKafka//
CREATE PROCEDURE SendToKafka(p_userid BIGINT, p_txnId VARCHAR(128))
BEGIN
--
-- MySQL has no equivalent of SingleStore's SELECT ... INTO KAFKA, so this does nothing.
-- To stream transactions to Kafka, use change data capture (for example Debezium)
-- on user_recent_transactions instead.
--
END//


DROP PROCEDURE IF EXISTS GetAndLockUser//
CREATE PROCEDURE GetAndLockUser(p_userid BIGINT, p_new_lock_id BIGINT)
MODIFIES SQL DATA
BEGIN
  DECLARE l_status_byte INT DEFAULT 42;
  DECLARE l_status_string VARCHAR(255) DEFAULT 'OK';
  DECLARE l_found_userid BIGINT DEFAULT NULL;
  DECLARE l_user_softlock_expiry TIMESTAMP(6) DEFAULT NULL;
  DECLARE l_user_softlock_sessionid BIGINT DEFAULT NULL;
--
  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
--
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
--
  SELECT userid, user_softlock_expiry, user_softlock_sessionid
  INTO l_found_userid, l_user_softlock_expiry, l_user_softlock_sessionid
  FROM user_table WHERE userid = p_userid
  FOR UPDATE;
--
  IF l_found_userid IS NOT NULL THEN
--
    IF l_user_softlock_sessionid = p_new_lock_id OR l_user_softlock_expiry IS NULL OR l_user_softlock_expiry < NOW(6) THEN
--
--    Take lock...
--
      UPDATE user_table
      SET user_softlock_sessionid = p_new_lock_id, user_softlock_expiry = DATE_ADD(NOW(6), INTERVAL 1 SECOND)
      WHERE userid = p_userid;
--
      SET l_status_byte = 54;
      SET l_status_string = CONCAT('User ', p_userid, ' locked by session ', p_new_lock_id);
--
    ELSE
--
--    Record is locked - STATUS_RECORD_ALREADY_SOFTLOCKED
--
      SET l_status_byte = 53;
      SET l_status_string = CONCAT('User ', p_userid, ' already locked by session ', l_user_softlock_sessionid);
--
    END IF;
--
  ELSE
--
--  No user found. Set STATUS_USER_DOESNT_EXIST
--
    SET l_status_byte = 50;
    SET l_status_string = CONCAT('User ', p_userid, ' does not exist');
--
  END IF;
--
  SELECT * FROM user_table WHERE userid = p_userid;
  SELECT user_txn_id, txn_time FROM user_recent_transactions WHERE userid = p_userid ORDER BY txn_time, user_txn_id;
  SELECT * FROM user_usage_table WHERE userid = p_userid ORDER BY sessionid;
  SELECT l_status_byte AS l_status_byte, l_status_string AS l_status_string;
--
  COMMIT;
--
END//


DROP PROCEDURE IF EXISTS UpdateLockedUser//
CREATE PROCEDURE UpdateLockedUser(p_userid BIGINT, p_new_lock_id BIGINT, p_json_payload LONGTEXT, p_delta_operation_name VARCHAR(64))
MODIFIES SQL DATA
BEGIN
  DECLARE l_status_byte INT DEFAULT 0;
  DECLARE l_status_string VARCHAR(255) DEFAULT '';
  DECLARE l_found_userid BIGINT DEFAULT NULL;
  DECLARE l_user_softlock_expiry TIMESTAMP(6) DEFAULT NULL;
  DECLARE l_user_softlock_sessionid BIGINT DEFAULT NULL;
--
  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
--
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
--
  SELECT userid, user_softlock_expiry, user_softlock_sessionid
  INTO l_found_userid, l_user_softlock_expiry, l_user_softlock_sessionid
  FROM user_table WHERE userid = p_userid
  FOR UPDATE;
--
  IF l_found_userid IS NOT NULL THEN
--
    IF l_user_softlock_sessionid = p_new_lock_id OR l_user_softlock_expiry IS NULL OR l_user_softlock_expiry < NOW(6) THEN
--
      IF p_delta_operation_name = 'NEW_LOYALTY_NUMBER' THEN
--
--      Delta update: change just the loyalty number inside the JSON document
--
        UPDATE user_table
        SET user_softlock_sessionid = NULL, user_softlock_expiry = NULL
          , user_json_object = JSON_SET(user_json_object, '$.loyaltySchemeNumber', CAST(p_json_payload AS SIGNED))
        WHERE userid = p_userid;
--
      ELSE
--
        UPDATE user_table
        SET user_softlock_sessionid = NULL, user_softlock_expiry = NULL, user_json_object = p_json_payload
        WHERE userid = p_userid;
--
      END IF;
--
      SET l_status_byte = 42;
      SET l_status_string = CONCAT('User ', p_userid, ' updated');
--
    ELSE
--
--    Record is locked - STATUS_RECORD_ALREADY_SOFTLOCKED
--
      SET l_status_byte = 53;
      SET l_status_string = CONCAT('User ', p_userid, ' already locked by session ', l_user_softlock_sessionid);
--
    END IF;
--
  ELSE
--
--  No user found. Set STATUS_USER_DOESNT_EXIST
--
    SET l_status_byte = 50;
    SET l_status_string = CONCAT('User ', p_userid, ' does not exist');
--
  END IF;
--
  SELECT * FROM user_table WHERE userid = p_userid;
  SELECT user_txn_id, txn_time FROM user_recent_transactions WHERE userid = p_userid ORDER BY txn_time, user_txn_id;
  SELECT * FROM user_usage_table WHERE userid = p_userid ORDER BY sessionid;
  SELECT l_status_byte AS l_status_byte, l_status_string AS l_status_string;
--
  COMMIT;
--
END//


DROP PROCEDURE IF EXISTS UpsertUser//
CREATE PROCEDURE UpsertUser(p_userid BIGINT, p_addBalance BIGINT, p_json LONGTEXT, p_purpose VARCHAR(128),
                            p_lastSeen TIMESTAMP(6), p_txnId VARCHAR(128))
MODIFIES SQL DATA
BEGIN
  DECLARE l_status_byte INT DEFAULT 0;
  DECLARE l_status_string VARCHAR(255) DEFAULT '';
  DECLARE l_found_txn_id VARCHAR(128) DEFAULT NULL;
--
  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
--
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
--
  SELECT user_txn_id INTO l_found_txn_id
  FROM user_recent_transactions
  WHERE userid = p_userid AND user_txn_id = p_txnId;
--
  IF l_found_txn_id IS NOT NULL THEN
--
--  Txn has already happened
--
    SET l_status_byte = 46;
    SET l_status_string = CONCAT('Txn ', p_txnId, ' already happened');
--
  ELSE
--
--  Insert, or update the existing user. ROW_COUNT() is 1 for an insert, and 2 (or 0
--  if nothing changed) for an update.
--
    INSERT INTO user_table (userid, user_json_object, user_last_seen, user_balance)
    VALUES (p_userid, p_json, p_lastSeen, p_addBalance) AS n
    ON DUPLICATE KEY UPDATE
      user_json_object = n.user_json_object, user_last_seen = n.user_last_seen
    , user_balance = n.user_balance, user_softlock_expiry = NULL, user_softlock_sessionid = NULL;
--
    IF ROW_COUNT() = 1 THEN
      SET l_status_string = CONCAT('User ', p_userid, ' inserted');
    ELSE
      SET l_status_string = CONCAT('User ', p_userid, ' updated');
    END IF;
--
    SET l_status_byte = 42;
--
    INSERT INTO user_recent_transactions (userid, user_txn_id, txn_time, approved_amount, spent_amount, purpose)
    VALUES (p_userid, p_txnId, p_lastSeen, 0, p_addBalance, 'Create User');
--
    CALL SendToKafka(p_userid, p_txnId);
--
  END IF;
--
  SELECT l_status_byte AS l_status_byte, l_status_string AS l_status_string;
--
  COMMIT;
--
END//


DROP PROCEDURE IF EXISTS DelUser//
CREATE PROCEDURE DelUser(p_userid BIGINT)
MODIFIES SQL DATA
BEGIN
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
--
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  DELETE FROM user_table WHERE userid = p_userid;
  DELETE FROM user_usage_table WHERE userid = p_userid;
  DELETE FROM user_recent_transactions WHERE userid = p_userid;
  COMMIT;
END//


DROP PROCEDURE IF EXISTS ReportQuotaUsage//
CREATE PROCEDURE ReportQuotaUsage(p_userid BIGINT, p_units_used BIGINT, p_units_wanted BIGINT,
                                  p_sessionid BIGINT, p_txnId VARCHAR(128))
MODIFIES SQL DATA
BEGIN
  DECLARE l_status_byte INT DEFAULT 0;
  DECLARE l_status_string VARCHAR(255) DEFAULT '';
  DECLARE l_found_userid BIGINT DEFAULT NULL;
  DECLARE l_found_txn_id VARCHAR(128) DEFAULT NULL;
  DECLARE l_balance BIGINT DEFAULT 0;
  DECLARE l_allocated_amount BIGINT DEFAULT 0;
  DECLARE l_amount_spent BIGINT DEFAULT 0;
  DECLARE l_available_credit BIGINT DEFAULT 0;
  DECLARE l_offered_credit BIGINT DEFAULT 0;
--
  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
--
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
--
  SET l_amount_spent = p_units_used * -1;
--
  SELECT userid, user_balance INTO l_found_userid, l_balance
  FROM user_table WHERE userid = p_userid
  FOR UPDATE;
--
  SELECT user_txn_id INTO l_found_txn_id
  FROM user_recent_transactions
  WHERE userid = p_userid AND user_txn_id = p_txnId;
--
  SELECT IFNULL(SUM(allocated_amount), 0) INTO l_allocated_amount
  FROM user_usage_table
  WHERE userid = p_userid AND sessionid != p_sessionid;
--
  IF l_found_txn_id IS NOT NULL THEN
--
--  Txn has already happened
--
    SET l_status_byte = 46;
    SET l_status_string = CONCAT('Txn ', p_txnId, ' already happened');
--
  ELSEIF l_found_userid IS NOT NULL THEN
--
--  Get rid of old session record - we now have up to date usage info...
--
    DELETE FROM user_usage_table WHERE userid = p_userid AND sessionid = p_sessionid;
--
--  Calculate available credit - balance minus stuff promised to other sessions...
--
    SET l_available_credit = l_balance + l_amount_spent - l_allocated_amount;
--
    IF l_available_credit < 0 THEN
--
      SET l_status_byte = 43;
      SET l_status_string = CONCAT('Negative balance: ', l_available_credit);
--
    ELSE
--
      IF p_units_wanted > l_available_credit THEN
--
--      Some units asked for allocated
--
        SET l_offered_credit = l_available_credit;
        SET l_status_byte = 44;
        SET l_status_string = CONCAT(l_offered_credit, ' of ', p_units_wanted, ' Allocated');
--
      ELSE
--
--      All units asked for allocated
--
        SET l_offered_credit = p_units_wanted;
        SET l_status_byte = 45;
        SET l_status_string = CONCAT(l_offered_credit, ' Allocated');
--
      END IF;
--
      INSERT INTO user_recent_transactions
        (userid, user_txn_id, txn_time, approved_amount, spent_amount, purpose)
      VALUES
        (p_userid, p_txnId, NOW(6), l_offered_credit, l_amount_spent, 'Spend');
--
      CALL SendToKafka(p_userid, p_txnId);
--
    END IF;
--
    UPDATE user_table
    SET user_balance = user_balance + l_amount_spent
    WHERE userid = p_userid;
--
--  Create new session record if needed...
--
    IF l_offered_credit > 0 THEN
--
      INSERT INTO user_usage_table
        (userid, allocated_amount, sessionid, lastdate)
      VALUES
        (p_userid, l_offered_credit, p_sessionid, NOW(6));
--
    END IF;
--
--  Delete old TX records
--
    DELETE FROM user_recent_transactions
    WHERE userid = p_userid
    AND txn_time < DATE_ADD(NOW(6), INTERVAL -1 SECOND);
--
  ELSE
--
--  No user found. Set STATUS_USER_DOESNT_EXIST
--
    SET l_status_byte = 50;
    SET l_status_string = CONCAT('User ', p_userid, ' does not exist');
--
  END IF;
--
  SELECT * FROM user_table WHERE userid = p_userid;
  SELECT * FROM user_usage_table WHERE userid = p_userid ORDER BY sessionid;
  SELECT l_status_byte AS l_status_byte, l_status_string AS l_status_string;
--
  COMMIT;
--
END//


DROP PROCEDURE IF EXISTS AddCredit//
CREATE PROCEDURE AddCredit(p_userid BIGINT, p_extra_credit BIGINT, p_txnId VARCHAR(128))
MODIFIES SQL DATA
BEGIN
  DECLARE l_status_byte INT DEFAULT 0;
  DECLARE l_status_string VARCHAR(255) DEFAULT '';
  DECLARE l_found_userid BIGINT DEFAULT NULL;
  DECLARE l_found_txn_id VARCHAR(128) DEFAULT NULL;
--
  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
--
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
--
  SELECT userid INTO l_found_userid
  FROM user_table WHERE userid = p_userid
  FOR UPDATE;
--
  SELECT user_txn_id INTO l_found_txn_id
  FROM user_recent_transactions
  WHERE userid = p_userid AND user_txn_id = p_txnId;
--
  IF l_found_txn_id IS NOT NULL THEN
--
--  Txn has already happened
--
    SET l_status_byte = 46;
    SET l_status_string = CONCAT('Txn ', p_txnId, ' already happened');
--
  ELSEIF l_found_userid IS NOT NULL THEN
--
--  Update and report as STATUS_CREDIT_ADDED
--
    UPDATE user_table
    SET user_balance = user_balance + p_extra_credit
    WHERE userid = p_userid;
--
    INSERT INTO user_recent_transactions
      (userid, user_txn_id, txn_time, approved_amount, spent_amount, purpose)
    VALUES
      (p_userid, p_txnId, NOW(6), 0, p_extra_credit, 'Add Credit');
--
    CALL SendToKafka(p_userid, p_txnId);
--
--  Delete old TX records
--
    DELETE FROM user_recent_transactions
    WHERE userid = p_userid
    AND txn_time < DATE_ADD(NOW(6), INTERVAL -1 SECOND);
--
    SET l_status_byte = 56;
    SET l_status_string = CONCAT(p_extra_credit, ' added by Txn ', p_txnId);
--
  ELSE
--
--  No user found. Set STATUS_USER_DOESNT_EXIST
--
    SET l_status_byte = 50;
    SET l_status_string = CONCAT('User ', p_userid, ' does not exist');
--
  END IF;
--
  SELECT * FROM user_table WHERE userid = p_userid;
  SELECT * FROM user_usage_table WHERE userid = p_userid ORDER BY sessionid;
  SELECT l_status_byte AS l_status_byte, l_status_string AS l_status_string;
--
  COMMIT;
--
END//

DELIMITER ;
