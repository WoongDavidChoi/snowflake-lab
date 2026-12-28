# 10. Cost and operations

Check the credits used so far, and set limits that keep costs from growing unexpectedly.

| Task | What to use |
|---|---|
| Find slow queries (10-1) | `QUERY_HISTORY_BY_WAREHOUSE` |
| Check the credits used (10-2) | `WAREHOUSE_METERING_HISTORY` |
| Set a credit limit (10-3) | Resource monitor |
| Cancel long-running queries automatically (10-4) | The `STATEMENT_TIMEOUT_IN_SECONDS` setting |

## At a glance

```text
Bill = compute (credits) + storage (monthly rate per TB) + data transfer + serverless features
          └ often the largest part. Grows with the time warehouses are on
```

| Safeguard | Problem it prevents | Step |
|---|---|---|
| `AUTO_SUSPEND` | A warehouse left on while idle | 2-1 |
| Resource monitor | Usage that keeps going past the budget | 10-3 |
| `STATEMENT_TIMEOUT_IN_SECONDS` | Queries that never finish | 10-4 |

## 10-1. Find slow queries

Read the query history of `HS_WH` and find the 5 statements that ran longest.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
SELECT LEFT(REGEXP_REPLACE(query_text, '\\s+', ' '), 45) AS query,
       warehouse_size AS size, ROUND(execution_time/1000, 1) AS exec_sec, ROUND(bytes_scanned/1024/1024) AS mb
FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY_BY_WAREHOUSE('HS_WH', RESULT_LIMIT => 1000))
ORDER BY execution_time DESC LIMIT 5;
-- REGEXP_REPLACE(query_text, '\\s+', ' ') : find every part of the query text that matches '\\s+' and replace it with one space
--   \s   : one whitespace character (space, tab, or line break)
--   +    : one or more of the item just before it, so \s+ means "a whole run of whitespace"
--   \\s  : a backslash is special in a SQL string, so write \\ to get a single \
--   e.g. : a query written over several lines becomes one line, and repeated spaces become one
-- LEFT(..., 45) : show only the first 45 characters of the result
SQL
```

**Output**

```text
SELECT LEFT(REGEXP_REPLACE(query_text, '\\s+', ' '), 45) AS query,
       warehouse_size AS size, ROUND(execution_time/1000, 1) AS exec_sec, ROUND(bytes_scanned/1024/1024) AS mb
FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY_BY_WAREHOUSE('HS_WH', RESULT_LIMIT => 1000))
ORDER BY execution_time DESC LIMIT 5;
+----------------------------------------------------------------------------+
| QUERY                                         | SIZE    | EXEC_SEC | MB    |
|-----------------------------------------------+---------+----------+-------|
| CALL SYSTEM$WAIT(20);                         | None    | 20.0     | 0     |
| SELECT l_returnflag, SUM(l_quantity) AS qty,  | X-Small | 13.3     | 15835 |
| SELECT l_returnflag, SUM(l_quantity) AS qty,  | X-Small | 12.2     | 15835 |
| CREATE OR REPLACE TABLE PERF.orders_random AS | X-Small | 9.0      | 426   |
| CREATE OR REPLACE TABLE lineitem AS SELECT *  | X-Small | 7.2      | 158   |
+----------------------------------------------------------------------------+
```

**Explanation**

The first row is the deliberate 20-second wait from 9-3, followed by the query over 600 million rows from 2-4. This is a good starting point for finding slow queries. `INFORMATION_SCHEMA` is up to date but covers only the last 7 days. `SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY` covers one year but can be up to 45 minutes behind.

## 10-2. Check credits used

See how many credits each warehouse used over the last day.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
SELECT warehouse_name, ROUND(SUM(credits_used), 3) AS credits
FROM TABLE(INFORMATION_SCHEMA.WAREHOUSE_METERING_HISTORY(DATEADD('day', -1, CURRENT_DATE())))
GROUP BY 1 ORDER BY 2 DESC;
-- Credits per warehouse over the last day.  DATEADD('day', -1, ...) : one day ago
SQL
```

**Output**

```text
SELECT warehouse_name, ROUND(SUM(credits_used), 3) AS credits
FROM TABLE(INFORMATION_SCHEMA.WAREHOUSE_METERING_HISTORY(DATEADD('day', -1, CURRENT_DATE())))
GROUP BY 1 ORDER BY 2 DESC;
+-------------------------------+
| WAREHOUSE_NAME      | CREDITS |
|---------------------+---------|
| HS_WH               | 0.303   |
| COMPUTE_WH          | 0.225   |
| CLOUD_SERVICES_ONLY | 0.000   |
+-------------------------------+
```

**Explanation**

The totals can lag, so the most recent work may be missing. They also include steps that were run several times while this document was being written. The amount charged is the credits multiplied by the contract rate, which depends on edition and region. Check the remaining trial credits on the cost management page in Snowsight.

## 10-3. Set a credit limit

Create a limit of 5 credits per day, attach it to `HS_WH`, and set it to notify and suspend as usage approaches the limit.

**Input**

