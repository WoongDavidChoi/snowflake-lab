# 6. Storage and performance

Store the same data in two different orders, and see how Snowflake is fast without indexes: pruning and caching.

## Key points

Snowflake makes queries fast without you defining indexes or partitions.

- **Automatic partitioning and pruning**: tables are split into small partitions automatically, and queries skip the partitions they do not need. Loading data in the order of a frequently filtered column (usually a date) lets queries skip more.
- **Result cache**: query results are kept for 24 hours. If the underlying data has not changed, repeating the same `SELECT` returns the saved result without recomputing it.

## At a glance

```text
Stored in date order                     Stored in random order
[1992] [1993] [1994] ... [1998]          [92~98] [92~98] [92~98] ...
          ▲ reads only this partition      ▲ reads every partition
```

Tables are split automatically into **micro-partitions** (50–500 MB before compression). Snowflake records the minimum and maximum of each column per partition and skips partitions that cannot match the filter. This is called **pruning**.

| Cache | Where | Effect | Step |
|---|---|---|---|
| Metadata | Cloud services | Answers COUNT and similar without reading data | 2-2 |
| Result cache | Cloud services | Reuses the result of the same query for 24 hours | 6-4 |
| Local cache | Warehouse disk | Reads less from storage again | 2-4 |

## 6-1. Two tables that differ only in storage order

Store 15 million orders twice, once in date order and once in random order. The next steps compare them.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
CREATE OR REPLACE SCHEMA HS_DB.PERF;

CREATE OR REPLACE TABLE PERF.orders_sorted AS
  SELECT * FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF10.ORDERS ORDER BY o_orderdate;
-- Store 15 million orders in date order

CREATE OR REPLACE TABLE PERF.orders_random AS
  SELECT * FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF10.ORDERS ORDER BY RANDOM();
-- Store the same data in random order

SHOW TABLES IN SCHEMA PERF ->> SELECT "name", "rows", ROUND("bytes"/1024/1024) AS mb FROM $1;
SQL
```

**Output**

```text
CREATE OR REPLACE SCHEMA HS_DB.PERF;
+-----------------------------------+
| status                            |
|-----------------------------------|
| Schema PERF successfully created. |
+-----------------------------------+
CREATE OR REPLACE TABLE PERF.orders_sorted AS
  SELECT * FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF10.ORDERS ORDER BY o_orderdate;
+-------------------------------------------+
| status                                    |
|-------------------------------------------|
| Table ORDERS_SORTED successfully created. |
+-------------------------------------------+
CREATE OR REPLACE TABLE PERF.orders_random AS
  SELECT * FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF10.ORDERS ORDER BY RANDOM();
+-------------------------------------------+
| status                                    |
|-------------------------------------------|
| Table ORDERS_RANDOM successfully created. |
+-------------------------------------------+
SHOW TABLES IN SCHEMA PERF ->> SELECT "name", "rows", ROUND("bytes"/1024/1024) AS mb FROM $1;
+--------------------------------+
| name          | rows     | MB  |
|---------------+----------+-----|
| ORDERS_RANDOM | 15000000 | 371 |
| ORDERS_SORTED | 15000000 | 354 |
+--------------------------------+
```

**Explanation**

The rows are the same, but the sizes differ slightly, because similar values stored together compress better. The random table was made only to show the difference. In practice, data is stored in the order it arrives, which is usually by time.

## 6-2. Compare pruning

Query one month, March 1995, and compare how many partitions were read.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname PERF -i <<'SQL'
SELECT COUNT(*) AS cnt, SUM(o_totalprice) AS total FROM orders_sorted
WHERE o_orderdate BETWEEN '1995-03-01' AND '1995-03-31';

SELECT 'sorted' AS tbl, operator_statistics:pruning.partitions_scanned AS scanned, operator_statistics:pruning.partitions_total AS total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID())) WHERE operator_type = 'TableScan';
-- GET_QUERY_OPERATOR_STATS : per-step statistics of a finished query.  LAST_QUERY_ID() : the previous query

SELECT COUNT(*) AS cnt, SUM(o_totalprice) AS total FROM orders_random
WHERE o_orderdate BETWEEN '1995-03-01' AND '1995-03-31';

SELECT 'random' AS tbl, operator_statistics:pruning.partitions_scanned AS scanned, operator_statistics:pruning.partitions_total AS total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID())) WHERE operator_type = 'TableScan';
SQL
```

**Output**

