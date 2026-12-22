# DELETE from a table of a SQLite file
# @weight 3

A session opened on a SQLite file writes `DELETE` from one of its tables
back to the file (`lib/sql/sqlite-write.x`): the rows its `WHERE` holds
for are taken out of the table and their entries out of each of its
indexes, every row when there is no `WHERE`, so a session opened on the
file again does not find them. What the writer does not write yet is
refused by name.

The cases work on a copy of the fixture, in the scratch directory, so
the fixture is never written.

## the copy

### a copy of the fixture is opened

```x
(import sql/base sql-open!)
(import sql/sqlite sql-sqlite-contents sql-sqlite-record)
(def %58-copy
  (fn (_ from to)
    (let ((n (Assoc get (lit size) (File stat from))))
      (let ((buf (first (Bytes zeros n))) (in (File open from (lit rdonly))))
        (File read in buf n)
        (File close in)
        (let ((out (File open to (list (lit wronly) (lit creat) (lit trunc)))))
          (File write out buf n)
          (File close out))))))
(def %58-file (Str8 append sql-scratch "deleted.sqlite3"))
(%58-copy (Str8 append sql-fixtures "shop.sqlite3") %58-file)
; The first value of each entry of the index NAME, in the index's order
(def %58-entries
  (fn (_ name)
    (let ((o (List find (fn (_ o) (equal? (rest (List second (first o))) name))
                        (List ref 3 (sql-sqlite-contents %58-file)))))
      (List map (fn (_ c) (rest (first (sql-sqlite-record (first (rest c)))))) (List second o)))))
(write (sql-open! %58-file))
```
---
    "deleted"

## rows taken out

### the rows a WHERE holds for are gone, the others as they were

```x
(sql "DELETE FROM orders WHERE customer_id = 1")
(sql "SELECT id, customer_id, placed, note FROM orders ORDER BY id")
```
---
```output
┌───────┬─────────────┬─────────────────────┬─────────┐
│  id   │ customer_id │       placed        │  note   │
│ int64 │    int64    │      timestamp      │ varchar │
├───────┼─────────────┼─────────────────────┼─────────┤
│    12 │           3 │ 2025-02-04 08:00:00 │ gift    │
│    14 │           5 │ 2025-02-06 23:59:59 │ late    │
└───────┴─────────────┴─────────────────────┴─────────┘
```

### and the table's index has no entry for them

```x
(write (%58-entries "orders_by_customer"))
```
---
    (3 5)

### the index SQLite made for a PRIMARY KEY of two columns loses its entries too

```x
(sql "DELETE FROM order_lines WHERE qty > 1 AND sku <> 'B-2'")
(sql "SELECT order_id, sku, qty FROM order_lines ORDER BY order_id")
(write (%58-entries "sqlite_autoindex_order_lines_1"))
```
---
    (10 11 12)

### a session opened on the file again does not find the rows

```x
(sql "DETACH deleted")
(sql-open! %58-file)
(sql "SELECT (SELECT count(*) FROM orders) AS orders, (SELECT count(*) FROM order_lines) AS lines")
```
---
```output
┌────────┬───────┐
│ orders │ lines │
│ int64  │ int64 │
├────────┼───────┤
│      2 │     3 │
└────────┴───────┘
```

### a WHERE that holds for no row takes none

```x
(sql "DELETE FROM orders WHERE id = 999")
(sql "SELECT count(*) AS n FROM orders")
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

### with no WHERE every row goes, and the index SQLite made for a UNIQUE is empty

```x
(sql "DELETE FROM customers")
(sql "SELECT count(*) AS n FROM customers")
(write (%58-entries "sqlite_autoindex_customers_1"))
```
---
    ()

### a row put into the emptied table takes the first rowid

```x
(sql "INSERT INTO customers (name, email) VALUES ('New', 'new@x')")
(sql "SELECT id, name, email, vip FROM customers")
```
---
```output
┌───────┬─────────┬─────────┬───────┐
│  id   │  name   │  email  │  vip  │
│ int64 │ varchar │ varchar │ int64 │
├───────┼─────────┼─────────┼───────┤
│     1 │ New     │ new@x   │     0 │
└───────┴─────────┴─────────┴───────┘
```

## refused, the file as it was

### a view, as DuckDB refuses one

```x
(sql "DELETE FROM big_spenders")
```
---
```output
Binder Error: Can only delete from base table
```

### a table made WITHOUT ROWID, which this does not write yet

```x
(sql "DELETE FROM products WHERE sku = 'A-1'")
```
---
```output
Not implemented Error: a DELETE from a SQLite table made WITHOUT ROWID
```

### and its rows are all there

```x
(sql "SELECT count(*) AS n FROM products")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│     3 │
└───────┘
```
