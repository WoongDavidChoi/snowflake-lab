# 8. Access control (RBAC)

**RBAC** stands for **Role-Based Access Control**. Instead of granting privileges to each user, you grant them to a role and then grant that role to users.

Create a read-only role, grant permissions one by one, and show different values and rows to different roles.

## The role hierarchy

This is the most important part of this lab. Privileges are **collected in roles, and flow up from child roles to parent roles.**

```text
                ACCOUNTADMIN                 manages the whole account (top)
               /            \
       SYSADMIN              SECURITYADMIN   manages privileges
          │                       │
     HS_ANALYST               USERADMIN      creates users and roles
   (custom role)

  PUBLIC : the bottom. Every user and role has it automatically
```

| Role | What it does | Inherits from |
|---|---|---|
| `ACCOUNTADMIN` | Account settings, billing and cost | `SYSADMIN`, `SECURITYADMIN`, and everything below them |
| `SYSADMIN` | Creates warehouses, databases, and tables | Custom roles attached to it |
| `SECURITYADMIN` | Grants and revokes privileges | `USERADMIN` |
| `USERADMIN` | Creates users and roles | None |
| `PUBLIC` | Holds privileges meant for everyone | None |

Three rules explain the diagram:

1. **A parent role has every privilege of its child roles.** If `HS_ANALYST` can read a table, so can `SYSADMIN` and `ACCOUNTADMIN`. A child role cannot use its parent's privileges.
2. **Nothing is inherited from a neighboring branch.** `SYSADMIN` and `SECURITYADMIN` do not inherit from each other. This separates building data objects from managing privileges.
3. **Attach custom roles under `SYSADMIN`.** This is not automatic, so run `GRANT ROLE HS_ANALYST TO ROLE SYSADMIN`. The receiving role, `SYSADMIN`, becomes the parent.

### The two directions of GRANT

`GRANT` gives two kinds of things, and they go in different directions.

| What is granted | From whom to whom | Example |
|---|---|---|
| **A role itself** | A child role is granted to a parent role | `GRANT ROLE HS_ANALYST TO ROLE SYSADMIN` |
| **A privilege for an action** (such as `SELECT`) | The object's owner or a privilege administrator grants it to the role that needs it | `GRANT SELECT ON TABLE HR.employees TO ROLE HS_ANALYST` |

- **A role itself**: a child role is granted to a parent role. The parent adds the child's privileges to its own, so it ends up with more.
- **A privilege for an action**: the receiving role has more privileges than before, but not more than the giver.

After both grants, `SYSADMIN` and `ACCOUNTADMIN` can also use the `SELECT` that `HS_ANALYST` received. Without the role grant, even `ACCOUNTADMIN` does not inherit the privileges of `HS_ANALYST`.

### Users and roles

`ACCOUNTADMIN` is not a user. It is the top-level **role** that exists in every account from the start. A user is a person who logs in; a role is the set of privileges that person works with.

| User | Roles at the start |
|---|---|
| The first user, who signed up for Snowflake | Gets `ACCOUNTADMIN` automatically |
| Users added later with `CREATE USER` | Only `PUBLIC`. An administrator grants other roles with `GRANT ROLE` |

```sql
CREATE USER mina PASSWORD = '...' DEFAULT_ROLE = HS_ANALYST;
-- add a user; DEFAULT_ROLE only sets the role used at login

GRANT ROLE HS_ANALYST TO USER mina;
-- the role itself must be granted separately
```

These commands are examples and are not run in this lab. `ACCOUNTADMIN` is very powerful, so grant it to only a few people, but to at least two in case one of them cannot log in.

### Privileges needed to read a table

Privileges are normally granted to roles, not directly to users. Reading one table takes four privileges.

| Object | Privilege needed |
|---|---|
| Warehouse | `USAGE` (run queries) |
| Database | `USAGE` (enter) |
| Schema | `USAGE` (enter) |
| Table | `SELECT` (read) |

