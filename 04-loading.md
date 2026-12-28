# 4. Loading files (stages and COPY)

Load CSV files from the Mac into a Snowflake table, and see what happens with repeated loads and bad rows.

## At a glance

```text
CSV on Mac ──PUT──▶ stage (file storage) ──COPY INTO──▶ table
CSV on Mac ◀──GET── stage                ◀──COPY INTO── table
```

| Object | Role |
|---|---|
| Stage | Holds files. An internal stage is inside Snowflake; an external stage points to S3 or similar |
| File format | Rules for reading a file, such as the delimiter and header |
| `COPY INTO` | Bulk copy between files and tables. It remembers the files it has loaded |

## Why use a stage?

`COPY INTO` runs on Snowflake's servers, so it cannot read files on your Mac directly. You first upload them to a stage, a place the servers can read. This has two benefits:

- **Bulk loads are fast.** Several files are read in parallel. Large data has to be split into multiple files to benefit; for one small file there is little difference.
- **Retrying after an error is safe.** `COPY INTO` remembers the files it has loaded, so if a load fails partway, running the same command again loads only the remaining files (4-4). It can also skip just the bad rows (4-6).

For a few rows, a plain `INSERT` without a stage is enough.

## 4-1. Create sample CSV files

Create two files on the Mac for loading practice: one valid, and one with a deliberate error.

**Input**

```bash
mkdir -p data    # -p : no error if the folder already exists
# A valid file
cat > data/sales_1.csv <<'CSV'
id,product,amount,sold_on
1,keyboard,45000,2026-12-01
2,mouse,22000,2026-12-01
3,"monitor, 27inch",310000,2026-12-02
CSV
# A file with a deliberate error: the amount in row 5 is not a number
cat > data/sales_2.csv <<'CSV'
id,product,amount,sold_on
4,webcam,78000,2026-12-03
5,desk,not_a_number,2026-12-03
6,chair,150000,2026-12-04
CSV
wc -l data/sales_*.csv    # lines per file, including the header
```

**Output**

```text
       4 data/sales_1.csv
       4 data/sales_2.csv
       8 total
```

**Explanation**

`"monitor, 27inch"` contains a comma, so it is wrapped in double quotes. The file format has to describe this rule.

## 4-2. Create a table, a file format, and a stage

Create the three things needed for loading: a table for the data, rules for reading the CSV, and a stage to hold the files.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
CREATE OR REPLACE SCHEMA HS_DB.LOAD;

CREATE OR REPLACE TABLE LOAD.sales (id INT, product VARCHAR, amount NUMBER, sold_on DATE);

CREATE OR REPLACE FILE FORMAT LOAD.csv_fmt
  TYPE = CSV
  SKIP_HEADER = 1
  FIELD_OPTIONALLY_ENCLOSED_BY = '"';
-- SKIP_HEADER = 1                    : skip the first line (header)
-- FIELD_OPTIONALLY_ENCLOSED_BY = '"' : allow values wrapped in double quotes

CREATE OR REPLACE STAGE LOAD.sales_stage FILE_FORMAT = LOAD.csv_fmt;
-- internal stage
SQL
```

**Output**

```text
CREATE OR REPLACE SCHEMA HS_DB.LOAD;
+-----------------------------------+
| status                            |
|-----------------------------------|
| Schema LOAD successfully created. |
+-----------------------------------+
CREATE OR REPLACE TABLE LOAD.sales (id INT, product VARCHAR, amount NUMBER, sold_on DATE);
+-----------------------------------+
| status                            |
|-----------------------------------|
| Table SALES successfully created. |
+-----------------------------------+
CREATE OR REPLACE FILE FORMAT LOAD.csv_fmt
  TYPE = CSV
  SKIP_HEADER = 1
  FIELD_OPTIONALLY_ENCLOSED_BY = '"';
+-------------------------------------------+
| status                                    |
|-------------------------------------------|
| File format CSV_FMT successfully created. |
+-------------------------------------------+
CREATE OR REPLACE STAGE LOAD.sales_stage FILE_FORMAT = LOAD.csv_fmt;
+----------------------------------------------+
| status                                       |
|----------------------------------------------|
| Stage area SALES_STAGE successfully created. |
+----------------------------------------------+
```

**Explanation**

A file format saved as an object can be reused by several stages and `COPY` statements.

## 4-3. Upload a file (PUT)

Upload the valid file to the stage, and preview its contents with SQL before loading it into the table.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname LOAD -i <<'SQL'
PUT file://data/sales_1.csv @sales_stage AUTO_COMPRESS = TRUE OVERWRITE = TRUE;
-- file://  : a file on this computer (relative to the current folder).   @name : a stage
-- AUTO_COMPRESS : gzip while uploading (default TRUE).  OVERWRITE : replace a file with the same name

LIST @sales_stage;
-- files in the stage

SELECT $1, $2, $3 FROM @sales_stage/sales_1.csv.gz;
-- query the file before loading. $1 is the first column
SQL
```

