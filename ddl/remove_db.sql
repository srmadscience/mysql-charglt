USE charglt;

DROP PROCEDURE IF EXISTS GetUsersWithMultipleSessions;
DROP PROCEDURE IF EXISTS showTransactions;
DROP PROCEDURE IF EXISTS GetUser;
DROP PROCEDURE IF EXISTS GetAndLockUser;
DROP PROCEDURE IF EXISTS UpdateLockedUser;
DROP PROCEDURE IF EXISTS UpsertUser;
DROP PROCEDURE IF EXISTS DelUser;
DROP PROCEDURE IF EXISTS ReportQuotaUsage;
DROP PROCEDURE IF EXISTS AddCredit;
DROP PROCEDURE IF EXISTS SendToKafka;

DROP VIEW IF EXISTS current_locks;
DROP VIEW IF EXISTS allocated_credit;
DROP VIEW IF EXISTS users_sessions;
DROP VIEW IF EXISTS recent_activity_out;
DROP VIEW IF EXISTS recent_activity_in;
DROP VIEW IF EXISTS cluster_activity_by_users;
DROP VIEW IF EXISTS cluster_activity;
DROP VIEW IF EXISTS last_cluster_activity;
DROP VIEW IF EXISTS cluster_users;

DROP TABLE IF EXISTS user_table;
DROP TABLE IF EXISTS user_usage_table;
DROP TABLE IF EXISTS user_recent_transactions;