## 8-1. Hierarchy of the built-in roles

See which parent role each of the built-in roles is attached to.

**Input**

```bash
snow sql --warehouse HS_WH -i <<'SQL'
SHOW GRANTS OF ROLE SYSADMIN      ->> SELECT "role", "granted_to", "grantee_name" FROM $1;
-- SHOW GRANTS OF ROLE : who holds this role

SHOW GRANTS OF ROLE SECURITYADMIN ->> SELECT "role", "granted_to", "grantee_name" FROM $1;

SHOW GRANTS OF ROLE USERADMIN     ->> SELECT "role", "granted_to", "grantee_name" FROM $1;
SQL
```

**Output**

```text
SHOW GRANTS OF ROLE SYSADMIN      ->> SELECT "role", "granted_to", "grantee_name" FROM $1;
+--------------------------------------+
| role     | granted_to | grantee_name |
|----------+------------+--------------|
| SYSADMIN | ROLE       | ACCOUNTADMIN |
+--------------------------------------+
SHOW GRANTS OF ROLE SECURITYADMIN ->> SELECT "role", "granted_to", "grantee_name" FROM $1;
+-------------------------------------------+
| role          | granted_to | grantee_name |
|---------------+------------+--------------|
| SECURITYADMIN | ROLE       | ACCOUNTADMIN |
+-------------------------------------------+
SHOW GRANTS OF ROLE USERADMIN     ->> SELECT "role", "granted_to", "grantee_name" FROM $1;
+----------------------------------------+
| role      | granted_to | grantee_name  |
|-----------+------------+---------------|
| USERADMIN | ROLE       | SECURITYADMIN |
+----------------------------------------+
```

**Explanation**

`grantee_name` is the role that **received** the grant, which makes it the parent. `ACCOUNTADMIN` received `SYSADMIN` and `SECURITYADMIN`, and `SECURITYADMIN` received `USERADMIN`, which matches the diagram above.

This lab creates objects as `ACCOUNTADMIN` for convenience. In real work, create them with `SYSADMIN` or a role below it.

## 8-2. Create a role and query without any privileges

Create an employee table and a new role, `HS_ANALYST`, and check that the role cannot read the table before anything is granted.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
CREATE OR REPLACE SCHEMA HS_DB.HR;

CREATE OR REPLACE TABLE HR.employees (name VARCHAR, dept VARCHAR, email VARCHAR);

INSERT INTO HR.employees VALUES ('Mina','sales','mina@example.com'), ('Jun','sales','jun@example.com'), ('Sora','finance','sora@example.com');

CREATE OR REPLACE ROLE HS_ANALYST;

GRANT ROLE HS_ANALYST TO ROLE SYSADMIN;
-- attach to a parent role, so that administrators can manage it

USE SECONDARY ROLES NONE;
-- turn off the permissions of secondary roles (explained in 8-4)

USE ROLE HS_ANALYST;
-- switch to the new role

