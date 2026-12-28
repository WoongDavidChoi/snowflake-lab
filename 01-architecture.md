# 1. Architecture

Look at what is in the account and identify the three layers of Snowflake. This scenario only reads; it creates nothing.

## At a glance

```text
┌ Cloud services ─ login, permissions, metadata, optimizer ┐   1-1, 1-4
├ Compute ──────── warehouses (servers that run queries)   ┤   1-2, 1-5
└ Storage ──────── database > schema > table               ┘   1-3
```

The key design is the **separation of storage and compute**. Data is stored once, and several warehouses read the same data independently. They do not slow each other down, and each can be started and stopped on its own.

## 1-1. Check the current session

See which account and role the session is using.

**Input**

```bash
snow sql -i <<'SQL'
SELECT CURRENT_ORGANIZATION_NAME() AS org, CURRENT_ACCOUNT_NAME() AS account, CURRENT_VERSION() AS version;
-- Organization, account, and Snowflake version

SELECT CURRENT_ROLE() AS role, CURRENT_WAREHOUSE() AS warehouse, CURRENT_DATABASE() AS db;
-- Session context: role (permissions), warehouse (compute), database (default location)
SQL
```

**Output**

```text
SELECT CURRENT_ORGANIZATION_NAME() AS org, CURRENT_ACCOUNT_NAME() AS account, CURRENT_VERSION() AS version;
+-------------------------------+
| ORG     | ACCOUNT | VERSION   |
|---------+---------+-----------|
| <ORG>   | <ACCT>  | 10.44.109 |
+-------------------------------+
SELECT CURRENT_ROLE() AS role, CURRENT_WAREHOUSE() AS warehouse, CURRENT_DATABASE() AS db;
+----------------------------------+
| ROLE         | WAREHOUSE  | DB   |
|--------------+------------+------|
| ACCOUNTADMIN | COMPUTE_WH | None |
+----------------------------------+
```

**Explanation**

A session always has four context settings: role, warehouse, database, and schema. A "table does not exist" error can mean that the table is really missing, but also that the role or database is wrong.

## 1-2. Compute layer: list warehouses

List the warehouses (servers that run queries) in the account, and see whether each is on, its size, and its automatic stop time.

**Input**

```bash
snow sql -i <<'SQL'
SHOW WAREHOUSES ->> SELECT "name", "state", "size", "auto_suspend", "auto_resume" FROM $1;
-- ->> passes the SHOW result to the next SELECT, which keeps only the needed columns
--   $1 : the result of the previous statement. SHOW column names are lowercase, so they need double quotes
SQL
```

**Output**

```text
SHOW WAREHOUSES ->> SELECT "name", "state", "size", "auto_suspend", "auto_resume" FROM $1;
+---------------------------------------------------------------------------------+
| name                         | state     | size    | auto_suspend | auto_resume |
|------------------------------+-----------+---------+--------------+-------------|
| COMPUTE_WH                   | STARTED   | X-Small | 600          | true        |
| SNOWFLAKE_LEARNING_WH        | SUSPENDED | X-Small | 300          | true        |
| SYSTEM$STREAMLIT_NOTEBOOK_WH | SUSPENDED | X-Small | 60           | true        |
+---------------------------------------------------------------------------------+
```

**Explanation**

- `state`: a `SUSPENDED` warehouse is off and has no compute charge.
- `auto_suspend`: seconds without queries before the warehouse turns itself off.
- Despite the name, a warehouse does not store data. It is a group of servers that runs queries.

## 1-3. Storage layer: databases and schemas

List the databases where data is stored, then list the schemas inside the sample database.

**Input**

```bash
snow sql -i <<'SQL'
SHOW DATABASES ->> SELECT "name", "kind", "origin" FROM $1;
-- Databases in the account

SHOW SCHEMAS IN DATABASE SNOWFLAKE_SAMPLE_DATA ->> SELECT "name" FROM $1;
-- Schemas in the sample database
SQL
```

**Output**

