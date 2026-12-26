# UPDATE and DELETE of a SQLite table made WITHOUT ROWID
# @weight 3

A session opened on a SQLite file writes `UPDATE` and `DELETE` of a
table made `WITHOUT ROWID` back to the file (`lib/sql/sqlite-write.x`).
A `DELETE` takes the rows' records out of the key's tree. An `UPDATE`
changes one row at a time in the key's order, as SQLite does, and moves
a record whose key changes to where its key now goes, so a key that a
row not yet changed still holds is refused, the file not written. A
key's column is `NOT NULL`. DuckDB does not write these tables at all;
the expected rows here are SQLite's.

The cases work on a copy of the fixture, in the scratch directory, so
the fixture is never written.

## the copy

### a copy of the fixture is opened

```x
(import sql/base sql-open!)
(def %63-copy
  (fn (_ from to)
    (let ((n (Assoc get (lit size) (File stat from))))
      (let ((buf (first (Bytes zeros n))) (in (File open from (lit rdonly))))
        (File read in buf n)
        (File close in)
        (let ((out (File open to (list (lit wronly) (lit creat) (lit trunc)))))
          (File write out buf n)
          (File close out))))))
(def %63-file (Str8 append sql-scratch "changed.sqlite3"))
(%63-copy (Str8 append sql-fixtures "shop.sqlite3") %63-file)
(write (sql-open! %63-file))
```
---
    "changed"

## rows changed

### a row changed, its record where it was

```x
(sql "UPDATE products SET stock = stock + 1 WHERE sku = 'B-2'")
(sql "SELECT stock FROM products WHERE sku = 'B-2'")
```
---
```output
┌───────┐
│ stock │
│ int64 │
├───────┤
│     1 │
└───────┘
```

### a row whose key is changed moves where its key now goes

```x
(sql "UPDATE products SET sku = 'Z-9' WHERE sku = 'A-1'")
(sql "SELECT sku, title, price, stock FROM products")
```
---
```output
┌─────────┬─────────┬────────┬───────┐
│   sku   │  title  │ price  │ stock │
│ varchar │ varchar │ double │ int64 │
├─────────┼─────────┼────────┼───────┤
│ B-2     │ Bellows │   12.0 │     1 │
│ C-3     │ Chisel  │   7.25 │    40 │
│ Z-9     │ Anvil   │   49.5 │     3 │
└─────────┴─────────┴────────┴───────┘
```

### a key of two columns changed to one a row changed before it had

```x
(sql "UPDATE shelves SET place = place - 3 WHERE sku = 'B-2'")
(sql "SELECT min(place) AS least, max(place) AS most, count(sku) AS n FROM shelves WHERE sku = 'B-2'")
```
---
```output
┌───────┬───────┬───────┐
│ least │ most  │   n   │
│ int64 │ int64 │ int64 │
├───────┼───────┼───────┤
│    -2 │   115 │    40 │
└───────┴───────┴───────┘
```

## refused, the file as it was

### a key changed to one another row has

```x
(sql "UPDATE products SET sku = 'C-3' WHERE sku = 'B-2'")
```
---
```output
Invalid Error: UNIQUE constraint failed: products.sku
```

### a key changed to NULL

```x
(sql "UPDATE products SET sku = NULL WHERE sku = 'C-3'")
```
---
```output
Invalid Error: NOT NULL constraint failed: products.sku
```

### a key of two columns changed to one a row not yet changed has

```x
(sql "UPDATE shelves SET place = place + 3 WHERE sku = 'A-1'")
```
---
```output
Invalid Error: UNIQUE constraint failed: shelves.sku, shelves.place
```

## rows taken out

### rows taken out

```x
(sql "DELETE FROM shelves WHERE sku = 'C-3'")
(sql "DELETE FROM products WHERE stock = 40")
(sql "SELECT (SELECT count(sku) FROM products) AS products, (SELECT count(sku) FROM shelves) AS shelves")
```
---
```output
┌──────────┬─────────┐
│ products │ shelves │
│  int64   │  int64  │
├──────────┼─────────┤
│        2 │      80 │
└──────────┴─────────┘
```

### and a session opened on the file again finds the rows as they were left

```x
(sql "DETACH changed")
(sql-open! %63-file)
(sql "SELECT (SELECT count(sku) FROM products) AS products, (SELECT count(sku) FROM shelves) AS shelves, (SELECT sum(held) FROM shelves) AS held")
```
---
```output
┌──────────┬─────────┬────────┐
│ products │ shelves │  held  │
│  int64   │  int64  │ int128 │
├──────────┼─────────┼────────┤
│        2 │      80 │   9680 │
└──────────┴─────────┴────────┘
```
