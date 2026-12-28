# 7. Time Travel and cloning

Recover data that was changed or dropped by mistake, and make clones that do not copy the data.

## At a glance

```text
past ──────────●──────────────●────────▶ now
         before UPDATE   after UPDATE
              └ read and restore with BEFORE(STATEMENT => query ID)
```

Micro-partitions are never modified. A change writes new partitions and keeps the old ones for the retention period. Time Travel and cloning both rely on this.

| Feature | What it does |
|---|---|
| `AT` / `BEFORE` | Reads data as of a past moment |
| `UNDROP` | Restores a dropped table, schema, or database |
| `CLONE` | Creates a new object that points to the same partitions as the original |

## 7-1. Make a mistake and read the past data (BEFORE)

Set every balance to 0 with an `UPDATE` that has no `WHERE`, then read the data from just before the mistake and restore the table.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
CREATE OR REPLACE SCHEMA HS_DB.RECOVERY;
CREATE OR REPLACE TABLE RECOVERY.accounts (id INT, owner VARCHAR, balance INT) DATA_RETENTION_TIME_IN_DAYS = 1;  -- keep history for 1 day
INSERT INTO RECOVERY.accounts VALUES (1,'Mina',1000), (2,'Jun',2000), (3,'Sora',3000);
UPDATE RECOVERY.accounts SET balance = 0;      -- mistake: no WHERE clause
SET bad_query = LAST_QUERY_ID();               -- save the ID of that UPDATE in a session variable
SELECT * FROM RECOVERY.accounts ORDER BY id;   -- now: all 0
SELECT * FROM RECOVERY.accounts BEFORE(STATEMENT => $bad_query) ORDER BY id;  -- just before the UPDATE
-- Restore by overwriting the table with its past data
INSERT OVERWRITE INTO RECOVERY.accounts SELECT * FROM RECOVERY.accounts BEFORE(STATEMENT => $bad_query);
SELECT * FROM RECOVERY.accounts ORDER BY id;
SQL
```

**Output**

```text
CREATE OR REPLACE SCHEMA HS_DB.RECOVERY;
+---------------------------------------+
| status                                |
|---------------------------------------|
| Schema RECOVERY successfully created. |
+---------------------------------------+
CREATE OR REPLACE TABLE RECOVERY.accounts (id INT, owner VARCHAR, balance INT) DATA_RETENTION_TIME_IN_DAYS = 1;
+--------------------------------------+
| status                               |
|--------------------------------------|
| Table ACCOUNTS successfully created. |
+--------------------------------------+
INSERT INTO RECOVERY.accounts VALUES (1,'Mina',1000), (2,'Jun',2000), (3,'Sora',3000);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 3                       |
+-------------------------+
UPDATE RECOVERY.accounts SET balance = 0;
+--------------------------------------------------------------+
| number of rows updated | number of multi-joined rows updated |
|------------------------+-------------------------------------|
| 3                      | 0                                   |
+--------------------------------------------------------------+
SET bad_query = LAST_QUERY_ID();
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT * FROM RECOVERY.accounts ORDER BY id;
+----------------------+
| ID | OWNER | BALANCE |
|----+-------+---------|
| 1  | Mina  | 0       |
| 2  | Jun   | 0       |
| 3  | Sora  | 0       |
+----------------------+
SELECT * FROM RECOVERY.accounts BEFORE(STATEMENT => $bad_query) ORDER BY id;
+----------------------+
| ID | OWNER | BALANCE |
|----+-------+---------|
| 1  | Mina  | 1000    |
| 2  | Jun   | 2000    |
| 3  | Sora  | 3000    |
+----------------------+
INSERT OVERWRITE INTO RECOVERY.accounts SELECT * FROM RECOVERY.accounts BEFORE(STATEMENT => $bad_query);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 3                       |
+-------------------------+
SELECT * FROM RECOVERY.accounts ORDER BY id;
+----------------------+
| ID | OWNER | BALANCE |
|----+-------+---------|
| 1  | Mina  | 1000    |
| 2  | Jun   | 2000    |
| 3  | Sora  | 3000    |
+----------------------+
```

**Explanation**

The table went back to its state just before the `UPDATE`, without a backup. Query IDs are also listed under Query History in Snowsight. To choose a time instead, use `AT(OFFSET => -300)` (300 seconds ago) or `AT(TIMESTAMP => ...)`.

## 7-2. Restore a dropped table (UNDROP)

Drop a table, bring it back with `UNDROP`, and check that its data is still there.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname RECOVERY -i <<'SQL'
DROP TABLE accounts;
SHOW TABLES HISTORY LIKE 'ACCOUNTS' ->> SELECT "name", "dropped_on" FROM $1;  -- HISTORY : include dropped tables
UNDROP TABLE accounts;
SELECT COUNT(*) AS restored_rows FROM accounts;
SQL
```

**Output**

```text
DROP TABLE accounts;
+--------------------------------+
| status                         |
|--------------------------------|
| ACCOUNTS successfully dropped. |
+--------------------------------+
SHOW TABLES HISTORY LIKE 'ACCOUNTS' ->> SELECT "name", "dropped_on" FROM $1;
+---------------------------------------------+
| name     | dropped_on                       |
|----------+----------------------------------|
| ACCOUNTS | 2026-12-25 23:31:00.684000-08:00 |
+---------------------------------------------+
UNDROP TABLE accounts;
+---------------------------------------+
| status                                |
|---------------------------------------|
| Table ACCOUNTS successfully restored. |
+---------------------------------------+
SELECT COUNT(*) AS restored_rows FROM accounts;
+---------------+
| RESTORED_ROWS |
|---------------|
| 3             |
+---------------+
```

