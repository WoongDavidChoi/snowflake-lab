# 3. Database and table design

Create a database, schemas, tables, and a view, and see how Snowflake differs from a typical database.

## At a glance

```text
HS_DB (database)
  └─ SHOP (schema)
       ├─ CUSTOMERS  1 ── N  ORDERS     (3-2)
       ├─ T_PERM / T_TRANS / T_TEMP     (3-5)
       └─ V_CUSTOMER_SALES (view)       (3-6)
```

| Table type | Lives until | Time Travel | Fail-safe | Use for |
|---|---|---|---|---|
| Permanent (default) | Dropped | 0–90 days (at most 1 on Standard edition) | 7 days | Important source data |
| `TRANSIENT` | Dropped | 0–1 day | None | Intermediate data that can be rebuilt |
| `TEMPORARY` | End of the session | 0–1 day | None | One-time work |

## 3-1. Create a database and a schema

Create the database `HS_DB` and the schema `SHOP` for the lab data, then list the schemas.

**Input**

```bash
snow sql -i <<'SQL'
CREATE OR REPLACE DATABASE HS_DB COMMENT = 'Snowflake hands-on';
-- the largest storage container

CREATE OR REPLACE SCHEMA HS_DB.SHOP;
-- groups tables, like a folder

SHOW SCHEMAS IN DATABASE HS_DB ->> SELECT "name", "owner", "retention_time" FROM $1;
SQL
```

**Output**

```text
CREATE OR REPLACE DATABASE HS_DB COMMENT = 'Snowflake hands-on';
+--------------------------------------+
| status                               |
|--------------------------------------|
| Database HS_DB successfully created. |
+--------------------------------------+
CREATE OR REPLACE SCHEMA HS_DB.SHOP;
+-----------------------------------+
| status                            |
|-----------------------------------|
| Schema SHOP successfully created. |
+-----------------------------------+
SHOW SCHEMAS IN DATABASE HS_DB ->> SELECT "name", "owner", "retention_time" FROM $1;
+----------------------------------------------------+
| name               | owner        | retention_time |
|--------------------+--------------+----------------|
| INFORMATION_SCHEMA |              | 1              |
| PUBLIC             | ACCOUNTADMIN | 1              |
| SHOP               | ACCOUNTADMIN | 1              |
+----------------------------------------------------+
```

**Explanation**

`INFORMATION_SCHEMA` and `PUBLIC` are created automatically. `INFORMATION_SCHEMA` holds information about the objects in this database. `OR REPLACE` **drops** an existing object of the same name before creating the new one, so use it carefully in real work.

## 3-2. Create tables and insert data

Create customer and order tables, insert 3 rows into each, and check the generated numbers and the column types.

**Input**

```bash
# --dbname, --schemaname : set the default location so that table names are enough
snow sql --warehouse HS_WH --dbname HS_DB --schemaname SHOP -i <<'SQL'
CREATE OR REPLACE TABLE customers (
  id    NUMBER PRIMARY KEY,
  name  VARCHAR NOT NULL,
  city  VARCHAR
);
-- id NUMBER PRIMARY KEY : NUMBER covers integers and decimals
-- name VARCHAR NOT NULL : leaving out the length does not cost more storage

CREATE OR REPLACE TABLE orders (
  id          NUMBER AUTOINCREMENT START 1 INCREMENT 1 ORDER,
  customer_id NUMBER REFERENCES customers(id),
  amount      NUMBER(10,2),
  ordered_at  TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
);
-- id NUMBER AUTOINCREMENT START 1 INCREMENT 1 ORDER : number generated automatically
-- customer_id NUMBER REFERENCES customers(id)       : foreign key
-- amount NUMBER(10,2)                               : 10 digits in total, 2 after the decimal point
-- ordered_at TIMESTAMP_NTZ                          : NTZ: no time zone

INSERT INTO customers VALUES (1,'Mina','Seoul'), (2,'Jun','Busan'), (3,'Sora','Seoul');

INSERT INTO orders (customer_id, amount) VALUES (1,120.50), (1,80.00), (2,45.25);

SELECT * FROM orders ORDER BY id;

DESCRIBE TABLE orders ->> SELECT "name", "type", "null?", "default" FROM $1;
SQL
```

**Output**

