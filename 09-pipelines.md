# 9. Automated pipelines

Build a process that handles only newly arrived data, in two different ways.

## At a glance

```text
A (write the steps)     orders_raw ─▶ Stream (changes) ─▶ Task (scheduled SQL) ─▶ orders_clean
B (declare the result)  orders_raw ─▶ Dynamic Table (a query and an allowed delay) ─▶ refreshed automatically
```

| Object | What it does |
|---|---|
| Stream | Shows the rows changed since they were last processed |
| Task | Runs SQL on a schedule or condition |
| Dynamic Table | Keeps a query result up to date within a chosen delay |

B is simpler when the transformation is a single `SELECT`. Use A when you need to control the order of steps or logic such as `MERGE`.

## 9-1. See changes with a stream

Create a stream on the source table, then insert and update rows to see how the changes are recorded.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
CREATE OR REPLACE SCHEMA HS_DB.PIPE;

CREATE OR REPLACE TABLE PIPE.orders_raw (id INT, city VARCHAR, amount INT);

INSERT INTO PIPE.orders_raw VALUES (1,'seoul',100);

CREATE OR REPLACE STREAM PIPE.orders_stream ON TABLE PIPE.orders_raw;
-- records changes from this point on

INSERT INTO PIPE.orders_raw VALUES (2,'busan',200), (3,'seoul',300);

UPDATE PIPE.orders_raw SET amount = 150 WHERE id = 1;

SELECT id, city, amount, METADATA$ACTION AS action, METADATA$ISUPDATE AS is_update
FROM PIPE.orders_stream ORDER BY id, action;
-- METADATA$ACTION : INSERT/DELETE.   METADATA$ISUPDATE : whether an UPDATE caused the change
SQL
```

**Output**

```text
CREATE OR REPLACE SCHEMA HS_DB.PIPE;
+-----------------------------------+
| status                            |
|-----------------------------------|
| Schema PIPE successfully created. |
+-----------------------------------+
CREATE OR REPLACE TABLE PIPE.orders_raw (id INT, city VARCHAR, amount INT);
+----------------------------------------+
| status                                 |
|----------------------------------------|
| Table ORDERS_RAW successfully created. |
+----------------------------------------+
INSERT INTO PIPE.orders_raw VALUES (1,'seoul',100);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 1                       |
+-------------------------+
CREATE OR REPLACE STREAM PIPE.orders_stream ON TABLE PIPE.orders_raw;
+--------------------------------------------+
| status                                     |
|--------------------------------------------|
| Stream ORDERS_STREAM successfully created. |
+--------------------------------------------+
INSERT INTO PIPE.orders_raw VALUES (2,'busan',200), (3,'seoul',300);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 2                       |
+-------------------------+
UPDATE PIPE.orders_raw SET amount = 150 WHERE id = 1;
+--------------------------------------------------------------+
| number of rows updated | number of multi-joined rows updated |
|------------------------+-------------------------------------|
| 1                      | 0                                   |
+--------------------------------------------------------------+
SELECT id, city, amount, METADATA$ACTION AS action, METADATA$ISUPDATE AS is_update
FROM PIPE.orders_stream ORDER BY id, action;
+------------------------------------------+
| ID | CITY  | AMOUNT | ACTION | IS_UPDATE |
|----+-------+--------+--------+-----------|
| 1  | seoul | 100    | DELETE | True      |
| 1  | seoul | 150    | INSERT | True      |
| 2  | busan | 200    | INSERT | False     |
| 3  | seoul | 300    | INSERT | False     |
+------------------------------------------+
```

**Explanation**

An `UPDATE` appears as two rows: a `DELETE` with the old value and an `INSERT` with the new one. Rows 2 and 3 were added after the stream was created, so they appear as `INSERT`.

## 9-2. Consume the stream

Apply the changes in the stream to the cleaned table `orders_clean`, and check that the stream is empty afterwards.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname PIPE -i <<'SQL'
CREATE OR REPLACE TABLE orders_clean (id INT, city VARCHAR, amount INT);

SELECT COUNT(*) AS before_consume FROM orders_stream;
-- reading alone does not empty the stream

MERGE INTO orders_clean t
USING (SELECT * FROM orders_stream WHERE METADATA$ACTION = 'INSERT') s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET city = UPPER(s.city), amount = s.amount
WHEN NOT MATCHED THEN INSERT VALUES (s.id, UPPER(s.city), s.amount);
-- WHERE METADATA$ACTION = 'INSERT' : use only new values

SELECT COUNT(*) AS after_consume FROM orders_stream;
-- after using it in DML

SELECT * FROM orders_clean ORDER BY id;
SQL
```