SELECT * FROM HS_DB.HR.employees;
SQL
```

**Output**

```text
CREATE OR REPLACE SCHEMA HS_DB.HR;
+---------------------------------+
| status                          |
|---------------------------------|
| Schema HR successfully created. |
+---------------------------------+
CREATE OR REPLACE TABLE HR.employees (name VARCHAR, dept VARCHAR, email VARCHAR);
+---------------------------------------+
| status                                |
|---------------------------------------|
| Table EMPLOYEES successfully created. |
+---------------------------------------+
INSERT INTO HR.employees VALUES ('Mina','sales','mina@example.com'), ('Jun','sales','jun@example.com'), ('Sora','finance','sora@example.com');
+-------------------------+
| number of rows inserted |
|-------------------------|
| 3                       |
+-------------------------+
CREATE OR REPLACE ROLE HS_ANALYST;
+---------------------------------------+
| status                                |
|---------------------------------------|
| Role HS_ANALYST successfully created. |
+---------------------------------------+
GRANT ROLE HS_ANALYST TO ROLE SYSADMIN;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
USE SECONDARY ROLES NONE;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
USE ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT * FROM HS_DB.HR.employees;
╭─ Error ──────────────────────────────────────────────────────────────────────╮
│ 002003 (02000): 01c952e4-0308-6509-0000-0003e406480d: SQL compilation error: │
│ Database 'HS_DB' does not exist or not authorized. Your primary role         │
│ HS_ANALYST must have USAGE or any other privilege granted on DATABASE HS_DB. │
╰──────────────────────────────────────────────────────────────────────────────╯
To send feedback about Snowflake CLI: snow feedback
```

**Explanation**

This failure is intended: a new role has no privileges. The message says `does not exist or not authorized` so that people without access cannot tell whether the object exists.

## 8-3. Grant read access

Grant `HS_ANALYST` the four privileges needed for reading, and check that reading works and writing is blocked.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
GRANT USAGE  ON WAREHOUSE HS_WH        TO ROLE HS_ANALYST;
-- run queries

GRANT USAGE  ON DATABASE  HS_DB        TO ROLE HS_ANALYST;
-- enter the database

GRANT USAGE  ON SCHEMA    HS_DB.HR     TO ROLE HS_ANALYST;
-- enter the schema

GRANT SELECT ON TABLE     HR.employees TO ROLE HS_ANALYST;
-- read the table

USE SECONDARY ROLES NONE;

USE ROLE HS_ANALYST;

SELECT * FROM HR.employees ORDER BY name;

INSERT INTO HR.employees VALUES ('Hana','sales','hana@example.com');
-- no write permission
SQL
```

**Output**

```text
GRANT USAGE  ON WAREHOUSE HS_WH        TO ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
GRANT USAGE  ON DATABASE  HS_DB        TO ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
GRANT USAGE  ON SCHEMA    HS_DB.HR     TO ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
GRANT SELECT ON TABLE     HR.employees TO ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
USE SECONDARY ROLES NONE;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
USE ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT * FROM HR.employees ORDER BY name;
+-----------------------------------+
| NAME | DEPT    | EMAIL            |
|------+---------+------------------|
| Jun  | sales   | jun@example.com  |
| Mina | sales   | mina@example.com |
| Sora | finance | sora@example.com |
+-----------------------------------+
INSERT INTO HR.employees VALUES ('Hana','sales','hana@example.com');
╭─ Error ──────────────────────────────────────────────────────────────────────╮
│ 003001 (42501): 01c952e4-0308-6509-0000-0003e406482d: SQL access control     │
│ error:                                                                       │
│ Insufficient privileges to operate on table 'EMPLOYEES'. Your primary role   │
│ HS_ANALYST must have INSERT granted on TABLE HS_DB.HR.EMPLOYEES.             │
╰──────────────────────────────────────────────────────────────────────────────╯
To send feedback about Snowflake CLI: snow feedback
```

**Explanation**

Reading works. `INSERT` was not granted, so the last statement fails as intended.

## 8-4. When secondary roles hide a missing privilege

Repeat the `INSERT` that was blocked in 8-3 with secondary roles turned on, and see whether the result changes.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
USE ROLE HS_ANALYST;
-- this time, without SECONDARY ROLES NONE

SELECT CURRENT_ROLE() AS primary_role, CURRENT_SECONDARY_ROLES() AS secondary;

BEGIN;

INSERT INTO HR.employees VALUES ('Hana','sales','hana@example.com');
-- this succeeds