```text
CREATE OR REPLACE TABLE customers (
  id    NUMBER PRIMARY KEY,
  name  VARCHAR NOT NULL,
  city  VARCHAR
);
+---------------------------------------+
| status                                |
|---------------------------------------|
| Table CUSTOMERS successfully created. |
+---------------------------------------+
CREATE OR REPLACE TABLE orders (
  id          NUMBER AUTOINCREMENT START 1 INCREMENT 1 ORDER,
  customer_id NUMBER REFERENCES customers(id),
  amount      NUMBER(10,2),
  ordered_at  TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
);
+------------------------------------+
| status                             |
|------------------------------------|
| Table ORDERS successfully created. |
+------------------------------------+
INSERT INTO customers VALUES (1,'Mina','Seoul'), (2,'Jun','Busan'), (3,'Sora','Seoul');
+-------------------------+
| number of rows inserted |
|-------------------------|
| 3                       |
+-------------------------+
INSERT INTO orders (customer_id, amount) VALUES (1,120.50), (1,80.00), (2,45.25);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 3                       |
+-------------------------+
SELECT * FROM orders ORDER BY id;
+--------------------------------------------------------+
| ID | CUSTOMER_ID | AMOUNT | ORDERED_AT                 |
|----+-------------+--------+----------------------------|
| 1  | 1           | 120.50 | 2026-12-25 23:30:28.038000 |
| 2  | 1           | 80.00  | 2026-12-25 23:30:28.038000 |
| 3  | 2           | 45.25  | 2026-12-25 23:30:28.038000 |
+--------------------------------------------------------+
DESCRIBE TABLE orders ->> SELECT "name", "type", "null?", "default" FROM $1;
+----------------------------------------------------------------------------------------+
| name        | type             | null? | default                                       |
|-------------+------------------+-------+-----------------------------------------------|
| ID          | NUMBER(38,0)     | Y     | IDENTITY START 1 INCREMENT 1 ORDER            |
| CUSTOMER_ID | NUMBER(38,0)     | Y     | None                                          |
| AMOUNT      | NUMBER(10,2)     | Y     | None                                          |
| ORDERED_AT  | TIMESTAMP_NTZ(9) | Y     | CAST(CURRENT_TIMESTAMP() AS TIMESTAMP_NTZ(9)) |
+----------------------------------------------------------------------------------------+
```

**Explanation**

- No index was created. Standard tables get their speed from skipping micro-partitions, not from indexes (scenario 6).
- `NUMBER` is stored as `NUMBER(38,0)` and `VARCHAR` with the maximum length. Only the space needed by the actual values is used.
- Names without quotes are stored in uppercase, so `orders` and `ORDERS` are the same table.

## 3-3. A primary key does not block duplicates

Insert a second customer with id 1, and an order for customer 999, who does not exist.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname SHOP -i <<'SQL'
INSERT INTO customers VALUES (1,'Mina (duplicate)','Seoul');
-- duplicate primary key

INSERT INTO orders (customer_id, amount) VALUES (999, 10.00);
-- customer does not exist

SELECT * FROM customers ORDER BY id, name;

SELECT * FROM customers QUALIFY ROW_NUMBER() OVER (PARTITION BY id ORDER BY name) = 1 ORDER BY id;
-- One way to deduplicate: keep the first row by name for each id. QUALIFY is a WHERE for window functions

DELETE FROM customers WHERE name = 'Mina (duplicate)';
-- Remove the bad rows before the next steps

DELETE FROM orders WHERE customer_id = 999;
SQL
```

**Output**

```text
INSERT INTO customers VALUES (1,'Mina (duplicate)','Seoul');
+-------------------------+
| number of rows inserted |
|-------------------------|
| 1                       |
+-------------------------+
INSERT INTO orders (customer_id, amount) VALUES (999, 10.00);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 1                       |
+-------------------------+
SELECT * FROM customers ORDER BY id, name;
+-------------------------------+
| ID | NAME             | CITY  |
|----+------------------+-------|
| 1  | Mina             | Seoul |
| 1  | Mina (duplicate) | Seoul |
| 2  | Jun              | Busan |
| 3  | Sora             | Seoul |
+-------------------------------+
SELECT * FROM customers QUALIFY ROW_NUMBER() OVER (PARTITION BY id ORDER BY name) = 1 ORDER BY id;
+-------------------+
| ID | NAME | CITY  |
|----+------+-------|
| 1  | Mina | Seoul |
| 2  | Jun  | Busan |
| 3  | Sora | Seoul |
+-------------------+
DELETE FROM customers WHERE name = 'Mina (duplicate)';
+------------------------+
| number of rows deleted |
|------------------------|
| 1                      |
+------------------------+
DELETE FROM orders WHERE customer_id = 999;
+------------------------+
| number of rows deleted |
|------------------------|
| 1                      |
+------------------------+
```

**Explanation**

Both inserts succeeded. In standard tables, `PRIMARY KEY`, `UNIQUE`, and `FOREIGN KEY` are **information only and are not enforced**. This is the biggest difference from PostgreSQL. Remove duplicates yourself with `MERGE` or `QUALIFY`. If keys must be enforced, use a Hybrid Table.

## 3-4. NOT NULL is enforced

Insert a customer with no name (`NULL`) to check whether the `NOT NULL` rule really blocks it.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname SHOP -i <<'SQL'
INSERT INTO customers VALUES (4, NULL, 'Jeju');
-- name is NOT NULL
SQL
```