```text
SELECT COUNT(*) AS cnt, SUM(o_totalprice) AS total FROM orders_sorted
WHERE o_orderdate BETWEEN '1995-03-01' AND '1995-03-31';
+-------------------------+
| CNT    | TOTAL          |
|--------+----------------|
| 193719 | 29289198601.35 |
+-------------------------+
SELECT 'sorted' AS tbl, operator_statistics:pruning.partitions_scanned AS scanned, operator_statistics:pruning.partitions_total AS total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID())) WHERE operator_type = 'TableScan';
+--------------------------+
| TBL    | SCANNED | TOTAL |
|--------+---------+-------|
| sorted | 1       | 16    |
+--------------------------+
SELECT COUNT(*) AS cnt, SUM(o_totalprice) AS total FROM orders_random
WHERE o_orderdate BETWEEN '1995-03-01' AND '1995-03-31';
+-------------------------+
| CNT    | TOTAL          |
|--------+----------------|
| 193719 | 29289198601.35 |
+-------------------------+
SELECT 'random' AS tbl, operator_statistics:pruning.partitions_scanned AS scanned, operator_statistics:pruning.partitions_total AS total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID())) WHERE operator_type = 'TableScan';
+--------------------------+
| TBL    | SCANNED | TOTAL |
|--------+---------+-------|
| random | 16      | 16    |
+--------------------------+
```

**Explanation**

The results are the same, but the sorted table read 1 of 16 partitions and the random table read all 16. The larger the table, the more this difference matters for speed and cost.

The most basic performance design is to load data in the order of the column used most often in `WHERE`, usually a date.

## 6-3. Measure how well a table is sorted

Measure how much the date ranges of the partitions overlap, which explains the difference seen in 6-2.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname PERF -i <<'SQL'
SELECT 'sorted' AS tbl, PARSE_JSON(SYSTEM$CLUSTERING_INFORMATION('orders_sorted', '(o_orderdate)')):average_depth AS depth
UNION ALL
SELECT 'random', PARSE_JSON(SYSTEM$CLUSTERING_INFORMATION('orders_random', '(o_orderdate)')):average_depth;
-- average_depth : how many partitions overlap for the same values, on average. Closer to 1 is better
SQL
```

**Output**

```text
SELECT 'sorted' AS tbl, PARSE_JSON(SYSTEM$CLUSTERING_INFORMATION('orders_sorted', '(o_orderdate)')):average_depth AS depth
UNION ALL
SELECT 'random', PARSE_JSON(SYSTEM$CLUSTERING_INFORMATION('orders_random', '(o_orderdate)')):average_depth;
+----------------+
| TBL    | DEPTH |
|--------+-------|
| sorted | 2     |
| random | 16    |
+----------------+
```

**Explanation**

The random table has a depth of 16: the date ranges of all 16 partitions overlap, so none can be skipped.

If a very large table (usually several TB) loses its order, `ALTER TABLE ... CLUSTER BY (column)` lets Snowflake keep it sorted. Sorting again uses credits, so it is not worth it for small tables.

## 6-4. Result cache

Run exactly the same query twice in a row, and compare the run time and the amount of data read.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname PERF -i <<'SQL'
SELECT o_orderpriority, COUNT(DISTINCT o_custkey) AS customers FROM orders_random GROUP BY 1 ORDER BY 1;

SELECT o_orderpriority, COUNT(DISTINCT o_custkey) AS customers FROM orders_random GROUP BY 1 ORDER BY 1;

SELECT ROW_NUMBER() OVER (ORDER BY start_time) AS run, execution_time AS exec_ms, ROUND(bytes_scanned/1024/1024, 1) AS mb_scanned
FROM TABLE(HS_DB.INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION())
WHERE query_text ILIKE 'SELECT o_orderpriority%' ORDER BY run;
-- Compare run time and data read
SQL
```

**Output**

```text
SELECT o_orderpriority, COUNT(DISTINCT o_custkey) AS customers FROM orders_random GROUP BY 1 ORDER BY 1;
+-----------------------------+
| O_ORDERPRIORITY | CUSTOMERS |
|-----------------+-----------|
| 1-URGENT        | 924392    |
| 2-HIGH          | 923850    |
| 3-MEDIUM        | 923608    |
| 4-NOT SPECIFIED | 923397    |
| 5-LOW           | 923537    |
+-----------------------------+
SELECT o_orderpriority, COUNT(DISTINCT o_custkey) AS customers FROM orders_random GROUP BY 1 ORDER BY 1;
+-----------------------------+
| O_ORDERPRIORITY | CUSTOMERS |
|-----------------+-----------|
| 1-URGENT        | 924392    |
| 2-HIGH          | 923850    |
| 3-MEDIUM        | 923608    |
| 4-NOT SPECIFIED | 923397    |
| 5-LOW           | 923537    |
+-----------------------------+
SELECT ROW_NUMBER() OVER (ORDER BY start_time) AS run, execution_time AS exec_ms, ROUND(bytes_scanned/1024/1024, 1) AS mb_scanned
FROM TABLE(HS_DB.INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION())
WHERE query_text ILIKE 'SELECT o_orderpriority%' ORDER BY run;
+----------------------------+
| RUN | EXEC_MS | MB_SCANNED |
|-----+---------+------------|
| 1   | 571     | 370.6      |
| 2   | 2       | 0.0        |
+----------------------------+
```

**Explanation**

The second run returned the saved result without computing it in the warehouse, so it read 0 MB. If the source data or the query text changes, the query runs again. When measuring performance, turn this off with `USE_CACHED_RESULT = FALSE`, as in 2-4.

---

[Previous](05-semi-structured.md) | [Contents](README.md) | [Next](07-time-travel-clone.md)
