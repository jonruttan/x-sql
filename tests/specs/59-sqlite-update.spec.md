# UPDATE of a table of a SQLite file
# @weight 3

A session opened on a SQLite file writes `UPDATE` of one of its tables
back to the file (`lib/sql/sqlite-write.x`): each row its `WHERE` holds
for, every row when there is none, is made again with what each `SET`
works out from the row as it was, and its entries in each of the
table's indexes put where they now go. The rows are changed one at a
time in their order, as SQLite changes them, so a rowid or a `UNIQUE`
key that a row not yet changed still holds is refused, and the file is
not written. What the writer does not write yet is refused by name.

The cases work on a copy of the fixture, in the scratch directory, so
the fixture is never written.

## the copy

### a copy of the fixture is opened

```x
(import sql/base sql-open!)
(import sql/sqlite sql-sqlite-contents sql-sqlite-record)
(def %59-copy
  (fn (_ from to)
    (let ((n (Assoc get (lit size) (File stat from))))
      (let ((buf (first (Bytes zeros n))) (in (File open from (lit rdonly))))
        (File read in buf n)
        (File close in)
        (let ((out (File open to (list (lit wronly) (lit creat) (lit trunc)))))
          (File write out buf n)
          (File close out))))))
(def %59-file (Str8 append sql-scratch "updated.sqlite3"))
(%59-copy (Str8 append sql-fixtures "shop.sqlite3") %59-file)
; The values of each entry of the index NAME, in the index's order
(def %59-entries
  (fn (_ name)
    (let ((o (List find (fn (_ o) (equal? (rest (List second (first o))) name))
                        (List ref 3 (sql-sqlite-contents %59-file)))))
      (List map (fn (_ c) (List map (fn (_ v) (if (null? v) v (rest v)))
                                    (sql-sqlite-record (first (rest c)))))
                (List second o)))))
(write (sql-open! %59-file))
```
---
    "updated"

## rows changed

### the rows a WHERE holds for are changed, each SET from the row as it was

```x
(sql "UPDATE orders SET note = upper(note), customer_id = customer_id + 1 WHERE id > 10")
(sql "SELECT id, customer_id, placed, note FROM orders ORDER BY id")
```
---
```output
┌───────┬─────────────┬─────────────────────┬─────────┐
│  id   │ customer_id │       placed        │  note   │
│ int64 │    int64    │      timestamp      │ varchar │
├───────┼─────────────┼─────────────────────┼─────────┤
│    10 │           1 │ 2025-02-01 09:30:00 │ first   │
│    11 │           2 │ 2025-02-03 17:45:10 │ NULL    │
│    12 │           4 │ 2025-02-04 08:00:00 │ GIFT    │
│    14 │           6 │ 2025-02-06 23:59:59 │ LATE    │
└───────┴─────────────┴─────────────────────┴─────────┘
```

### and the table's index has its entries where they now go

```x
(write (%59-entries "orders_by_customer"))
```
---
    ((1 10) (2 11) (4 12) (6 14))

### a new rowid moves the row, and its entry in the index with it

```x
(sql "UPDATE orders SET id = 20, placed = '2025-03-01' WHERE id = 10")
(sql "SELECT id, customer_id, placed, note FROM orders ORDER BY id")
(write (%59-entries "orders_by_customer"))
```
---
    ((1 20) (2 11) (4 12) (6 14))

### a TIMESTAMP is kept as its text

```x
(write (List ref 2 (List last (%59-entries "orders"))))
```
---
    "2025-03-01 00:00:00"

### a NULL made of a UNIQUE column twice is two NULLs, as SQLite keeps them

```x
(sql "UPDATE customers SET email = NULL WHERE id < 3")
(write (%59-entries "sqlite_autoindex_customers_1"))
```
---
    ((() 1) (() 2) ("asa@example.com" 5) ("none@example.com" 4) ("zoe@example.com" 3))

### a DECIMAL column, which SQLite keeps as a REAL, takes a sum

```x
(sql "UPDATE customers SET email = 'bo@example.com', balance = balance + 0.5 WHERE name = 'Bo'")
(sql "SELECT id, email, balance FROM customers WHERE id = 2")
```
---
```output
┌───────┬────────────────┬─────────┐
│  id   │     email      │ balance │
│ int64 │    varchar     │ double  │
├───────┼────────────────┼─────────┤
│     2 │ bo@example.com │     0.5 │
└───────┴────────────────┴─────────┘
```

### a table with a PRIMARY KEY of two columns