**Output**

```text
INSERT INTO customers VALUES (4, NULL, 'Jeju');
╭─ Error ──────────────────────────────────────────────────────────────────────╮
│ 100072 (22000): 01c952e2-0308-6509-0000-0003e40644b9: DML operation to table │
│ CUSTOMERS failed on column NAME with error: NULL result in a non-nullable    │
│ column                                                                       │
╰──────────────────────────────────────────────────────────────────────────────╯
To send feedback about Snowflake CLI: snow feedback
```

**Explanation**

This failure is intended. Unlike keys, `NOT NULL` is checked when data is saved.

## 3-5. Three types of tables

Create one permanent, one transient, and one temporary table, then list them again in a new session to see which ones remain.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname SHOP -i <<'SQL'
CREATE OR REPLACE TABLE t_perm (x INT);
-- permanent (default)

CREATE OR REPLACE TRANSIENT TABLE t_trans (x INT);
-- no Fail-safe

CREATE OR REPLACE TEMPORARY TABLE t_temp (x INT);
-- exists only in this session

SHOW TABLES LIKE 'T\\_%' ->> SELECT "name", "kind", "retention_time" FROM $1;
SQL
echo "=== Same query in a new session ==="
snow sql --dbname HS_DB --schemaname SHOP -i <<'SQL'
SHOW TABLES LIKE 'T\\_%' ->> SELECT "name", "kind", "retention_time" FROM $1;
SQL
```

**Output**

```text
CREATE OR REPLACE TABLE t_perm (x INT);
+------------------------------------+
| status                             |
|------------------------------------|
| Table T_PERM successfully created. |
+------------------------------------+
CREATE OR REPLACE TRANSIENT TABLE t_trans (x INT);
+-------------------------------------+
| status                              |
|-------------------------------------|
| Table T_TRANS successfully created. |
+-------------------------------------+
CREATE OR REPLACE TEMPORARY TABLE t_temp (x INT);
+------------------------------------+
| status                             |
|------------------------------------|
| Table T_TEMP successfully created. |
+------------------------------------+
SHOW TABLES LIKE 'T\\_%' ->> SELECT "name", "kind", "retention_time" FROM $1;
+--------------------------------------+
| name    | kind      | retention_time |
|---------+-----------+----------------|
| T_PERM  | TABLE     | 1              |
| T_TEMP  | TEMPORARY | 1              |
| T_TRANS | TRANSIENT | 1              |
+--------------------------------------+
=== Same query in a new session ===
SHOW TABLES LIKE 'T\\_%' ->> SELECT "name", "kind", "retention_time" FROM $1;
+--------------------------------------+
| name    | kind      | retention_time |
|---------+-----------+----------------|
| T_PERM  | TABLE     | 1              |
| T_TRANS | TRANSIENT | 1              |
+--------------------------------------+
```

**Explanation**

Each `snow sql` command opens a new session, so `T_TEMP` is missing from the second list. `retention_time` is the number of days that Time Travel can go back (scenario 7).

## 3-6. Views and CTAS

Build the same summary as a view and as a table (CTAS), then add an order to the source and see which one reflects it.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname SHOP -i <<'SQL'
CREATE OR REPLACE VIEW v_customer_sales AS
SELECT c.name, COUNT(o.id) AS orders, COALESCE(SUM(o.amount), 0) AS total
FROM customers c LEFT JOIN orders o ON o.customer_id = c.id GROUP BY c.name;
-- View: a named query. It stores no data
-- COALESCE(..., 0) : 0 when there are no orders

CREATE OR REPLACE TABLE customer_sales_snapshot AS SELECT * FROM v_customer_sales;
-- CTAS: saves a query result as a new table (a copy at this moment)

INSERT INTO orders (customer_id, amount) VALUES (3, 300);
-- Add an order to the source, then compare

SELECT 'view' AS source, * FROM v_customer_sales
UNION ALL SELECT 'snapshot', * FROM customer_sales_snapshot ORDER BY source, name;
SQL
```

**Output**

