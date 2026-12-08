# mysql-charglt
MySQL implementation of [Charglt](https://github.com/srmadscience/voltdb-charglt), ported from [s2-charglt](https://github.com/srmadscience/s2-charglt).

It has the same basic functionality of charglt, but may be missing stuff - see TODO.

Far more documentation is available at the link above.

## See Also:

* [aerospike-charglt](https://github.com/srmadscience/aerospike-charglt)
* [lakebase-charglt](https://github.com/srmadscience/lakebase-charglt)
* [mariadb-charglt](https://github.com/srmadscience/mariadb-charglt)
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

## Sample results

Latencies are measured from when a request is created, so they include time spent waiting in a worker's
queue (up to 10 requests deep), not just the database call.

### AWS: RDS for MySQL

200,000 users, target 100 tpms, 60 second runs, December 2026. RDS for MySQL 8.4.13 on db.r7g.2xlarge
(8 vCPU, 64 GB), single-AZ, 400 GB gp3, default parameter group (`innodb_flush_log_at_trx_commit=1`,
`sync_binlog=1`, binlog on). The client was a c7g.2xlarge in the same availability zone (us-east-1a).

`ChargingDemoTransactions`:

| Workers | TPS | Median | 95th percentile | 99th percentile |
|---:|---:|---:|---:|---:|
| 1 | ~170 | 67ms | 80ms | 91ms |
| 4 | ~490 | 54ms | 97ms | 104ms |
| 8 | ~680 | 53ms | 128ms | 138ms |
| 16 | ~1,200 | 48ms | 137ms | 153ms |
| 32 | ~2,000 | 45ms | 142ms | 166ms |
| 64 | ~3,200 | 50ms | 153ms | 194ms |
| 128 | ~4,700 | 58ms | 177ms | 239ms |
| 256 | ~6,100 | 76ms | 232ms | 324ms |
| 512 | ~7,200 | 122ms | 367ms | 505ms |

`ChargingDemoKVStore` (latency of the lock call):

| Workers | TPS | Median | 95th percentile | 99th percentile |
|---:|---:|---:|---:|---:|
| 8 | ~870 | 43ms | 101ms | 110ms |
| 16 | ~1,400 | 40ms | 115ms | 128ms |
| 32 | ~2,200 | 38ms | 124ms | 147ms |
| 64 | ~3,700 | 42ms | 127ms | 165ms |

`CreateChargingDemoData` loads about 190 users per second, one call at a time.

Each call takes about 5-6ms, because every commit waits for two synchronous flushes to EBS in turn (the
InnoDB redo log, then the binlog). So throughput comes from concurrency: more workers let MySQL group more
commits into each flush. The storage wasn't the limit: it never went above about 1,600 write IOPS against
a 12,000 IOPS baseline, at about 1ms per write. At 512 workers, database CPU reached about 70% and
throughput was levelling off, so ~7,000 TPS is close to the peak for this instance size with full
durability. None of the runs needed a deadlock retry or had a failed call.

### Laptop: Docker Desktop

200,000 users, target 100 tpms, 30 second runs. One MySQL 8.4 container (default settings, `innodb_flush_log_at_trx_commit=1`)
in Docker Desktop on an 8 core Apple M2, with the client on the same machine.

`ChargingDemoTransactions`:

| Workers | TPS | Median | 95th percentile | 99th percentile |
|---:|---:|---:|---:|---:|
| 1 | ~2,700 | 4ms | 5ms | 7ms |
| 4 | ~5,800 | 4ms | 9ms | 14ms |
| 8 | ~7,300 | 4ms | 13ms | 17ms |
| 16 | ~8,900 | 6ms | 18ms | 26ms |
| 32 | ~9,300 | 9ms | 30ms | 43ms |
| 64 | ~9,200 | 16ms | 52ms | 71ms |

`ChargingDemoKVStore` (latency of the lock call):

| Workers | TPS | Median | 95th percentile | 99th percentile |
|---:|---:|---:|---:|---:|
| 8 | ~7,200 | 4ms | 13ms | 18ms |
| 16 | ~6,600 | 8ms | 24ms | 30ms |
| 32 | ~6,500 | 8ms | 38ms | 62ms |

`CreateChargingDemoData` loads about 1,000 users per second, one call at a time.

Throughput tops out at around 32 workers; past that, extra workers only add queueing latency. Docker
Desktop's virtual disk doesn't make commits wait for a real flush, which is why single calls are so much
faster here than on RDS. None of the runs needed a deadlock retry.

### Notes

`ChargingDemoTransactions` makes one `ReportQuotaUsage` call per transaction. `ChargingDemoKVStore` locks a
user, then updates them on a later visit, with a 100 byte JSON payload and 50% delta updates.

All of these runs exit with status 1, because the 100 tpms target is more than either setup can do.

## Differences from s2-charglt

* The procedures lock the user's row with `SELECT ... FOR UPDATE` before checking it, so two
  sessions can't both act on the same user at once.
* The procedures run at READ COMMITTED. Under MySQL's default REPEATABLE READ, gap locks from the range
  deletes deadlock sessions working on different users. Workers retry a call up to 3 times if it is picked
  as a deadlock victim, and log and count any other failure instead of dying.
* Requests are spread across workers by user id. s2-charglt sent every request to the same worker.
* The key-value benchmark marks a user's request as finished when it completes. Previously a user stayed
  "in flight" forever after their first lock, so almost no updates were done.
* `user_json_cardid` is a stored generated `BIGINT` column, extracted from
  `user_json_object.loyaltySchemeNumber` and indexed.
* MySQL can't write to Kafka from SQL, so `SendToKafka` is a stub that does nothing and there is no
  `send_to_kafka.sql`. To stream transactions to Kafka, use change data capture (for example Debezium)
  on `user_recent_transactions`.

## TODO

* I have yet to implement [ShowCurrentAllocations__promBL](https://github.com/srmadscience/voltdb-charglt/blob/master/ddl/create_db.sql#L144), which is used for running totals.

## Status

While this is fine to play with, it's not a fair representation of MySQL at the moment.