ROLLBACK;
-- undo, since this is only a test
SQL
```

**Output**

```text
USE ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT CURRENT_ROLE() AS primary_role, CURRENT_SECONDARY_ROLES() AS secondary;
+----------------------------------------------------------------+
| PRIMARY_ROLE | SECONDARY                                       |
|--------------+-------------------------------------------------|
| HS_ANALYST   | {"roles":"ORGADMIN,ACCOUNTADMIN","value":"ALL"} |
+----------------------------------------------------------------+
BEGIN;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
INSERT INTO HR.employees VALUES ('Hana','sales','hana@example.com');
+-------------------------+
| number of rows inserted |
|-------------------------|
| 1                       |
+-------------------------+
ROLLBACK;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
```

**Explanation**

The `INSERT` that just failed now succeeds. By default the user has all of their roles active as secondary roles (`ALL`), so the privileges of `ACCOUNTADMIN` also applied. **When testing permissions, always run `USE SECONDARY ROLES NONE` first.**

## 8-5. Grant access to tables created later

Set up read access that applies automatically to future tables, then create a new table and check that the role can read it at once.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
GRANT SELECT ON FUTURE TABLES IN SCHEMA HS_DB.HR TO ROLE HS_ANALYST;
-- FUTURE : grant automatically on tables created in this schema from now on

CREATE OR REPLACE TABLE HR.departments AS SELECT DISTINCT dept FROM HR.employees;

USE SECONDARY ROLES NONE;

USE ROLE HS_ANALYST;

SELECT * FROM HR.departments ORDER BY dept;
-- a new table with no grant of its own
SQL
```

**Output**

```text
GRANT SELECT ON FUTURE TABLES IN SCHEMA HS_DB.HR TO ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
CREATE OR REPLACE TABLE HR.departments AS SELECT DISTINCT dept FROM HR.employees;
+-----------------------------------------+
| status                                  |
|-----------------------------------------|
| Table DEPARTMENTS successfully created. |
+-----------------------------------------+
USE SECONDARY ROLES NONE;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
USE ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT * FROM HR.departments ORDER BY dept;
+---------+
| DEPT    |
|---------|
| finance |
| sales   |
+---------+
```

**Explanation**

`FUTURE` applies only to tables created afterwards. Existing tables need a separate `GRANT SELECT ON ALL TABLES IN SCHEMA ...`, so the two are usually used together.

## 8-6. Hide column values (masking policy)

Attach a masking rule to the email column, and compare what an administrator and `HS_ANALYST` see.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname HR -i <<'SQL'
CREATE OR REPLACE MASKING POLICY mask_email AS (val VARCHAR) RETURNS VARCHAR ->
  CASE WHEN CURRENT_ROLE() = 'ACCOUNTADMIN' THEN val
       ELSE REGEXP_REPLACE(val, '^[^@]+', '***') END;
-- A rule that takes a value and returns the value to show
-- CASE WHEN CURRENT_ROLE() = 'ACCOUNTADMIN' THEN val : administrators see the original
-- ELSE REGEXP_REPLACE(val, '^[^@]+', '***') END      : everyone else: hide the part before @

ALTER TABLE employees MODIFY COLUMN email SET MASKING POLICY mask_email;
-- attach to the column

SELECT CURRENT_ROLE() AS role, * FROM employees ORDER BY name;

USE SECONDARY ROLES NONE;

USE ROLE HS_ANALYST;

SELECT CURRENT_ROLE() AS role, * FROM employees ORDER BY name;
SQL
```

**Output**

```text
CREATE OR REPLACE MASKING POLICY mask_email AS (val VARCHAR) RETURNS VARCHAR ->
  CASE WHEN CURRENT_ROLE() = 'ACCOUNTADMIN' THEN val
       ELSE REGEXP_REPLACE(val, '^[^@]+', '***') END;