**Output**

```text
CREATE OR REPLACE TABLE orders_clean (id INT, city VARCHAR, amount INT);
+------------------------------------------+
| status                                   |
|------------------------------------------|
| Table ORDERS_CLEAN successfully created. |
+------------------------------------------+
SELECT COUNT(*) AS before_consume FROM orders_stream;
+----------------+
| BEFORE_CONSUME |
|----------------|
| 4              |
+----------------+
MERGE INTO orders_clean t
USING (SELECT * FROM orders_stream WHERE METADATA$ACTION = 'INSERT') s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET city = UPPER(s.city), amount = s.amount
WHEN NOT MATCHED THEN INSERT VALUES (s.id, UPPER(s.city), s.amount);
+--------------------------------------------------+
| number of rows inserted | number of rows updated |
|-------------------------+------------------------|
| 3                       | 0                      |
+--------------------------------------------------+
SELECT COUNT(*) AS after_consume FROM orders_stream;
+---------------+
| AFTER_CONSUME |
|---------------|
| 0             |
+---------------+
SELECT * FROM orders_clean ORDER BY id;
+---------------------+
| ID | CITY  | AMOUNT |
|----+-------+--------|
| 1  | SEOUL | 150    |
| 2  | BUSAN | 200    |
| 3  | SEOUL | 300    |
+---------------------+
```

**Explanation**

A `SELECT` does not empty a stream. Reading it in a committed DML statement such as `MERGE` or `INSERT` does, so the same change is not processed twice. The `DELETE` rows excluded by `WHERE` are consumed too. To apply real deletes, add delete handling to the `MERGE`.

## 9-3. Run it automatically with a task

Put the `MERGE` from 9-2 into a task, add a new order, and run the task once to check that it applies the change.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname PIPE -i <<'SQL'
CREATE OR REPLACE TASK load_clean
  WAREHOUSE = HS_WH
  SCHEDULE = '5 MINUTE'
  WHEN SYSTEM$STREAM_HAS_DATA('orders_stream')
AS
  MERGE INTO orders_clean t
  USING (SELECT * FROM orders_stream WHERE METADATA$ACTION = 'INSERT') s ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET city = UPPER(s.city), amount = s.amount
  WHEN NOT MATCHED THEN INSERT VALUES (s.id, UPPER(s.city), s.amount);
-- SCHEDULE = '5 MINUTE'                        : check every 5 minutes
-- WHEN SYSTEM$STREAM_HAS_DATA('orders_stream') : run only when there are changes

SHOW TASKS LIKE 'LOAD_CLEAN' ->> SELECT "name", "state", "schedule" FROM $1;

INSERT INTO orders_raw VALUES (4,'jeju',400);

EXECUTE TASK load_clean;
-- run once now, without waiting for the schedule

CALL SYSTEM$WAIT(20);
-- wait 20 seconds for the background run to finish

SELECT name, state, error_message FROM TABLE(HS_DB.INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME => 'LOAD_CLEAN'))
ORDER BY scheduled_time DESC LIMIT 1;

SELECT * FROM orders_clean ORDER BY id;
SQL
```

**Output**

```text
CREATE OR REPLACE TASK load_clean
  WAREHOUSE = HS_WH
  SCHEDULE = '5 MINUTE'
  WHEN SYSTEM$STREAM_HAS_DATA('orders_stream')
AS
  MERGE INTO orders_clean t
  USING (SELECT * FROM orders_stream WHERE METADATA$ACTION = 'INSERT') s ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET city = UPPER(s.city), amount = s.amount
  WHEN NOT MATCHED THEN INSERT VALUES (s.id, UPPER(s.city), s.amount);
