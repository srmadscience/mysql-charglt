# mysql-charglt
MySQL implementation of [Charglt](https://github.com/srmadscience/voltdb-charglt), ported from [s2-charglt](https://github.com/srmadscience/s2-charglt).

It has the same basic functionality of charglt, but may be missing stuff - see TODO.

Far more documentation is available at the link above.

## See Also:

* [aerospike-charglt](https://github.com/srmadscience/aerospike-charglt)
* [lakebase-charglt](https://github.com/srmadscience/lakebase-charglt)
* [mongodb-charglt](https://github.com/srmadscience/mongodb-charglt)
* [oracle-charglt](https://github.com/srmadscience/oracle-charglt)
* [postgres-charglt](https://github.com/srmadscience/postgres-charglt)
* [redis-charglt](https://github.com/srmadscience/redis-charglt)
* [s2-charglt](https://github.com/srmadscience/s2-charglt)
* [voltdb-charglt](https://github.com/srmadscience/voltdb-charglt)

## Requirements

* MySQL 8.0.19 or later (tested on 8.4)
* Java 21 and Maven

To try it locally with Docker:

```
docker run -d --name charglt-mysql -e MYSQL_ROOT_PASSWORD=charglt -p 3306:3306 mysql:8.4
```

## Installation

1. Run [create_db.sql](ddl/create_db.sql). It creates the 'charglt' database, tables and views.
2. Run [create_procs.sql](ddl/create_procs.sql)
```
mysql -h 127.0.0.1 -u root -p < ddl/create_db.sql
mysql -h 127.0.0.1 -u root -p < ddl/create_procs.sql
```
3. Create 'X' users by running CreateChargingDemoData with:
```
127.0.0.1 100000 10 1000 root charglt
```
   ... which is hostname, usercount, transactions-per-ms, max initial credit, user, password

4. Then run ChargingDemoTransactions with:

```
127.0.0.1 100000 10 120 30 root charglt 4
```
   ... which is hostname, usercount, transactions-per-ms, duration seconds, query seconds, user, password, workercount

   (It exits with status 1 if it reaches less than 90% of the requested TPS.)

5. ...or the Key Value store demo (ChargingDemoKVStore) with:
```
127.0.0.1 100 1 60 15 100 50 root charglt 4
```
   ... which is hostname, usercount, transactions-per-ms, duration seconds, query seconds, JSON size, delta proportion (%), user, password, workercount

[remove_db.sql](ddl/remove_db.sql) drops everything again.

### Connection settings

These environment variables override the command line arguments:

| Variable      | Meaning                     |
|---------------|-----------------------------|
| `DB_HOST`     | hostname                    |
| `DB_PORT`     | port, defaults to 3306      |
| `DB_USER`     | user                        |
| `DB_PASSWORD` | password                    |

### Tests

`DDLTest` calls each stored procedure and checks its status codes. It needs a loaded
`charglt` database and connects to `127.0.0.1` as `root`/`charglt` unless the variables above are set:

```
DB_PORT=3306 mvn test
```

## Differences from s2-charglt

* The procedures lock the user's row with `SELECT ... FOR UPDATE` before checking it, so two
  sessions can't both act on the same user at once.
* `user_json_cardid` is a stored generated `BIGINT` column, extracted from
  `user_json_object.loyaltySchemeNumber` and indexed.
* MySQL can't write to Kafka from SQL, so `SendToKafka` is a stub that does nothing and there is no
  `send_to_kafka.sql`. To stream transactions to Kafka, use change data capture (for example Debezium)
  on `user_recent_transactions`.

## TODO

* I have yet to implement [ShowCurrentAllocations__promBL](https://github.com/srmadscience/voltdb-charglt/blob/master/ddl/create_db.sql#L144), which is used for running totals.
* This runs either using a single thread doing sync calls, or with multiple worker threads. I have yet to do scaled test of the latter.

## Status

While this is fine to play with, it's not a fair representation of MySQL at the moment.
