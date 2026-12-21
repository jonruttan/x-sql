# DROP TABLE of a table of a SQLite file
# @weight 3

A session opened on a SQLite file writes `DROP TABLE` of one of its
tables back to the file (`lib/sql/sqlite-write.x`): the table's row in
the schema and its indexes' rows are taken out, with their trees, and
every other tree is packed again, so a session opened on the file again
does not find the table, and the other tables are as they were. A table
made `WITHOUT ROWID` is dropped as any other. A view is refused in
SQLite's words, as DuckDB passes them on.

The cases work on a copy of the fixture, in the scratch directory, so
the fixture is never written.

## the copy

### a copy of the fixture is opened

```x
(import sql/base sql-open!)
(import sql/sqlite sql-sqlite-contents)
(def %60-copy
  (fn (_ from to)
    (let ((n (Assoc get (lit size) (File stat from))))
      (let ((buf (first (Bytes zeros n))) (in (File open from (lit rdonly))))
        (File read in buf n)
        (File close in)
        (let ((out (File open to (list (lit wronly) (lit creat) (lit trunc)))))
          (File write out buf n)
          (File close out))))))
(def %60-file (Str8 append sql-scratch "dropped.sqlite3"))
(%60-copy (Str8 append sql-fixtures "shop.sqlite3") %60-file)
; The names in the file's schema, in its order
(def %60-names
  (fn (_)
    (List map (fn (_ o) (rest (List second (first o)))) (List ref 3 (sql-sqlite-contents %60-file)))))
(write (sql-open! %60-file))
```
---
    "dropped"

## tables dropped

### the table and its index are gone from the schema

```x
(sql "DROP TABLE orders")
(write (%60-names))
```
---
    ("customers" "sqlite_autoindex_customers_1" "products" "shelves" "order_lines" "sqlite_autoindex_order_lines_1" "measurements" "documents" "loose" "files" "big_spenders" "order_totals" "shouted")

### and the table is not found

```x
(sql "SELECT count(*) FROM orders")
```
---
```output
Catalog Error: Table with name orders does not exist!
```

### IF EXISTS of a table dropped already does nothing

```x
(sql "DROP TABLE IF EXISTS orders")
(write (List length (%60-names)))
```
---
    13

### a table named in another case, and the index SQLite made for its PRIMARY KEY

```x
(sql "DROP TABLE Order_Lines")
(write (%60-names))
```
---
    ("customers" "sqlite_autoindex_customers_1" "products" "shelves" "measurements" "documents" "loose" "files" "big_spenders" "order_totals" "shouted")

### a table made WITHOUT ROWID

```x
(sql "DROP TABLE products")
(write (%60-names))
```
---
    ("customers" "sqlite_autoindex_customers_1" "shelves" "measurements" "documents" "loose" "files" "big_spenders" "order_totals" "shouted")

### a session opened on the file again finds the other tables as they were

```x
(sql "DETACH dropped")
(sql-open! %60-file)
(sql "SELECT (SELECT sum(held) FROM shelves) AS held, (SELECT sum(length(body)) FROM documents) AS text, (SELECT count(*) FROM measurements) AS readings")
```
---
```output
┌────────┬────────┬──────────┐
│  held  │  text  │ readings │
│ int128 │ int128 │  int64   │
├────────┼────────┼──────────┤
│  14520 │   3502 │      400 │
└────────┴────────┴──────────┘
```

### and a table's index read in its order

```x
(sql "SELECT id, name, email FROM customers WHERE email > 'b' ORDER BY email")
```
---
```output
┌───────┬─────────┬──────────────────┐
│  id   │  name   │      email       │
│ int64 │ varchar │     varchar      │
├───────┼─────────┼──────────────────┤
│     1 │ Ida     │ ida@example.com  │
│     4 │         │ none@example.com │
│     3 │ Zoë     │ zoe@example.com  │
└───────┴─────────┴──────────────────┘
```

## refused, the file as it was

### a view, in SQLite's words

```x
(sql "DROP TABLE big_spenders")
```
---
```output
Invalid Error: Failed to execute query: use DROP VIEW to delete view big_spenders
```

### a table dropped already

```x
(sql "DROP TABLE orders")
```
---
```output
Catalog Error: Table with name orders does not exist!
```

### and the schema is as the last DROP left it

```x
(write (List length (%60-names)))
```
---
    10