```text
CREATE OR REPLACE VIEW v_customer_sales AS
SELECT c.name, COUNT(o.id) AS orders, COALESCE(SUM(o.amount), 0) AS total
FROM customers c LEFT JOIN orders o ON o.customer_id = c.id GROUP BY c.name;
+---------------------------------------------+
| status                                      |
|---------------------------------------------|
| View V_CUSTOMER_SALES successfully created. |
+---------------------------------------------+
CREATE OR REPLACE TABLE customer_sales_snapshot AS SELECT * FROM v_customer_sales;
+-----------------------------------------------------+
| status                                              |
|-----------------------------------------------------|
| Table CUSTOMER_SALES_SNAPSHOT successfully created. |
+-----------------------------------------------------+
INSERT INTO orders (customer_id, amount) VALUES (3, 300);
+-------------------------+
| number of rows inserted |
|-------------------------|
| 1                       |
+-------------------------+
SELECT 'view' AS source, * FROM v_customer_sales
UNION ALL SELECT 'snapshot', * FROM customer_sales_snapshot ORDER BY source, name;
+-----------------------------------+
| SOURCE   | NAME | ORDERS | TOTAL  |
|----------+------+--------+--------|
| snapshot | Jun  | 1      | 45.25  |
| snapshot | Mina | 2      | 200.50 |
| snapshot | Sora | 0      | 0.00   |
| view     | Jun  | 1      | 45.25  |
| view     | Mina | 2      | 200.50 |
| view     | Sora | 1      | 300.00 |
+-----------------------------------+
```

**Explanation**

**CTAS** stands for `CREATE TABLE ... AS SELECT ...`. It creates a new table that holds the result of a `SELECT`. Column names and types come from that result, so creating the table and filling it happen in one statement.

| | View (`CREATE VIEW ... AS`) | CTAS (`CREATE TABLE ... AS`) |
|---|---|---|
| What is stored | The query text | The result data |
| When the source changes | The next read shows it | Not reflected |
| On read | Computes from the source again | Reads the stored result |
| Good for | Values that must always be current | Keeping a point in time, or reusing the result of a heavy query |

The view is computed again on every read, so it shows 300 for Sora. The table made with CTAS stays as it was when it was created, so it shows 0.

## 3-7. Insert or update with MERGE

Process two customers with a single `MERGE`, and check that the existing one is updated and the missing one is added.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname SHOP -i <<'SQL'
MERGE INTO customers t
USING (SELECT * FROM VALUES (2,'Jun','Daegu'), (4,'Hana','Jeju') AS v(id,name,city)) s
ON t.id = s.id
WHEN MATCHED THEN UPDATE SET city = s.city
WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.name, s.city);
-- MERGE INTO customers t                                     : target table
-- USING (...) s                                              : new data
-- ON t.id = s.id                                             : how to decide that two rows are the same
-- WHEN MATCHED THEN UPDATE SET city = s.city                 : exists: update
-- WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.name, s.city) : does not exist: insert

SELECT * FROM customers ORDER BY id;
SQL
```

**Output**

```text
MERGE INTO customers t
USING (SELECT * FROM VALUES (2,'Jun','Daegu'), (4,'Hana','Jeju') AS v(id,name,city)) s
ON t.id = s.id
WHEN MATCHED THEN UPDATE SET city = s.city
WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.name, s.city);
+--------------------------------------------------+
| number of rows inserted | number of rows updated |
|-------------------------+------------------------|
| 1                       | 1                      |
+--------------------------------------------------+
SELECT * FROM customers ORDER BY id;
+-------------------+
| ID | NAME | CITY  |
|----+------+-------|
| 1  | Mina | Seoul |
| 2  | Jun  | Daegu |
| 3  | Sora | Seoul |
| 4  | Hana | Jeju  |
+-------------------+
```

**Explanation**

Jun's city changed, and Hana was added. Because primary keys do not block duplicates, `MERGE` is the standard way to load data that may arrive more than once.

## 3-8. Roll back a transaction

Delete every order inside a transaction, undo it with `ROLLBACK`, and check that the row count comes back.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname SHOP -i <<'SQL'
BEGIN;
-- start a transaction (otherwise each statement commits by itself)

DELETE FROM orders;

SELECT COUNT(*) AS inside_tx FROM orders;

ROLLBACK;
-- undo everything since BEGIN

SELECT COUNT(*) AS after_rollback FROM orders;
SQL
```

**Output**

```text
BEGIN;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
DELETE FROM orders;
+------------------------+
| number of rows deleted |
|------------------------|
| 4                      |
+------------------------+
SELECT COUNT(*) AS inside_tx FROM orders;
+-----------+
| INSIDE_TX |
|-----------|
| 0         |
+-----------+
ROLLBACK;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT COUNT(*) AS after_rollback FROM orders;
+----------------+
| AFTER_ROLLBACK |
|----------------|
| 4              |
+----------------+
```

**Explanation**

The delete was undone and the row count came back. DDL statements such as `CREATE` and `DROP` commit immediately and cannot be undone with `ROLLBACK`.

---

[Previous](02-warehouse.md) | [Contents](README.md) | [Next](04-loading.md)