**Output**

```text
PUT file://data/sales_1.csv @sales_stage AUTO_COMPRESS = TRUE OVERWRITE = TRUE;
+-------------------------------------------------------------------------------------------------------------------------+
| source      | target         | source_size | target_size | source_compression | target_compression | status   | message |
|-------------+----------------+-------------+-------------+--------------------+--------------------+----------+---------|
| sales_1.csv | sales_1.csv.gz | 117         | 128         | NONE               | GZIP               | UPLOADED |         |
+-------------------------------------------------------------------------------------------------------------------------+
LIST @sales_stage;
+------------------------------------------------------------------------------------------------------+
| name                       | size | md5                              | last_modified                 |
|----------------------------+------+----------------------------------+-------------------------------|
| sales_stage/sales_1.csv.gz | 128  | 27245411fd62e56ab39222b095bc8b91 | Sat, 26 Dec 2026 07:31:00 GMT |
+------------------------------------------------------------------------------------------------------+
SELECT $1, $2, $3 FROM @sales_stage/sales_1.csv.gz;
+-------------------------------+
| $1 | $2              | $3     |
|----+-----------------+--------|
| 1  | keyboard        | 45000  |
| 2  | mouse           | 22000  |
| 3  | monitor, 27inch | 310000 |
+-------------------------------+
```

**Explanation**

The table is still empty. Files in a stage can be read with `SELECT`, which is a good way to check the format before loading.

## 4-4. Load the table, then run the same command again

Load the staged file into the table, then run the same command again to see whether the data is duplicated.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname LOAD -i <<'SQL'
COPY INTO sales FROM @sales_stage;
-- first run: loads the file

COPY INTO sales FROM @sales_stage;
-- second run: same file

SELECT * FROM sales ORDER BY id;
SQL
```

**Output**

```text
COPY INTO sales FROM @sales_stage;
+--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------+
| file                       | status | rows_parsed | rows_loaded | error_limit | errors_seen | first_error | first_error_line | first_error_character | first_error_column_name |
|----------------------------+--------+-------------+-------------+-------------+-------------+-------------+------------------+-----------------------+-------------------------|
| sales_stage/sales_1.csv.gz | LOADED | 3           | 3           | 1           | 0           | None        | None             | None                  | None                    |
+--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------+
COPY INTO sales FROM @sales_stage;
+---------------------------------------+
| status                                |
|---------------------------------------|
| Copy executed with 0 files processed. |
+---------------------------------------+
SELECT * FROM sales ORDER BY id;
+--------------------------------------------+
| ID | PRODUCT         | AMOUNT | SOLD_ON    |
|----+-----------------+--------+------------|
| 1  | keyboard        | 45000  | 2026-12-01 |
| 2  | mouse           | 22000  | 2026-12-01 |
| 3  | monitor, 27inch | 310000 | 2026-12-02 |
+--------------------------------------------+
```

**Explanation**

There are only 3 rows after two runs, because the table remembers loaded files for 64 days. The check is per **file**, not per row: the same content under another file name is loaded again as duplicates. `FORCE = TRUE` ignores the history and reloads.

## 4-5. A file with a bad row

Upload the file whose amount is not a number in one row, load it without any options, and see what error appears.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname LOAD -i <<'SQL'
PUT file://data/sales_2.csv @sales_stage OVERWRITE = TRUE;

COPY INTO sales FROM @sales_stage;
-- ON_ERROR defaults to ABORT_STATEMENT
SQL
```

**Output**

```text
PUT file://data/sales_2.csv @sales_stage OVERWRITE = TRUE;
+-------------------------------------------------------------------------------------------------------------------------+
| source      | target         | source_size | target_size | source_compression | target_compression | status   | message |
|-------------+----------------+-------------+-------------+--------------------+--------------------+----------+---------|
| sales_2.csv | sales_2.csv.gz | 109         | 128         | NONE               | GZIP               | UPLOADED |         |
+-------------------------------------------------------------------------------------------------------------------------+
COPY INTO sales FROM @sales_stage;
╭─ Error ──────────────────────────────────────────────────────────────────────╮
│ 100038 (22018): 01c952e3-0308-6509-0000-0003e4064649: Numeric value          │
│ 'not_a_number' is not recognized                                             │
│   File 'sales_2.csv.gz', line 3, character 8                                 │
│   Row 2, column "SALES"["AMOUNT":3]                                          │
│   If you would like to continue loading when an error is encountered, use    │
│ other values such as 'SKIP_FILE' or 'CONTINUE' for the ON_ERROR option. For  │
│ more information on loading options, please run 'info loading_data' in a SQL │
│ client.                                                                      │
╰──────────────────────────────────────────────────────────────────────────────╯
To send feedback about Snowflake CLI: snow feedback
```

