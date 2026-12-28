# 2. Warehouses (compute)

Create a warehouse for the lab and see how automatic start, automatic stop, and resizing work.

## At a glance

```text
SUSPENDED ──(query that reads data)──▶ STARTED ──(60 s without queries)──▶ SUSPENDED
 no charge                             billed per second (at least 60 s per start)
```

| Design option | How | Problem it solves |
|---|---|---|
| Scale up | Larger size (XSMALL → MEDIUM) | One query is large and slow |
| Scale out | More clusters (multi-cluster) | Many users at once, so queries wait |
| Separate | One warehouse per purpose | Loading slows down reporting |

For standard warehouses, each size up doubles the credits per hour. On generation 1, XSMALL uses 1, SMALL uses 2, and MEDIUM uses 4. Rates differ by generation and region, so scenario 10 checks actual usage.

## 2-1. Create a warehouse

Create `HS_WH`, a warehouse just for this lab, in the smallest size, and check that it starts out suspended.

**Input**

```bash
snow sql -i <<'SQL'
CREATE OR REPLACE WAREHOUSE HS_WH
  WAREHOUSE_TYPE = STANDARD
  WAREHOUSE_SIZE = XSMALL
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;
-- WAREHOUSE_TYPE = STANDARD  : standard type. In this account, omitting it creates an Adaptive warehouse
-- WAREHOUSE_SIZE = XSMALL    : smallest size
-- AUTO_SUSPEND = 60          : suspend after 60 seconds without queries
-- AUTO_RESUME = TRUE         : start automatically when a query arrives
-- INITIALLY_SUSPENDED = TRUE : do not start on creation (the default is to start)

USE WAREHOUSE COMPUTE_WH;
-- Switch to another warehouse so that the status SELECT does not wake HS_WH

SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state", "size", "auto_suspend", "type", "generation" FROM $1;
SQL
```

**Output**

```text
CREATE OR REPLACE WAREHOUSE HS_WH
  WAREHOUSE_TYPE = STANDARD
  WAREHOUSE_SIZE = XSMALL
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;
+---------------------------------------+
| status                                |
|---------------------------------------|
| Warehouse HS_WH successfully created. |
+---------------------------------------+
USE WAREHOUSE COMPUTE_WH;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state", "size", "auto_suspend", "type", "generation" FROM $1;
+--------------------------------------------------------------------+
| name  | state     | size    | auto_suspend | type     | generation |
|-------+-----------+---------+--------------+----------+------------|
| HS_WH | SUSPENDED | X-Small | 60           | STANDARD | 2          |
+--------------------------------------------------------------------+
```

**Explanation**

The warehouse exists but is `SUSPENDED`, so it costs nothing yet.