+-------------------------------------------------+
| status                                          |
|-------------------------------------------------|
| Masking policy MASK_EMAIL successfully created. |
+-------------------------------------------------+
ALTER TABLE employees MODIFY COLUMN email SET MASKING POLICY mask_email;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT CURRENT_ROLE() AS role, * FROM employees ORDER BY name;
+--------------------------------------------------+
| ROLE         | NAME | DEPT    | EMAIL            |
|--------------+------+---------+------------------|
| ACCOUNTADMIN | Jun  | sales   | jun@example.com  |
| ACCOUNTADMIN | Mina | sales   | mina@example.com |
| ACCOUNTADMIN | Sora | finance | sora@example.com |
+--------------------------------------------------+
USE SECONDARY ROLES NONE;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
USE ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT CURRENT_ROLE() AS role, * FROM employees ORDER BY name;
+-----------------------------------------------+
| ROLE       | NAME | DEPT    | EMAIL           |
|------------+------+---------+-----------------|
| HS_ANALYST | Jun  | sales   | ***@example.com |
| HS_ANALYST | Mina | sales   | ***@example.com |
| HS_ANALYST | Sora | finance | ***@example.com |
+-----------------------------------------------+
```

**Explanation**

The same query on the same table shows different emails depending on the role. The stored data does not change. This feature requires Enterprise edition or higher.

## 8-7. Hide rows (row access policy)

Attach a rule that filters rows by department, and compare how many rows an administrator and `HS_ANALYST` see.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname HR -i <<'SQL'
CREATE OR REPLACE ROW ACCESS POLICY only_sales AS (d VARCHAR) RETURNS BOOLEAN ->
  CURRENT_ROLE() = 'ACCOUNTADMIN' OR d = 'sales';
-- Create a rule that checks each row and shows only the rows that return TRUE
--   only_sales      : the name of the rule
--   (d VARCHAR)     : the value the rule receives. d holds the dept of the row being checked (connected in ALTER TABLE below)
--   RETURNS BOOLEAN : the result is TRUE (visible) or FALSE (hidden)
--   ->              : the condition to check comes after this
-- CURRENT_ROLE() = 'ACCOUNTADMIN' OR d = 'sales' : TRUE if the current role is ACCOUNTADMIN, or if the row's department is sales

ALTER TABLE employees ADD ROW ACCESS POLICY only_sales ON (dept);
-- pass the dept column as d

SELECT CURRENT_ROLE() AS role, COUNT(*) AS visible_rows FROM employees;

USE SECONDARY ROLES NONE;

USE ROLE HS_ANALYST;

SELECT CURRENT_ROLE() AS role, COUNT(*) AS visible_rows FROM employees;
SQL
```

**Output**

```text
CREATE OR REPLACE ROW ACCESS POLICY only_sales AS (d VARCHAR) RETURNS BOOLEAN ->
  CURRENT_ROLE() = 'ACCOUNTADMIN' OR d = 'sales';
+---------------------------------------------------------+
| status                                                  |
|---------------------------------------------------------|
| Row access policy 'ONLY_SALES' is successfully created. |
+---------------------------------------------------------+
ALTER TABLE employees ADD ROW ACCESS POLICY only_sales ON (dept);
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT CURRENT_ROLE() AS role, COUNT(*) AS visible_rows FROM employees;
+-----------------------------+
| ROLE         | VISIBLE_ROWS |
|--------------+--------------|
| ACCOUNTADMIN | 3            |
+-----------------------------+
USE SECONDARY ROLES NONE;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
USE ROLE HS_ANALYST;
+----------------------------------+
| status                           |
|----------------------------------|
| Statement executed successfully. |
+----------------------------------+
SELECT CURRENT_ROLE() AS role, COUNT(*) AS visible_rows FROM employees;
+---------------------------+
| ROLE       | VISIBLE_ROWS |
|------------+--------------|
| HS_ANALYST | 2            |
+---------------------------+
```

**Explanation**

Each row is checked like this. Matching either condition makes it visible.

| Row | Value in `d` | Queried as `ACCOUNTADMIN` | Queried as `HS_ANALYST` |
|---|---|---|---|
| Mina | `sales` | Visible | Visible |
| Jun | `sales` | Visible | Visible |
| Sora | `finance` | Visible (the role matches) | Hidden (neither matches) |

For `HS_ANALYST`, the finance row does not seem to exist. This is the same idea as Row Level Security (RLS) in PostgreSQL. It also requires Enterprise edition or higher.

---

[Previous](07-time-travel-clone.md) | [Contents](README.md) | [Next](09-pipelines.md)
