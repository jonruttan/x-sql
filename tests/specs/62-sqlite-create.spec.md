# CREATE TABLE in a SQLite file
# @weight 3

In a session opened on a SQLite file, `CREATE TABLE` makes the table in
the file (`lib/sql/exec.x`, `lib/sql/sqlite-write.x`), as DuckDB makes
one in the database it uses: its row goes last in the schema, with the
statement in DuckDB's words and each column in the type DuckDB gives a
SQLite table, and the rows of `AS` a select statement go into its tree.
A name the file has a table or a view of already is refused in SQLite's
words, as DuckDB passes them on, but for `IF NOT EXISTS`, which makes
nothing, and `OR REPLACE`, which replaces a table and its indexes.

The cases work on a copy of the fixture, in the scratch directory, so
the fixture is never written.

## the copy

### a copy of the fixture is opened

```x
(import sql/base sql-open!)
(import sql/sqlite sql-sqlite-contents)
(def %62-copy
  (fn (_ from to)
    (let ((n (Assoc get (lit size) (File stat from))))
      (let ((buf (first (Bytes zeros n))) (in (File open from (lit rdonly))))
        (File read in buf n)
        (File close in)
        (let ((out (File open to (list (lit wronly) (lit creat) (lit trunc)))))
          (File write out buf n)
          (File close out))))))
(def %62-file (Str8 append sql-scratch "made.sqlite3"))
(%62-copy (Str8 append sql-fixtures "shop.sqlite3") %62-file)
; The schema's rows of the file, in its order
(def %62-objects (fn (_) (List map first (List ref 3 (sql-sqlite-contents %62-file)))))
; The names in the file's schema, in its order
(def %62-names (fn (_) (List map (fn (_ v) (rest (List second v))) (%62-objects))))
; The statement the schema keeps for the table NAME
(def %62-sql
  (fn (_ name)
    (rest (List ref 4 (List find (fn (_ v) (equal? (rest (List second v)) name)) (%62-objects))))))
(write (sql-open! %62-file))
```
---
    "made"

## tables made

### the statement is written in DuckDB's words, each column in the type DuckDB gives a SQLite table

```x
(sql "CREATE TABLE t1 (a INTEGER, b VARCHAR, c DOUBLE, d DECIMAL(8,2), e DATE, g BOOLEAN, h BLOB, \"select\" INTEGER, \"Col A\" TEXT)")
(write (%62-sql "t1"))
```
---
    "CREATE TABLE t1(a BIGINT, b VARCHAR, c DOUBLE, d VARCHAR, e VARCHAR, g BIGINT, h BLOB, \"select\" BIGINT, \"Col A\" VARCHAR)"

### and its row goes last in the schema

```x
(write (List last (%62-names)))
```
---
    "t1"

### a row put in it is read back in the file's types

```x
(sql "INSERT INTO t1 VALUES (1, 'x', 2.5, 3.25, DATE '2025-01-02', true, NULL, 7, 'y')")
(sql "SELECT * FROM t1")
```
---
```output
┌───────┬─────────┬────────┬─────────┬────────────┬───────┬──────┬────────┬─────────┐
│   a   │    b    │   c    │    d    │     e      │   g   │  h   │ select │  Col A  │
│ int64 │ varchar │ double │ varchar │  varchar   │ int64 │ blob │ int64  │ varchar │
├───────┼─────────┼────────┼─────────┼────────────┼───────┼──────┼────────┼─────────┤
│     1 │ x       │    2.5 │ 3.25    │ 2025-01-02 │     1 │ NULL │      7 │ y       │
└───────┴─────────┴────────┴─────────┴────────────┴───────┴──────┴────────┴─────────┘
```

### AS a select statement, its columns and its rows, a DATE kept as its text and a BOOLEAN as a number

```x
(sql "CREATE TABLE t3 AS SELECT id, name, balance, joined, vip FROM customers WHERE id < 3")
(sql "SELECT * FROM t3")
```
---
```output
┌───────┬─────────┬─────────┬────────────┬───────┐
│  id   │  name   │ balance │   joined   │  vip  │
│ int64 │ varchar │ double  │  varchar   │ int64 │
├───────┼─────────┼─────────┼────────────┼───────┤
│     1 │ Ida     │   120.5 │ 2024-03-04 │     1 │
│     2 │ Bo      │     0.0 │ 2023-11-30 │     0 │
└───────┴─────────┴─────────┴────────────┴───────┘
```

### and a column named by a keyword is in double quotes

```x
(write (%62-sql "t3"))
```
---
    "CREATE TABLE t3(id BIGINT, \"name\" VARCHAR, balance DOUBLE, joined VARCHAR, vip BIGINT)"

### IF NOT EXISTS of a table the file has makes nothing

```x
(sql "CREATE TABLE IF NOT EXISTS customers (x INTEGER)")
(sql "SELECT count(*) AS n FROM customers")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│     5 │
└───────┘
```

### OR REPLACE replaces a table, its index going with it, and the new one goes last

```x
(sql "CREATE OR REPLACE TABLE orders AS SELECT 1 AS x")
(write (%62-names))
```
---
    ("customers" "sqlite_autoindex_customers_1" "products" "shelves" "order_lines" "sqlite_autoindex_order_lines_1" "measurements" "documents" "loose" "files" "big_spenders" "order_totals" "shouted" "t1" "t3" "orders")

### and has its rows

```x
(sql "SELECT * FROM orders")
```
---
```output
┌───────┐
│   x   │
│ int64 │
├───────┤
│     1 │
└───────┘
```

### a session opened on the file again finds the tables made

```x
(sql "DETACH made")
(sql-open! %62-file)
(sql "SELECT (SELECT count(*) FROM t1) AS t1, (SELECT count(*) FROM t3) AS t3, (SELECT sum(x) FROM orders) AS orders")
```
---
```output
┌───────┬───────┬────────┐
│  t1   │  t3   │ orders │
│ int64 │ int64 │ int128 │
├───────┼───────┼────────┤
│     1 │     2 │      1 │
└───────┴───────┴────────┘
```

## refused, the file as it was

### a table the file has

```x
(sql "CREATE TABLE t3 (x INTEGER)")
```
---
```output
Invalid Error: Failed to execute query: table t3 already exists
```

### in any case, named as the statement names it

```x
(sql "CREATE TABLE Customers (x INTEGER)")
```
---
```output
Invalid Error: Failed to execute query: table Customers already exists
```

### a view the file has

```x
(sql "CREATE TABLE big_spenders (x INTEGER)")
```
---
```output
Invalid Error: Failed to execute query: view big_spenders already exists
```

### and OR REPLACE of one

```x
(sql "CREATE OR REPLACE TABLE big_spenders (x INTEGER)")
```
---
```output
Invalid Error: Failed to execute query: use DROP VIEW to delete view big_spenders
```

### and the schema is as the last CREATE left it

```x
(write (List length (%62-names)))
```
---
    16

## types of one's own

### a SQLite file holds none

```x
(sql "CREATE TYPE mood AS ENUM ('sad', 'ok')")
```
---
```output
Binder Error: SQLite databases do not support creating types
```

### a column of an ENUM is one of text in the file

```x
(sql "CREATE TABLE moods (m ENUM('sad', 'ok')); INSERT INTO moods VALUES ('ok'); SELECT m FROM moods")
```
---
```output
┌─────────┐
│    m    │
│ varchar │
├─────────┤
│ ok      │
└─────────┘
```