Always write `WAREHOUSE_TYPE = STANDARD`. The [documentation](https://docs.snowflake.com/en/sql-reference/sql/create-warehouse) lists `STANDARD` as the default, but in this account omitting it created an `ADAPTIVE` warehouse. In an [Adaptive](https://docs.snowflake.com/en/user-guide/warehouses-adaptive) warehouse Snowflake adjusts resources automatically, so it cannot be given a size or suspended by hand. The standard type is better for learning the basics.

A new warehouse immediately becomes the current warehouse of the session. `->> SELECT` also needs a warehouse, so the session switches to `COMPUTE_WH` before checking the state.

The built-in `COMPUTE_WH` has `auto_suspend` set to 600 seconds, so a single query keeps it on for another 10 minutes. The rest of this lab mostly uses `HS_WH`, which stops after 60 seconds.

## 2-2. A query that does not start the warehouse

Query values that are already in the metadata, such as a row count and date range, and check that the answer comes back with the warehouse still suspended.

**Input**

```bash
# --warehouse : use HS_WH instead of the connection's default warehouse
snow sql --warehouse HS_WH -i <<'SQL'
SELECT COUNT(*) AS cnt, MIN(o_orderdate) AS first_day, MAX(o_orderdate) AS last_day
FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF1.ORDERS;
-- COUNT(*) and MIN/MAX without a filter can be answered from metadata alone

USE WAREHOUSE COMPUTE_WH;

SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state" FROM $1;
SQL
```

**Output**

```text
SELECT COUNT(*) AS cnt, MIN(o_orderdate) AS first_day, MAX(o_orderdate) AS last_day
FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF1.ORDERS;
+-----------------------------------+
| CNT     | FIRST_DAY  | LAST_DAY   |
|---------+------------+------------|
| 1500000 | 1992-01-01 | 1998-08-02 |
+-----------------------------------+
USE WAREHOUSE COMPUTE_WH;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state" FROM $1;
+-------------------+
| name  | state     |
|-------+-----------|
| HS_WH | SUSPENDED |
+-------------------+
```

**Explanation**

The query returned the count and date range of 1.5 million rows, and `HS_WH` is still `SUSPENDED`. These values are already in the metadata, so no warehouse is needed.

## 2-3. Automatic start

Run a query that has to read table data, and check that the suspended warehouse starts by itself.

**Input**

```bash
snow sql --warehouse HS_WH -i <<'SQL'
ALTER SESSION SET USE_CACHED_RESULT = FALSE;
-- Turn off result reuse, in case the same query was run before (6-4)

SELECT c_mktsegment AS segment, ROUND(AVG(c_acctbal), 2) AS avg_balance
FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF1.CUSTOMER GROUP BY 1 ORDER BY 1;
-- Average balance per customer segment: this query must read table data

USE WAREHOUSE COMPUTE_WH;

SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state" FROM $1;
SQL
```

**Output**

```text
ALTER SESSION SET USE_CACHED_RESULT = FALSE;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT c_mktsegment AS segment, ROUND(AVG(c_acctbal), 2) AS avg_balance
FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF1.CUSTOMER GROUP BY 1 ORDER BY 1;
+--------------------------+
| SEGMENT    | AVG_BALANCE |
|------------+-------------|
| AUTOMOBILE | 4499.42     |
| BUILDING   | 4508.28     |
| FURNITURE  | 4480.08     |
| HOUSEHOLD  | 4500.76     |
| MACHINERY  | 4488.93     |
+--------------------------+
USE WAREHOUSE COMPUTE_WH;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state" FROM $1;
+-----------------+
| name  | state   |
|-------+---------|
| HS_WH | STARTED |
+-----------------+
```

**Explanation**

The state is `STARTED` even though no start command was given. This is `AUTO_RESUME`. `GROUP BY 1` means the first column.

## 2-4. Does a larger size run faster?

Run the same query over 600 million rows twice on XSMALL and twice on MEDIUM. The first run fills the local cache of the warehouse, so the second runs can be compared under the same conditions.

**Input**

```bash
snow sql --warehouse HS_WH -i <<'SQL'
ALTER SESSION SET USE_CACHED_RESULT = FALSE;
-- Compute every time instead of reusing earlier results

SELECT /* xsmall-1 */ l_returnflag, SUM(l_quantity) AS qty, COUNT(DISTINCT l_partkey) AS parts FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF100.LINEITEM GROUP BY 1 ORDER BY 1;

SELECT /* xsmall-2 */ l_returnflag, SUM(l_quantity) AS qty, COUNT(DISTINCT l_partkey) AS parts FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF100.LINEITEM GROUP BY 1 ORDER BY 1;
-- The two statements above: run twice on XSMALL

ALTER WAREHOUSE HS_WH SET WAREHOUSE_SIZE = MEDIUM WAIT_FOR_COMPLETION = TRUE;
-- Resize to MEDIUM. WAIT_FOR_COMPLETION : wait until the new servers are ready

SELECT /* medium-1 */ l_returnflag, SUM(l_quantity) AS qty, COUNT(DISTINCT l_partkey) AS parts FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF100.LINEITEM GROUP BY 1 ORDER BY 1;

SELECT /* medium-2 */ l_returnflag, SUM(l_quantity) AS qty, COUNT(DISTINCT l_partkey) AS parts FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF100.LINEITEM GROUP BY 1 ORDER BY 1;

ALTER WAREHOUSE HS_WH SET WAREHOUSE_SIZE = XSMALL;
-- Back to the original size

SELECT warehouse_size, start_time::TIME(0) AS started, ROUND(execution_time/1000, 1) AS exec_sec
FROM TABLE(SNOWFLAKE.INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION())
WHERE query_text ILIKE 'SELECT%TPCH_SF100.LINEITEM%' AND warehouse_size IS NOT NULL ORDER BY start_time;
-- Compare run times using this session's query history
SQL
```

**Output**

```text
ALTER SESSION SET USE_CACHED_RESULT = FALSE;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT  l_returnflag, SUM(l_quantity) AS qty, COUNT(DISTINCT l_partkey) AS parts FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF100.LINEITEM GROUP BY 1 ORDER BY 1;
+-----------------------------------------+
| L_RETURNFLAG | QTY           | PARTS    |
|--------------+---------------+----------|
| A            | 3775127758.00 | 19992493 |
| N            | 7749976481.00 | 19999998 |
| R            | 3775724970.00 | 19992532 |
+-----------------------------------------+
SELECT  l_returnflag, SUM(l_quantity) AS qty, COUNT(DISTINCT l_partkey) AS parts FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF100.LINEITEM GROUP BY 1 ORDER BY 1;
+-----------------------------------------+
| L_RETURNFLAG | QTY           | PARTS    |
|--------------+---------------+----------|
| A            | 3775127758.00 | 19992493 |
| N            | 7749976481.00 | 19999998 |
| R            | 3775724970.00 | 19992532 |
+-----------------------------------------+
ALTER WAREHOUSE HS_WH SET WAREHOUSE_SIZE = MEDIUM WAIT_FOR_COMPLETION = TRUE;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT  l_returnflag, SUM(l_quantity) AS qty, COUNT(DISTINCT l_partkey) AS parts FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF100.LINEITEM GROUP BY 1 ORDER BY 1;
+-----------------------------------------+
| L_RETURNFLAG | QTY           | PARTS    |
|--------------+---------------+----------|
| A            | 3775127758.00 | 19992493 |
| N            | 7749976481.00 | 19999998 |
| R            | 3775724970.00 | 19992532 |
+-----------------------------------------+
SELECT  l_returnflag, SUM(l_quantity) AS qty, COUNT(DISTINCT l_partkey) AS parts FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF100.LINEITEM GROUP BY 1 ORDER BY 1;
+-----------------------------------------+
| L_RETURNFLAG | QTY           | PARTS    |
|--------------+---------------+----------|
| A            | 3775127758.00 | 19992493 |
| N            | 7749976481.00 | 19999998 |
| R            | 3775724970.00 | 19992532 |
+-----------------------------------------+
ALTER WAREHOUSE HS_WH SET WAREHOUSE_SIZE = XSMALL;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT warehouse_size, start_time::TIME(0) AS started, ROUND(execution_time/1000, 1) AS exec_sec
FROM TABLE(SNOWFLAKE.INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION())
WHERE query_text ILIKE 'SELECT%TPCH_SF100.LINEITEM%' AND warehouse_size IS NOT NULL ORDER BY start_time;
+--------------------------------------+
| WAREHOUSE_SIZE | STARTED  | EXEC_SEC |
|----------------+----------+----------|
| X-Small        | 23:29:43 | 13.3     |
| X-Small        | 23:29:56 | 12.2     |
| Medium         | 23:30:10 | 3.0      |
| Medium         | 23:30:14 | 2.8      |
+--------------------------------------+
```

**Explanation**

Comparing the second runs, XSMALL took 12.2 seconds and MEDIUM took 2.8 seconds, about 4.4 times faster. A standard MEDIUM uses 4 times the credits per hour of an XSMALL. When speed grows in line with size, as it did here, the cost for the running time is about the same. However, starting or enlarging a warehouse is billed for at least 60 seconds, so for a few short queries the larger size costs more.

A larger size does not always help. Small queries have little work to divide.

## 2-5. Suspend by hand

Turn the warehouse off without waiting for the automatic stop, and check that its state changed.

**Input**

```bash
snow sql -i <<'SQL'
ALTER WAREHOUSE HS_WH SUSPEND;
-- Suspend now instead of waiting 60 seconds

SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state", "size" FROM $1;
SQL
```

**Output**

```text
ALTER WAREHOUSE HS_WH SUSPEND;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state", "size" FROM $1;
+-----------------------------+
| name  | state     | size    |
|-------+-----------+---------|
| HS_WH | SUSPENDED | X-Small |
+-----------------------------+
```

**Explanation**

Suspending also clears the local cache. If `AUTO_SUSPEND` is too short, the cache is lost often and each start is billed for at least 60 seconds. Stored data is not affected.

---

[Previous](01-architecture.md) | [Contents](README.md) | [Next](03-database-design.md)
