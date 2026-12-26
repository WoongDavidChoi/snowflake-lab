# Snowflake Hands-on Lab

Each step shows the **input** (command with comments), the **output** (actual result), and an **explanation**.

| # | Scenario | Goal |
|---|---|---|
| 0 | [Setup](00-setup.md) | Install the CLI and run a first SQL statement. |
| 1 | [Architecture](01-architecture.md) | See the three layers: storage, compute, and services. |
| 2 | [Warehouses](02-warehouse.md) | Create, start, stop, and resize compute. |
| 3 | [Database and table design](03-database-design.md) | Create tables and views, and see how they differ from a typical database. |
| 4 | [Loading files](04-loading.md) | Upload CSV files and load them into a table. |
| 5 | [Working with JSON](05-semi-structured.md) | Store JSON as it is and query it with SQL. |
| 6 | [Storage and performance](06-storage-performance.md) | See how queries are fast without indexes. |
| 7 | [Time Travel and cloning](07-time-travel-clone.md) | Undo mistakes and clone data without copying it. |
| 8 | [Access control](08-access-control.md) | Show different data to different roles. |
| 9 | [Automated pipelines](09-pipelines.md) | Process only new data, automatically. |
| 10 | [Cost and operations](10-cost-operations.md) | Check usage and set limits. |

## Key points

1. **Storage and compute are separate.** Suspending a warehouse does not affect the data (scenario 1, 2-5).
2. **Compute is billed for the time a warehouse is on,** not for the number of queries (scenario 2).
3. **Primary keys do not block duplicates.** Handle them with `MERGE` or `QUALIFY` (3-3, 3-7).
4. **Storage order matters instead of indexes.** The same query read 1 partition or all 16, depending on the order (6-2).
5. **Turn off secondary roles when testing permissions.** Otherwise administrator privileges are mixed in (8-4).

## Before you start

- **Environment:** Snowflake 10.44.109 in AWS Sydney, Snowflake CLI 3.36.0, macOS. Run on 2026-12-26.
- **Where to run:** in a terminal, from this folder. Scenario 4 creates sample files in `data/`.
- **Order:** run scenarios 2 (`HS_WH`) and 3 (`HS_DB`) first. Scenarios 4–9 are independent of each other, but run the steps within each one in order.
- **Running again:** most steps use `CREATE OR REPLACE`, so a scenario can be repeated from its first step.
- **Hidden values:** the organization, account, and user name are replaced with `<ORG>`, `<ACCOUNT>` (or `<ACCT>`), and `<USER>`.
- **Values that will differ:** run times, timestamps, query IDs, and credits.
- **Cost:** the lab uses credits. Stop the warehouse when you finish (10-5).
- **Cleanup:** `bash cleanup.sh` deletes only the lab objects, whose names start with `HS_`.