```bash
snow sql --warehouse HS_WH -i <<'SQL'
CREATE OR REPLACE RESOURCE MONITOR HS_RM WITH
  CREDIT_QUOTA = 5  FREQUENCY = DAILY  START_TIMESTAMP = IMMEDIATELY
  TRIGGERS ON 80 PERCENT DO NOTIFY
           ON 100 PERCENT DO SUSPEND
           ON 110 PERCENT DO SUSPEND_IMMEDIATE;
-- CREDIT_QUOTA = 5 FREQUENCY = DAILY START_TIMESTAMP = IMMEDIATELY : 5 credits per day, starting now
-- 80%: notify
-- 100%: suspend after running queries finish
-- 110%: cancel queries and suspend at once

ALTER WAREHOUSE HS_WH SET RESOURCE_MONITOR = HS_RM;
-- attach to the warehouse

SHOW RESOURCE MONITORS LIKE 'HS_RM'
  ->> SELECT "name", "credit_quota", "frequency", "notify_at", "suspend_at", "suspend_immediately_at" FROM $1;
SQL
```

**Output**

```text
CREATE OR REPLACE RESOURCE MONITOR HS_RM WITH
  CREDIT_QUOTA = 5  FREQUENCY = DAILY  START_TIMESTAMP = IMMEDIATELY
  TRIGGERS ON 80 PERCENT DO NOTIFY
           ON 100 PERCENT DO SUSPEND
           ON 110 PERCENT DO SUSPEND_IMMEDIATE;
+----------------------------------------------+
| status                                       |
|----------------------------------------------|
| Resource monitor HS_RM successfully created. |
+----------------------------------------------+
ALTER WAREHOUSE HS_WH SET RESOURCE_MONITOR = HS_RM;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SHOW RESOURCE MONITORS LIKE 'HS_RM'
  ->> SELECT "name", "credit_quota", "frequency", "notify_at", "suspend_at", "suspend_immediately_at" FROM $1;
+------------------------------------------------------------------------------------+
| name  | credit_quota | frequency | notify_at | suspend_at | suspend_immediately_at |
|-------+--------------+-----------+-----------+------------+------------------------|
| HS_RM | 5.00         | DAILY     | 80%       | 100%       | 110%                   |
+------------------------------------------------------------------------------------+
```

**Explanation**

A resource monitor applies only to the warehouses it is attached to. Here it limits `HS_WH` and has no effect on `COMPUTE_WH`. It does not limit serverless features.

## 10-4. Cancel long statements automatically

Set a 3-second time limit and run a statement that takes 10 seconds, to check that it is canceled automatically.

**Input**

```bash
snow sql --warehouse HS_WH -i <<'SQL'
ALTER SESSION SET STATEMENT_TIMEOUT_IN_SECONDS = 3;
-- allow at most 3 seconds in this session

CALL SYSTEM$WAIT(10);
-- takes 10 seconds
SQL
```

**Output**

```text
ALTER SESSION SET STATEMENT_TIMEOUT_IN_SECONDS = 3;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
CALL SYSTEM$WAIT(10);
╭─ Error ──────────────────────────────────────────────────────────────────────╮
│ 000630 (57014): 01c952e3-0308-6509-0000-0003e4064789: Statement reached its  │
│ statement or warehouse timeout of 3 second(s) and was canceled.              │
╰──────────────────────────────────────────────────────────────────────────────╯
To send feedback about Snowflake CLI: snow feedback
```

**Explanation**

This failure is intended. The default limit is 172,800 seconds (2 days), so a badly written query can run for a long time. In real work, set the limit on the warehouse, for example `ALTER WAREHOUSE ... SET STATEMENT_TIMEOUT_IN_SECONDS = 600`.

## 10-5. Wrap up: check what is still running

Suspend the warehouse, and check that the task and dynamic table, which could run by themselves and cost money, are stopped.

**Input**

```bash
snow sql -i <<'SQL'
ALTER WAREHOUSE HS_WH SUSPEND;

SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state", "resource_monitor" FROM $1;

SHOW TASKS IN DATABASE HS_DB          ->> SELECT "name", "state" FROM $1;
-- Check that objects that run automatically are stopped

SHOW DYNAMIC TABLES IN DATABASE HS_DB ->> SELECT "name", "scheduling_state" FROM $1;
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
SHOW WAREHOUSES LIKE 'HS_WH' ->> SELECT "name", "state", "resource_monitor" FROM $1;
+--------------------------------------+
| name  | state     | resource_monitor |
|-------+-----------+------------------|
| HS_WH | SUSPENDED | HS_RM            |
+--------------------------------------+
SHOW TASKS IN DATABASE HS_DB          ->> SELECT "name", "state" FROM $1;
+------------------------+
| name       | state     |
|------------+-----------|
| LOAD_CLEAN | suspended |
+------------------------+
SHOW DYNAMIC TABLES IN DATABASE HS_DB ->> SELECT "name", "scheduling_state" FROM $1;
+-------------------------------+
| name       | scheduling_state |
|------------+------------------|
| CITY_SALES | SUSPENDED        |
+-------------------------------+
```

**Explanation**

After the lab, check that warehouses, tasks, and dynamic tables are all stopped. To delete every lab object, run `bash cleanup.sh`.

---

[Previous](09-pipelines.md) | [Contents](README.md)