+---------------------------------------+
| status                                |
|---------------------------------------|
| Task LOAD_CLEAN successfully created. |
+---------------------------------------+
SHOW TASKS LIKE 'LOAD_CLEAN' ->> SELECT "name", "state", "schedule" FROM $1;
+-----------------------------------+
| name       | state     | schedule |
|------------+-----------+----------|
| LOAD_CLEAN | suspended | 5 MINUTE |
+-----------------------------------+
INSERT INTO orders_raw VALUES (4,'jeju',400);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 1                       |
+-------------------------+
EXECUTE TASK load_clean;
+--------------------------------------------------+
| status                                           |
|--------------------------------------------------|
| Task LOAD_CLEAN is scheduled to run immediately. |
+--------------------------------------------------+
CALL SYSTEM$WAIT(20);
+-------------------+
| SYSTEM$WAIT       |
|-------------------|
| waited 20 seconds |
+-------------------+
SELECT name, state, error_message FROM TABLE(HS_DB.INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME => 'LOAD_CLEAN'))
ORDER BY scheduled_time DESC LIMIT 1;
+----------------------------------------+
| NAME       | STATE     | ERROR_MESSAGE |
|------------+-----------+---------------|
| LOAD_CLEAN | SUCCEEDED | None          |
+----------------------------------------+
SELECT * FROM orders_clean ORDER BY id;
+---------------------+
| ID | CITY  | AMOUNT |
|----+-------+--------|
| 1  | SEOUL | 150    |
| 2  | BUSAN | 200    |
| 3  | SEOUL | 300    |
| 4  | JEJU  | 400    |
+---------------------+
```

**Explanation**

A new task is always created as `suspended`. To start the schedule, run `ALTER TASK load_clean RESUME`. To avoid using credits continuously, this lab leaves it suspended and runs it once with `EXECUTE TASK`.

## 9-4. Do the same with a dynamic table

Build sales per city as a dynamic table, add an order to the source, and check that the result changes after a refresh.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname PIPE -i <<'SQL'
CREATE OR REPLACE DYNAMIC TABLE city_sales
  TARGET_LAG = '1 day'
  WAREHOUSE = HS_WH
AS SELECT UPPER(city) AS city, COUNT(*) AS orders, SUM(amount) AS total FROM orders_raw GROUP BY 1;
-- TARGET_LAG = '1 day' : may be up to one day behind the source
-- WAREHOUSE = HS_WH    : warehouse used for refreshes

SELECT * FROM city_sales ORDER BY city;

INSERT INTO orders_raw VALUES (5,'jeju',500);

ALTER DYNAMIC TABLE city_sales REFRESH;
-- refresh now

SELECT * FROM city_sales ORDER BY city;

ALTER DYNAMIC TABLE city_sales SUSPEND;
-- stop automatic refreshes after the lab
SQL
```

**Output**

```text
CREATE OR REPLACE DYNAMIC TABLE city_sales
  TARGET_LAG = '1 day'
  WAREHOUSE = HS_WH
AS SELECT UPPER(city) AS city, COUNT(*) AS orders, SUM(amount) AS total FROM orders_raw GROUP BY 1;
+------------------------------------------------+
| status                                         |
|------------------------------------------------|
| Dynamic table CITY_SALES successfully created. |
+------------------------------------------------+
SELECT * FROM city_sales ORDER BY city;
+------------------------+
| CITY  | ORDERS | TOTAL |
|-------+--------+-------|
| BUSAN | 1      | 200   |
| JEJU  | 1      | 400   |
| SEOUL | 2      | 450   |
+------------------------+
INSERT INTO orders_raw VALUES (5,'jeju',500);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 1                       |
+-------------------------+
ALTER DYNAMIC TABLE city_sales REFRESH;
+-----------------------------------------------------------------------------------------------------------------------------------+
| dt_name               | statistics                                        | refreshed_dt_count | data_timestamp                   |
|-----------------------+---------------------------------------------------+--------------------+----------------------------------|
| HS_DB.PIPE.CITY_SALES | {"insertedRows":1,"copiedRows":2,"deletedRows":1} | 1                  | 2026-12-25 23:31:29.880000-08:00 |
+-----------------------------------------------------------------------------------------------------------------------------------+
SELECT * FROM city_sales ORDER BY city;
+------------------------+
| CITY  | ORDERS | TOTAL |
|-------+--------+-------|
| BUSAN | 1      | 200   |
| JEJU  | 2      | 900   |
| SEOUL | 2      | 450   |
+------------------------+
ALTER DYNAMIC TABLE city_sales SUSPEND;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
```

**Explanation**

This only declares the desired result, with no stream, task, or `MERGE`. After `REFRESH`, JEJU went from 1 order to 2. A shorter `TARGET_LAG` keeps the data fresher but costs more, because it refreshes more often.

---

[Previous](08-access-control.md) | [Contents](README.md) | [Next](10-cost-operations.md)