```text
SHOW DATABASES ->> SELECT "name", "kind", "origin" FROM $1;
+--------------------------------------------------------------------------------------+
| name                  | kind              | origin                                   |
|-----------------------+-------------------+------------------------------------------|
| SNOWFLAKE             | APPLICATION       | SNOWFLAKE.ACCOUNT_USAGE                  |
| SNOWFLAKE_LEARNING_DB | STANDARD          |                                          |
| SNOWFLAKE_SAMPLE_DATA | IMPORTED DATABASE | SFSALESSHARED.SFC_SAMPLES_AU.SAMPLE_DATA |
| USER$<USER>           | PERSONAL DATABASE |                                          |
+--------------------------------------------------------------------------------------+
SHOW SCHEMAS IN DATABASE SNOWFLAKE_SAMPLE_DATA ->> SELECT "name" FROM $1;
+--------------------+
| name               |
|--------------------|
| INFORMATION_SCHEMA |
| TPCDS_SF100TCL     |
| TPCDS_SF10TCL      |
| TPCH_SF1           |
| TPCH_SF10          |
| TPCH_SF100         |
| TPCH_SF1000        |
+--------------------+
```

**Explanation**

- `SNOWFLAKE`: a system database with usage and audit records.
- `SNOWFLAKE_SAMPLE_DATA`: its `kind` is `IMPORTED DATABASE`. Snowflake shares this data read-only, and there is no copy in this account.
- The number in names such as `TPCH_SF1` and `TPCH_SF10` is the data size multiplier.

## 1-4. Cloud services layer: metadata

Check whether row counts and sizes are available without reading the tables.

**Input**

```bash
snow sql -i <<'SQL'
SHOW TABLES IN SCHEMA SNOWFLAKE_SAMPLE_DATA.TPCH_SF1
  ->> SELECT "name", "rows", ROUND("bytes"/1024/1024, 1) AS mb FROM $1 ORDER BY "rows" DESC;
-- Rows and compressed size (MB) per table
SQL
```

**Output**

```text
SHOW TABLES IN SCHEMA SNOWFLAKE_SAMPLE_DATA.TPCH_SF1
  ->> SELECT "name", "rows", ROUND("bytes"/1024/1024, 1) AS mb FROM $1 ORDER BY "rows" DESC;
+----------------------------+
| name     | rows    | MB    |
|----------+---------+-------|
| LINEITEM | 6001215 | 157.6 |
| ORDERS   | 1500000 | 40.3  |
| PARTSUPP | 800000  | 34.9  |
| PART     | 200000  | 5.0   |
| CUSTOMER | 150000  | 10.3  |
| SUPPLIER | 10000   | 0.7   |
| NATION   | 25      | 0.0   |
| REGION   | 5       | 0.0   |
+----------------------------+
```

**Explanation**

Snowflake keeps metadata such as row counts, sizes, and the minimum and maximum of each column. It can answer some questions without reading any data, and it can skip data that a query does not need (scenario 6).

## 1-5. A query that uses all three layers

Aggregate 1.5 million orders by status to see the whole flow: the services layer plans the query, and the compute layer reads data from the storage layer.

**Input**

```bash
snow sql -i <<'SQL'
SELECT o_orderstatus AS status, COUNT(*) AS orders, ROUND(SUM(o_totalprice)) AS total
FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF1.ORDERS
GROUP BY o_orderstatus
ORDER BY orders DESC;
-- Aggregate 1.5 million orders by status. Names are written database.schema.table
-- GROUP BY o_orderstatus : one group per status
-- ORDER BY orders DESC   : largest first
SQL
```

**Output**

```text
SELECT o_orderstatus AS status, COUNT(*) AS orders, ROUND(SUM(o_totalprice)) AS total
FROM SNOWFLAKE_SAMPLE_DATA.TPCH_SF1.ORDERS
GROUP BY o_orderstatus
ORDER BY orders DESC;
+--------------------------------+
| STATUS | ORDERS | TOTAL        |
|--------+--------+--------------|
| O      | 732044 | 110017774441 |
| F      | 729413 | 109702414614 |
| P      | 38543  | 7109117393   |
+--------------------------------+
```

**Explanation**

Cloud services checks permissions and plans the query. The warehouse `COMPUTE_WH` then reads the needed columns from storage and aggregates them. A suspended warehouse starts automatically.

---

[Previous](00-setup.md) | [Contents](README.md) | [Next](02-warehouse.md)