**Explanation**

A value in `dropped_on` means that the table was dropped but can still be restored. If a new table already uses the same name, `UNDROP` fails, so rename the new table first.

## 7-3. Zero-copy clone (CLONE)

Make a 6-million-row table by full copy and by cloning, compare the times, and check that changing the clone leaves the original alone.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname RECOVERY -i <<'SQL'
-- Prepare a table with 6 million rows for comparison
CREATE OR REPLACE TABLE lineitem AS SELECT * FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF1.LINEITEM;
CREATE OR REPLACE TABLE lineitem_dev CLONE lineitem;    -- clone
-- Delete from the clone only
DELETE FROM lineitem_dev WHERE l_returnflag = 'R';
SELECT (SELECT COUNT(*) FROM lineitem) AS original, (SELECT COUNT(*) FROM lineitem_dev) AS clone;
-- Run time of the two operations
SELECT IFF(query_text ILIKE '%CLONE%', 'clone', 'full copy') AS method, total_elapsed_time AS ms
FROM TABLE(HS_DB.INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION())
WHERE query_text ILIKE 'CREATE OR REPLACE TABLE lineitem%' ORDER BY start_time;
SQL
```

**Output**

```text
CREATE OR REPLACE TABLE lineitem AS SELECT * FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF1.LINEITEM;
+--------------------------------------+
| status                               |
|--------------------------------------|
| Table LINEITEM successfully created. |
+--------------------------------------+
CREATE OR REPLACE TABLE lineitem_dev CLONE lineitem;
+------------------------------------------+
| status                                   |
|------------------------------------------|
| Table LINEITEM_DEV successfully created. |
+------------------------------------------+
DELETE FROM lineitem_dev WHERE l_returnflag = 'R';
+------------------------+
| number of rows deleted |
|------------------------|
| 1478870                |
+------------------------+
SELECT (SELECT COUNT(*) FROM lineitem) AS original, (SELECT COUNT(*) FROM lineitem_dev) AS clone;
+--------------------+
| ORIGINAL | CLONE   |
|----------+---------|
| 6001215  | 4522345 |
+--------------------+
SELECT IFF(query_text ILIKE '%CLONE%', 'clone', 'full copy') AS method, total_elapsed_time AS ms
FROM TABLE(HS_DB.INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION())
WHERE query_text ILIKE 'CREATE OR REPLACE TABLE lineitem%' ORDER BY start_time;
+------------------+
| METHOD    | MS   |
|-----------+------|
| full copy | 7380 |
| clone     | 2439 |
+------------------+
```

**Explanation**

A clone points to the same partitions instead of copying them. It is quick even for large tables and uses almost no extra storage at first. Deleting from the clone did not change the original. Only data changed after cloning is stored, and billed, separately.

## 7-4. Clone a whole schema as of a past moment (CLONE + AT)

Empty one table, clone the whole schema as of the moment before that, and check that the clone contains the earlier data.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
SET before_change = CURRENT_TIMESTAMP();   -- remember the current time
CALL SYSTEM$WAIT(2);                       -- wait 2 seconds
TRUNCATE TABLE RECOVERY.accounts;          -- empty the table
-- Clone the whole schema as it was before the table was emptied
CREATE OR REPLACE SCHEMA HS_DB.RECOVERY_DEV CLONE HS_DB.RECOVERY AT(TIMESTAMP => $before_change);
SELECT (SELECT COUNT(*) FROM RECOVERY.accounts) AS current_rows, (SELECT COUNT(*) FROM RECOVERY_DEV.accounts) AS cloned_rows;
SHOW TABLES IN SCHEMA HS_DB.RECOVERY_DEV ->> SELECT "name" FROM $1;
SQL
```

**Output**

```text
SET before_change = CURRENT_TIMESTAMP();
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
CALL SYSTEM$WAIT(2);
+------------------+
| SYSTEM$WAIT      |
|------------------|
| waited 2 seconds |
+------------------+
TRUNCATE TABLE RECOVERY.accounts;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
CREATE OR REPLACE SCHEMA HS_DB.RECOVERY_DEV CLONE HS_DB.RECOVERY AT(TIMESTAMP => $before_change);
+-------------------------------------------+
| status                                    |
|-------------------------------------------|
| Schema RECOVERY_DEV successfully created. |
+-------------------------------------------+
SELECT (SELECT COUNT(*) FROM RECOVERY.accounts) AS current_rows, (SELECT COUNT(*) FROM RECOVERY_DEV.accounts) AS cloned_rows;
+----------------------------+
| CURRENT_ROWS | CLONED_ROWS |
|--------------+-------------|
| 0            | 3           |
+----------------------------+
SHOW TABLES IN SCHEMA HS_DB.RECOVERY_DEV ->> SELECT "name" FROM $1;
+--------------+
| name         |
|--------------|
| ACCOUNTS     |
| LINEITEM     |
| LINEITEM_DEV |
+--------------+
```

**Explanation**

The current table is empty, but the clone has 3 rows. All three tables in the schema were cloned at once.

Use this to create a development environment identical to production, or a restore point before a large change. Databases can be cloned the same way.

---

[Previous](06-storage-performance.md) | [Contents](README.md) | [Next](08-access-control.md)
