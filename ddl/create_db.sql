CREATE DATABASE IF NOT EXISTS charglt;

USE charglt;

CREATE TABLE user_table
(userid                  BIGINT NOT NULL PRIMARY KEY
,user_last_seen          TIMESTAMP(6) NULL DEFAULT CURRENT_TIMESTAMP(6)
,user_softlock_sessionid BIGINT
,user_softlock_expiry    TIMESTAMP(6) NULL
,user_balance            BIGINT NOT NULL
,user_json_object        JSON
,user_json_cardid        BIGINT GENERATED ALWAYS AS
                           (CAST(JSON_UNQUOTE(JSON_EXTRACT(user_json_object, '$.loyaltySchemeNumber')) AS SIGNED)) STORED
) ENGINE=InnoDB;

CREATE INDEX ut_del ON user_table(user_last_seen);

CREATE INDEX ut_loyaltycard ON user_table(user_json_cardid);

CREATE TABLE user_usage_table
(userid           BIGINT NOT NULL
,allocated_amount BIGINT NOT NULL
,sessionid        BIGINT NOT NULL
,lastdate         TIMESTAMP(6) NOT NULL
,PRIMARY KEY (userid, sessionid)
) ENGINE=InnoDB;

CREATE INDEX ust_del_idx1 ON user_usage_table(lastdate);

CREATE INDEX uut_ix1 ON user_usage_table(userid, lastdate);

CREATE TABLE user_recent_transactions
(userid          BIGINT NOT NULL
,user_txn_id     VARCHAR(128) NOT NULL
,txn_time        TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6)
,sessionid       BIGINT
,approved_amount BIGINT
,spent_amount    BIGINT
,purpose         VARCHAR(128)
,PRIMARY KEY (userid, user_txn_id)
) ENGINE=InnoDB;

CREATE INDEX urt_del_idx ON user_recent_transactions(userid, txn_time, user_txn_id);

CREATE INDEX urt_del_idx3 ON user_recent_transactions(txn_time);


CREATE OR REPLACE VIEW current_locks AS
SELECT COUNT(*) how_many
FROM user_table
WHERE user_softlock_expiry IS NOT NULL;

CREATE OR REPLACE VIEW allocated_credit AS
SELECT SUM(allocated_amount) allocated_amount
FROM user_usage_table;

CREATE OR REPLACE VIEW users_sessions AS
SELECT userid, COUNT(*) how_many
FROM user_usage_table
GROUP BY userid;

CREATE OR REPLACE VIEW recent_activity_out AS
SELECT DATE_FORMAT(txn_time, '%Y-%m-%d %H:%i:00') txn_time
     , SUM(approved_amount * -1) approved_amount
     , SUM(spent_amount) spent_amount
     , COUNT(*) how_many
FROM user_recent_transactions
WHERE spent_amount <= 0
GROUP BY DATE_FORMAT(txn_time, '%Y-%m-%d %H:%i:00');

CREATE OR REPLACE VIEW recent_activity_in AS
SELECT DATE_FORMAT(txn_time, '%Y-%m-%d %H:%i:00') txn_time
     , SUM(approved_amount) approved_amount
     , SUM(spent_amount) spent_amount
     , COUNT(*) how_many
FROM user_recent_transactions
WHERE spent_amount > 0
GROUP BY DATE_FORMAT(txn_time, '%Y-%m-%d %H:%i:00');

CREATE OR REPLACE VIEW cluster_activity_by_users AS
SELECT userid, COUNT(*) how_many
FROM user_recent_transactions
GROUP BY userid;

CREATE OR REPLACE VIEW cluster_activity AS
SELECT DATE_FORMAT(txn_time, '%Y-%m-%d %H:%i:00') txn_time, COUNT(*) how_many
FROM user_recent_transactions
GROUP BY DATE_FORMAT(txn_time, '%Y-%m-%d %H:%i:00');

CREATE OR REPLACE VIEW last_cluster_activity AS
SELECT MAX(txn_time) txn_time
FROM user_recent_transactions;

CREATE OR REPLACE VIEW cluster_users AS
SELECT COUNT(*) how_many
FROM user_table;
