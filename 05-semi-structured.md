# 5. Working with JSON (VARIANT)

Store JSON without defining its structure first, then query it with SQL.

## At a glance

```text
Raw JSON ──▶ one VARIANT column ──▶  payload:user.name::STRING   read a value by path (5-2)
                                ──▶  LATERAL FLATTEN(items)      turn an array into rows (5-3)
                                ──▶  view                        present it as a table (5-5)
```

| Syntax | Meaning |
|---|---|
| `payload:a.b` | A path inside the JSON |
| `payload:items[0]` | The first element of an array |
| `::STRING` | Convert the data type |

## 5-1. Store JSON

Store three JSON documents with different structures in a single `VARIANT` column, and read one of them back.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB -i <<'SQL'
CREATE OR REPLACE SCHEMA HS_DB.EVENTS;

CREATE OR REPLACE TABLE EVENTS.raw (id INT, payload VARIANT);
-- VARIANT: a type that holds any JSON

INSERT INTO EVENTS.raw
SELECT column1, PARSE_JSON(column2) FROM VALUES
 (1, '{"user":{"name":"Mina","city":"Seoul"},"type":"order","items":[{"sku":"A1","qty":2},{"sku":"B7","qty":1}]}'),
 (2, '{"user":{"name":"Jun"},"type":"order","items":[{"sku":"A1","qty":5}]}'),
 (3, '{"user":{"name":"Sora","city":"Busan"},"type":"login","device":"iPhone"}');
-- PARSE_JSON : converts text to JSON. It is not allowed in VALUES, so insert through SELECT

SELECT * FROM EVENTS.raw WHERE id = 3;
SQL
```

**Output**

```text
CREATE OR REPLACE SCHEMA HS_DB.EVENTS;
+-------------------------------------+
| status                              |
|-------------------------------------|
| Schema EVENTS successfully created. |
+-------------------------------------+
CREATE OR REPLACE TABLE EVENTS.raw (id INT, payload VARIANT);
+---------------------------------+
| status                          |
|---------------------------------|
| Table RAW successfully created. |
+---------------------------------+
INSERT INTO EVENTS.raw
SELECT column1, PARSE_JSON(column2) FROM VALUES
 (1, '{"user":{"name":"Mina","city":"Seoul"},"type":"order","items":[{"sku":"A1","qty":2},{"sku":"B7","qty":1}]}'),
 (2, '{"user":{"name":"Jun"},"type":"order","items":[{"sku":"A1","qty":5}]}'),
 (3, '{"user":{"name":"Sora","city":"Busan"},"type":"login","device":"iPhone"}');
+-------------------------+
| number of rows inserted |
|-------------------------|
| 3                       |
+-------------------------+
SELECT * FROM EVENTS.raw WHERE id = 3;
+----------------------------+
| ID | PAYLOAD               |
|----+-----------------------|
| 3  | {                     |
|    |   "device": "iPhone", |
|    |   "type": "login",    |
|    |   "user": {           |
|    |     "city": "Busan",  |
|    |     "name": "Sora"    |
|    |   }                   |
|    | }                     |
+----------------------------+
```

**Explanation**

The three JSON documents have different structures, and all were stored as they are. Event 2 has no `city`, and event 3 has `device` instead of `items`.

## 5-2. Read values by path

Read the name, city, and product code by path, and see the effect of casting and what happens when a key is missing.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname EVENTS -i <<'SQL'
SELECT id,
       payload:user.name          AS raw_name,
       payload:user.name::STRING  AS name,
       payload:user.city::STRING  AS city,
       payload:items[0].sku::STRING AS first_sku,
       payload:User.name::STRING  AS wrong_case
FROM raw ORDER BY id;
-- raw_name   : before casting: a JSON value with quotes
-- name       : after casting: a plain string
-- city       : a missing key gives NULL, not an error
-- wrong_case : keys are case-sensitive
SQL
```

**Output**

```text
SELECT id,
       payload:user.name          AS raw_name,
       payload:user.name::STRING  AS name,
       payload:user.city::STRING  AS city,
       payload:items[0].sku::STRING AS first_sku,
       payload:User.name::STRING  AS wrong_case
FROM raw ORDER BY id;
+-------------------------------------------------------+
| ID | RAW_NAME | NAME | CITY  | FIRST_SKU | WRONG_CASE |
|----+----------+------+-------+-----------+------------|
| 1  | "Mina"   | Mina | Seoul | A1        | None       |
| 2  | "Jun"    | Jun  | None  | A1        | None       |
| 3  | "Sora"   | Sora | Busan | None      | None       |
+-------------------------------------------------------+
```

