# A session opened on a SQLite file
# @weight 3

`x -l sql -- file.db` and `.open file.db` open the session on a SQLite
file (`lib/sql/base.x`, `lib/sql/exec.x`): the file is attached under its
own name, and its tables are read by their bare names as well. `INSERT`
into one of its tables, `DELETE` from one, `UPDATE` of one and `DROP`
of one write the file (57-sqlite-write, 58-sqlite-delete,
59-sqlite-update, 60-sqlite-drop), and `CREATE TABLE` makes its table
in the file (62-sqlite-create); the other statements that write to it
are refused. A table the session made before the file was opened is
read before the file's of the same name.

The cases that make a table in the session let the file go first, so
that the fixture is never written.

This is x-sql's own: DuckDB's shell opens a DuckDB file this way, not a
SQLite one.

## the operand

### a path names a file, with or without sqlite:// or sqlite3:// before it

```x
(import sql/base sql-operand-file sql-open!)
(write (List map sql-operand-file
         (list "shop.sqlite3" "data/shop.db" "sqlite://shop.db" "sqlite3://data/shop.db")))
```
---
    ("shop.sqlite3" "data/shop.db" "shop.db" "data/shop.db")

### a server's URL, an option and an empty operand name none

```x
(write (List map sql-operand-file (list "postgres://me@host/shop" "-c" "")))
```
---
    (() () ())

## opened

### opening answers the name the file is attached under

```x
(write (sql-open! (Str8 append sql-fixtures "shop.sqlite3")))
```
---
    "shop"

### a table of the file is read by its bare name

```x
(sql "SELECT name FROM customers ORDER BY id LIMIT 2")
```
---
```output
┌─────────┐
│  name   │
│ varchar │
├─────────┤
│ Ida     │
│ Bo      │
└─────────┘
```

### and by the file's name before it

```x
(sql "SELECT count(*) AS n FROM shop.orders")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│     4 │
└───────┘
```

### a join reads two of its tables

```x
(sql "SELECT count(*) AS n FROM orders o JOIN customers c ON o.customer_id = c.id")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│     4 │
└───────┘
```

### a table made in the session before the file is opened, with the same name, is read first

```x
(sql "DETACH shop")
(sql "CREATE OR REPLACE TABLE customers AS SELECT 'here' AS name")
(sql-open! (Str8 append sql-fixtures "shop.sqlite3"))
(sql "SELECT name FROM customers; DROP TABLE customers")
```
---
```output
┌─────────┐
│  name   │
│ varchar │
├─────────┤
│ here    │
└─────────┘
```

### .tables lists the file's tables by the bare names a statement reads them by

```x
(sql-eval-line ".tables")
```
---
```output
big_spenders
customers
documents
files
loose
measurements
order_lines
order_totals
orders
products
shelves
shouted
```

### .schema takes a bare name, and shows the table under it

```x
(sql-eval-line ".schema customers")
```
---
```output
CREATE TABLE customers(id BIGINT, name VARCHAR, email VARCHAR, joined DATE, vip BIGINT, balance DOUBLE);
```

### and the file's name before it, as written

```x
(sql-eval-line ".schema shop.customers")
```
---
```output
CREATE TABLE shop.customers(id BIGINT, name VARCHAR, email VARCHAR, joined DATE, vip BIGINT, balance DOUBLE);
```

### a table made in the session keeps the bare name, and the file's is listed under the file's

```x
(sql "DETACH shop")
(sql "CREATE OR REPLACE TABLE customers AS SELECT 'here' AS name")
(sql-open! (Str8 append sql-fixtures "shop.sqlite3"))
(%seq (sql-eval-line ".tables") (sql "DROP TABLE customers"))
```
---
```output
customers
big_spenders
shop.customers
documents
files
loose
measurements
order_lines
order_totals
orders
products
shelves
shouted
```

### a name the file has no table for is refused as any other

```x
(sql "SELECT * FROM nope")
```
---
```output
Catalog Error: Table with name nope does not exist!
```

### COPY FROM one of the file's tables is refused, as DuckDB refuses one on a file attached read-only, before the file it names is read

```x
(sql "COPY customers FROM 'nope.csv'")
```
---
```output
Invalid Input Error: Cannot execute statement of type "COPY" on database "shop" which is attached in read-only mode!
```

### a table made in the session with the same name takes the rows

```x
(sql "DETACH shop")
(sql "CREATE OR REPLACE TABLE customers AS SELECT 'here' AS name")
(sql-open! (Str8 append sql-fixtures "shop.sqlite3"))
(sql "INSERT INTO customers VALUES ('also'); SELECT count(*) AS n FROM customers; DROP TABLE customers")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│     2 │
└───────┘
```

### DETACH by the file's name lets it go

```x
(sql "DETACH shop; SELECT name FROM customers")
```
---
```output
Catalog Error: Table with name customers does not exist!
```

### a file that is not there is refused

```x
(write (guard (e (Str8 str e)) (sql-open! "nope.sqlite3")))
```
---
    "Invalid Error: Unable to open database \"nope.sqlite3\": unable to open database file"

### an empty file is a database with no tables, as SQLite makes one before anything is written to it

```x
(write (sql-open! (Str8 append sql-fixtures "empty.sqlite3")))
```
---
    "empty"

### and has none to read

```x
(sql "SELECT * FROM test")
```
---
```output
Catalog Error: Table with name test does not exist!
```