```x
(sql "UPDATE order_lines SET qty = qty * 10 WHERE sku = 'C-3'")
(sql "SELECT order_id, sku, qty FROM order_lines ORDER BY order_id, sku")
```
---
```output
┌──────────┬─────────┬───────┐
│ order_id │   sku   │  qty  │
│  int64   │ varchar │ int64 │
├──────────┼─────────┼───────┤
│       10 │ A-1     │     1 │
│       10 │ C-3     │    40 │
│       11 │ B-2     │     2 │
│       12 │ C-3     │    10 │
│       14 │ A-1     │     2 │
└──────────┴─────────┴───────┘
```

### a WHERE that holds for no row changes none

```x
(sql "UPDATE orders SET note = 'x' WHERE id = 999")
(sql "SELECT count(*) AS n FROM orders WHERE note = 'x'")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│     0 │
└───────┘
```

### a session opened on the file again finds the rows as they were changed

```x
(sql "DETACH updated")
(sql-open! %59-file)
(sql "SELECT id, customer_id, placed, note FROM orders ORDER BY id")
```
---
```output
┌───────┬─────────────┬─────────────────────┬─────────┐
│  id   │ customer_id │       placed        │  note   │
│ int64 │    int64    │      timestamp      │ varchar │
├───────┼─────────────┼─────────────────────┼─────────┤
│    11 │           2 │ 2025-02-03 17:45:10 │ NULL    │
│    12 │           4 │ 2025-02-04 08:00:00 │ GIFT    │
│    14 │           6 │ 2025-02-06 23:59:59 │ LATE    │
│    20 │           1 │ 2025-03-01 00:00:00 │ first   │
└───────┴─────────────┴─────────────────────┴─────────┘
```

## refused, the file as it was

### a rowid a row not yet changed still holds, as SQLite changes a row at a time

```x
(sql "UPDATE orders SET id = id + 1")
```
---
```output
Invalid Error: UNIQUE constraint failed: orders.id
```

### and no row is changed

```x
(sql "SELECT id FROM orders ORDER BY id")
```
---
```output
┌───────┐
│  id   │
│ int64 │
├───────┤
│    11 │
│    12 │
│    14 │
│    20 │
└───────┘
```

### the key of a UNIQUE column another row holds

```x
(sql "UPDATE customers SET email = 'zoe@example.com' WHERE id = 2")
```
---
```output
Invalid Error: UNIQUE constraint failed: customers.email
```

### the key of a PRIMARY KEY of two columns another row holds

```x
(sql "UPDATE order_lines SET sku = 'C-3' WHERE order_id = 10 AND sku = 'A-1'")
```
---
```output
Invalid Error: UNIQUE constraint failed: order_lines.order_id, order_lines.sku
```

### a NULL in a column made NOT NULL

```x
(sql "UPDATE customers SET name = NULL WHERE id = 2")
```
---
```output
Invalid Error: NOT NULL constraint failed: customers.name
```

### a NULL for the rowid

```x
(sql "UPDATE orders SET id = NULL WHERE id = 20")
```
---
```output
Invalid Error: datatype mismatch
```

### a value that is not of its column's type

```x
(sql "UPDATE customers SET vip = 'yes'")
```
---
```output
Conversion Error: Could not convert string 'yes' to INT64
```

### a column the table does not have

```x
(sql "UPDATE orders SET nope = 1")
```
---
```output
Binder Error: Referenced update column nope not found in table!
```

### a view, as DuckDB refuses one

```x
(sql "UPDATE big_spenders SET name = 'x'")
```
---
```output
Binder Error: Can only update base table
```

### a table made WITHOUT ROWID, which this does not write yet

```x
(sql "UPDATE products SET stock = 1")
```
---
```output
Not implemented Error: an UPDATE of a SQLite table made WITHOUT ROWID
```

### and the file holds every row as the last UPDATE left it

```x
(sql "SELECT id, name, email, balance FROM customers ORDER BY id")
```
---
```output
┌───────┬───────────┬──────────────────┬──────────┐
│  id   │   name    │      email       │ balance  │
│ int64 │  varchar  │     varchar      │  double  │
├───────┼───────────┼──────────────────┼──────────┤
│     1 │ Ida       │ NULL             │    120.5 │
│     2 │ Bo        │ bo@example.com   │      0.5 │
│     3 │ Zoë       │ zoe@example.com  │   -15.25 │
│     4 │           │ none@example.com │     NULL │
│     5 │ Åsa Öberg │ asa@example.com  │ 99999.99 │
└───────┴───────────┴──────────────────┴──────────┘
```