**Explanation**

This failure is intended. One error stops the whole statement, so no row of this file was loaded. The message gives the file, line, and column.

## 4-6. Load only the valid rows

Load the file that failed in 4-5 again, this time with an option that skips only the bad row.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname LOAD -i <<'SQL'
COPY INTO sales FROM @sales_stage ON_ERROR = CONTINUE
  ->> SELECT "file", "status", "rows_parsed", "rows_loaded", "errors_seen" FROM $1;
-- ON_ERROR = CONTINUE : skip only the bad rows

SELECT * FROM sales ORDER BY id;
SQL
```

**Output**

```text
COPY INTO sales FROM @sales_stage ON_ERROR = CONTINUE
  ->> SELECT "file", "status", "rows_parsed", "rows_loaded", "errors_seen" FROM $1;
+-----------------------------------------------------------------------------------------+
| file                       | status           | rows_parsed | rows_loaded | errors_seen |
|----------------------------+------------------+-------------+-------------+-------------|
| sales_stage/sales_2.csv.gz | PARTIALLY_LOADED | 3           | 2           | 1           |
+-----------------------------------------------------------------------------------------+
SELECT * FROM sales ORDER BY id;
+--------------------------------------------+
| ID | PRODUCT         | AMOUNT | SOLD_ON    |
|----+-----------------+--------+------------|
| 1  | keyboard        | 45000  | 2026-12-01 |
| 2  | mouse           | 22000  | 2026-12-01 |
| 3  | monitor, 27inch | 310000 | 2026-12-02 |
| 4  | webcam          | 78000  | 2026-12-03 |
| 6  | chair           | 150000 | 2026-12-04 |
+--------------------------------------------+
```

**Explanation**

The status is `PARTIALLY_LOADED`, and only row 5 is missing. This file now counts as loaded, so row 5 needs a corrected file to be uploaded again. Skipped rows are easy to miss; keep the default when accuracy matters.

## 4-7. Export to a file

Go in the other direction: write the table to a CSV file and download it to the Mac.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname LOAD -i <<'SQL'
COPY INTO @sales_stage/export/sales.csv
FROM (SELECT * FROM sales ORDER BY id)
FILE_FORMAT = (TYPE = CSV COMPRESSION = NONE
               FIELD_OPTIONALLY_ENCLOSED_BY = '"')
HEADER = TRUE  SINGLE = TRUE  OVERWRITE = TRUE;
-- COPY INTO @sales_stage/...   : reverse the direction to export
-- COMPRESSION = NONE           : no compression
-- FIELD_OPTIONALLY_ENCLOSED_BY : wrap strings in double quotes
-- HEADER, SINGLE               : include a header, write one file

GET @sales_stage/export/sales.csv file://data/;
-- download to the Mac
SQL
cat data/sales.csv
```

**Output**

```text
COPY INTO @sales_stage/export/sales.csv
FROM (SELECT * FROM sales ORDER BY id)
FILE_FORMAT = (TYPE = CSV COMPRESSION = NONE
               FIELD_OPTIONALLY_ENCLOSED_BY = '"')
HEADER = TRUE  SINGLE = TRUE  OVERWRITE = TRUE;
+--------------------------------------------+
| rows_unloaded | input_bytes | output_bytes |
|---------------+-------------+--------------|
| 5             | 195         | 195          |
+--------------------------------------------+
GET @sales_stage/export/sales.csv file://data/;
+-----------------------------------------+
| file      | size | status     | message |
|-----------+------+------------+---------|
| sales.csv | 195  | DOWNLOADED |         |
+-----------------------------------------+
"ID","PRODUCT","AMOUNT","SOLD_ON"
1,"keyboard",45000,"2026-12-01"
2,"mouse",22000,"2026-12-01"
3,"monitor, 27inch",310000,"2026-12-02"
4,"webcam",78000,"2026-12-03"
6,"chair",150000,"2026-12-04"
```

**Explanation**

Without `FIELD_OPTIONALLY_ENCLOSED_BY`, the value is written as `monitor\, 27inch`, with a backslash before the comma. Other programs may read such a file incorrectly.

Without `SINGLE`, large data is written to several files in parallel, which is faster. For loading, the recommendation is also to split data into several files of about 100–250 MB compressed.

---

[Previous](03-database-design.md) | [Contents](README.md) | [Next](05-semi-structured.md)