**Explanation**

A missing key and a key with the wrong case both give `NULL` (shown as `None`) without an error, so typos are hard to notice. Cast values with `::` before comparing or joining them.

## 5-3. Turn an array into rows

Orders hold several items in an array. Expand them so that each item becomes its own row.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname EVENTS -i <<'SQL'
SELECT r.id, r.payload:user.name::STRING AS name,
       f.index,
       f.value:sku::STRING AS sku,
       f.value:qty::INT    AS qty
FROM raw r, LATERAL FLATTEN(input => r.payload:items) f
ORDER BY r.id, f.index;
-- f.index                    : position in the array, starting at 0
-- f.value:sku::STRING AS sku : a value in the flattened element
-- LATERAL FLATTEN            : expand the array of each row and join it to that row
SQL
```

**Output**

```text
SELECT r.id, r.payload:user.name::STRING AS name,
       f.index,
       f.value:sku::STRING AS sku,
       f.value:qty::INT    AS qty
FROM raw r, LATERAL FLATTEN(input => r.payload:items) f
ORDER BY r.id, f.index;
+-------------------------------+
| ID | NAME | INDEX | SKU | QTY |
|----+------+-------+-----+-----|
| 1  | Mina | 0     | A1  | 2   |
| 1  | Mina | 1     | B7  | 1   |
| 2  | Jun  | 0     | A1  | 5   |
+-------------------------------+
```

**Explanation**

Event 1 has two items, so it became two rows. Event 3 has no `items` and disappears. To keep it, use `FLATTEN(input => ..., OUTER => TRUE)`.

## 5-4. Find out which keys exist

Count which keys appear in the stored JSON, with which data types and how often.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname EVENTS -i <<'SQL'
SELECT f.key, TYPEOF(f.value) AS type, COUNT(*) AS events
FROM raw r, LATERAL FLATTEN(input => r.payload) f
GROUP BY ALL ORDER BY events DESC, f.key;
-- Flattening a JSON object gives one row per top-level key
-- GROUP BY ALL : group by every column that is not an aggregate
SQL
```

**Output**

```text
SELECT f.key, TYPEOF(f.value) AS type, COUNT(*) AS events
FROM raw r, LATERAL FLATTEN(input => r.payload) f
GROUP BY ALL ORDER BY events DESC, f.key;
+---------------------------+
| KEY    | TYPE    | EVENTS |
|--------+---------+--------|
| type   | VARCHAR | 3      |
| user   | OBJECT  | 3      |
| items  | ARRAY   | 2      |
| device | VARCHAR | 1      |
+---------------------------+
```

**Explanation**

This is useful for learning the structure of unfamiliar JSON. Every event has `user` and `type`; the other keys appear only in some.

## 5-5. Present clean columns through a view

Save the flattening query as a view, then query it like an ordinary table to total the quantity per product.

**Input**

```bash
snow sql --warehouse HS_WH --dbname HS_DB --schemaname EVENTS -i <<'SQL'
CREATE OR REPLACE VIEW order_items AS
SELECT r.id AS event_id, r.payload:user.name::STRING AS customer,
       f.value:sku::STRING AS sku, f.value:qty::INT AS qty
FROM raw r, LATERAL FLATTEN(input => r.payload:items) f
WHERE r.payload:type = 'order';

SELECT sku, SUM(qty) AS total_qty FROM order_items GROUP BY sku ORDER BY sku;
SQL
```

**Output**

```text
CREATE OR REPLACE VIEW order_items AS
SELECT r.id AS event_id, r.payload:user.name::STRING AS customer,
       f.value:sku::STRING AS sku, f.value:qty::INT AS qty
FROM raw r, LATERAL FLATTEN(input => r.payload:items) f
WHERE r.payload:type = 'order';
+----------------------------------------+
| status                                 |
|----------------------------------------|
| View ORDER_ITEMS successfully created. |
+----------------------------------------+
SELECT sku, SUM(qty) AS total_qty FROM order_items GROUP BY sku ORDER BY sku;
+-----------------+
| SKU | TOTAL_QTY |
|-----+-----------|
| A1  | 7         |
| B7  | 1         |
+-----------------+
```

**Explanation**

The raw data stays unchanged, and the view turns it into columns. Loading keeps working when new keys appear, and users do not need to know the JSON syntax. Values that are often used in filters are better stored in their own columns.

---

[Previous](04-loading.md) | [Contents](README.md) | [Next](06-storage-performance.md)
