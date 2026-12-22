# INSERT into a SQLite table made WITHOUT ROWID
# @weight 3

A table made `WITHOUT ROWID` keeps its rows in an index's tree, in the
order of its `PRIMARY KEY`, each record with the key's columns first
(`lib/sql/sqlite-write.x`). A session opened on a SQLite file writes
`INSERT` into one back to the file, each row's record where its key
goes. A key's column is `NOT NULL`, as SQLite holds it of such a table,
and a row whose key is there already is refused in SQLite's words, the
file not written.

The cases work on a copy of the fixture, in the scratch directory, so
the fixture is never written.

## the copy

### a copy of the fixture is opened

```x
(import sql/base sql-open!)
(import sql/sqlite sql-sqlite-contents sql-sqlite-record)
(def %61-copy
  (fn (_ from to)
    (let ((n (Assoc get (lit size) (File stat from))))
      (let ((buf (first (Bytes zeros n))) (in (File open from (lit rdonly))))
        (File read in buf n)
        (File close in)
        (let ((out (File open to (list (lit wronly) (lit creat) (lit trunc)))))
          (File write out buf n)
          (File close out))))))
(def %61-file (Str8 append sql-scratch "keyed.sqlite3"))
(%61-copy (Str8 append sql-fixtures "shop.sqlite3") %61-file)
; The values of the first record of the table NAME's tree
(def %61-first
  (fn (_ name)
    (let ((o (List find (fn (_ o) (equal? (rest (List second (first o))) name))
                        (List ref 3 (sql-sqlite-contents %61-file)))))
      (List map (fn (_ v) (if (null? v) v (rest v)))
                (sql-sqlite-record (first (rest (first (List second o)))))))))
(write (sql-open! %61-file))
```
---
    "keyed"

## rows written

### the rows go where their keys put them

```x
(sql "INSERT INTO products VALUES ('B-0', 'Bolt', 0.25, 100), ('a-9', 'low', 1, NULL)")
(sql "SELECT * FROM products")
```
---
```output
┌─────────┬─────────┬────────┬───────┐
│   sku   │  title  │ price  │ stock │
│ varchar │ varchar │ double │ int64 │
├─────────┼─────────┼────────┼───────┤
│ A-1     │ Anvil   │   49.5 │     3 │
│ B-0     │ Bolt    │   0.25 │   100 │
│ B-2     │ Bellows │   12.0 │     0 │
│ C-3     │ Chisel  │   7.25 │    40 │
│ a-9     │ low     │    1.0 │  NULL │
└─────────┴─────────┴────────┴───────┘
```

### a value is cast to its column's type, and the key's text first

```x
(sql "INSERT INTO products VALUES (7, 'number key', 2.5, '12')")
(write (%61-first "products"))
```
---
    ("7" "number key" 2.5 12)

### a record has the key's columns first, in the key's order

```x
(sql "INSERT INTO shelves (sku, place, note, held) VALUES ('A-1', 0, 'front', 1), ('Z-1', 5, NULL, 2)")
(write (%61-first "shelves"))
```
---
    ("A-1" 0 "front" 1)

### and is read back in the table's order

```x
(sql "SELECT note, place, sku, held FROM shelves WHERE place = 0 OR sku = 'Z-1'")
```
---
```output
┌─────────┬───────┬─────────┬───────┐
│  note   │ place │   sku   │ held  │
│ varchar │ int64 │ varchar │ int64 │
├─────────┼───────┼─────────┼───────┤
│ front   │     0 │ A-1     │     1 │
│ NULL    │     5 │ Z-1     │     2 │
└─────────┴───────┴─────────┴───────┘
```

### a session opened on the file again finds the rows

```x
(sql "DETACH keyed")
(sql-open! %61-file)
(sql "SELECT (SELECT count(sku) FROM products) AS products, (SELECT sum(held) FROM shelves) AS held")
```
---
```output
┌──────────┬────────┐
│ products │  held  │
│  int64   │ int128 │
├──────────┼────────┤
│        6 │  14523 │
└──────────┴────────┘
```

## refused, the file as it was

### a key that is there already

```x
(sql "INSERT INTO products (sku, title) VALUES ('A-1', 'again')")
```
---
```output
Invalid Error: UNIQUE constraint failed: products.sku
```

### a key a row before it in the statement has

```x
(sql "INSERT INTO products VALUES ('Q-1', 'q', 1, 1), ('Q-1', 'q again', 1, 1)")
```
---
```output
Invalid Error: UNIQUE constraint failed: products.sku
```

### and neither row is written

```x
(sql "SELECT count(*) AS n FROM products WHERE sku = 'Q-1'")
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

### a NULL for the key

```x
(sql "INSERT INTO products (title) VALUES ('no key')")
```
---
```output
Invalid Error: NOT NULL constraint failed: products.sku
```

### a key of two columns that is there already

```x
(sql "INSERT INTO shelves (sku, place) VALUES ('A-1', 0)")
```
---
```output
Invalid Error: UNIQUE constraint failed: shelves.sku, shelves.place
```

### a NULL for one column of a key of two

```x
(sql "INSERT INTO shelves (sku, note) VALUES ('A-1', 'x')")
```
---
```output
Invalid Error: NOT NULL constraint failed: shelves.place
```

### and the table holds the rows as the last INSERT left them

```x
(sql "SELECT sku, title, price, stock FROM products")
```
---
```output
┌─────────┬────────────┬────────┬───────┐
│   sku   │   title    │ price  │ stock │
│ varchar │  varchar   │ double │ int64 │
├─────────┼────────────┼────────┼───────┤
│ 7       │ number key │    2.5 │    12 │
│ A-1     │ Anvil      │   49.5 │     3 │
│ B-0     │ Bolt       │   0.25 │   100 │
│ B-2     │ Bellows    │   12.0 │     0 │
│ C-3     │ Chisel     │   7.25 │    40 │
│ a-9     │ low        │    1.0 │  NULL │
└─────────┴────────────┴────────┴───────┘
```
