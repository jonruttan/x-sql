# INSERT into a table of a SQLite file
# @weight 3

A session opened on a SQLite file writes `INSERT` into one of its tables
back to the file (`lib/sql/sqlite-write.x`): the table's rows and its
indexes, so a session opened on the file again finds them. A value is
stored as DuckDB stores one into a file it attached, and a row that
breaks a `NOT NULL`, a `UNIQUE` or the rowid is refused in SQLite's
words, with nothing of the statement written. What the writer does not
write yet is refused by name.

Each case works on its own copy of the fixture, in the scratch
directory, so the fixture is never written.

## the copy

### a copy of the fixture is opened

```x
(import sql/base sql-open!)
(import sql/sqlite sql-sqlite-contents sql-sqlite-record)
(def %57-copy
  (fn (_ from to)
    (let ((n (Assoc get (lit size) (File stat from))))
      (let ((buf (first (Bytes zeros n))) (in (File open from (lit rdonly))))
        (File read in buf n)
        (File close in)
        (let ((out (File open to (list (lit wronly) (lit creat) (lit trunc)))))
          (File write out buf n)
          (File close out))))))
(def %57-file (Str8 append sql-scratch "written.sqlite3"))
(%57-copy (Str8 append sql-fixtures "shop.sqlite3") %57-file)
(write (sql-open! %57-file))
```
---
    "written"

## rows written

### a row takes the next rowid and the DEFAULT of a column it does not name

```x
(sql "INSERT INTO customers (name, email) VALUES ('Al', 'al@x')")
(sql "SELECT id, name, email, vip FROM customers ORDER BY id DESC LIMIT 2")
```
---
```output
┌───────┬───────────┬─────────────────┬───────┐
│  id   │   name    │      email      │  vip  │
│ int64 │  varchar  │     varchar     │ int64 │
├───────┼───────────┼─────────────────┼───────┤
│     6 │ Al        │ al@x            │     0 │
│     5 │ Åsa Öberg │ asa@example.com │     1 │
└───────┴───────────┴─────────────────┴───────┘
```

### a row that names its rowid keeps it

```x
(sql "INSERT INTO orders VALUES (100, 2, TIMESTAMP '2026-01-02 03:04:05', 'gift'), (101, 1, NULL, NULL)")
(sql "SELECT id, customer_id, placed, note FROM orders WHERE id >= 100 ORDER BY id")
```
---
```output
┌───────┬─────────────┬─────────────────────┬─────────┐
│  id   │ customer_id │       placed        │  note   │
│ int64 │    int64    │      timestamp      │ varchar │
├───────┼─────────────┼─────────────────────┼─────────┤
│   100 │           2 │ 2026-01-02 03:04:05 │ gift    │
│   101 │           1 │ NULL                │ NULL    │
└───────┴─────────────┴─────────────────────┴─────────┘
```

### and the table's index has an entry for each row, in the index's order

```x
(let ((o (List find (fn (_ o) (equal? (rest (List second (first o))) "orders_by_customer"))
                    (List ref 3 (sql-sqlite-contents %57-file)))))
  (write (List map (fn (_ c) (rest (first (sql-sqlite-record (first (rest c)))))) (List second o))))
```
---
    (1 1 1 2 3 5)

### a session opened on the file again finds the rows

```x
(sql "DETACH written")
(sql-open! %57-file)
(sql "SELECT count(*) AS n FROM orders")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│     6 │
└───────┘
```

### a long text goes on overflow pages, and many rows on many pages

```x
(sql "INSERT INTO documents (title, body) SELECT 'd' || i, repeat('body text ', 200) FROM (SELECT unnest(range(40)) AS i)")
(sql "SELECT count(*) AS n FROM documents WHERE body = repeat('body text ', 200)")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│    40 │
└───────┘
```

### a REAL column keeps a whole number as a REAL

```x
(sql "INSERT INTO measurements (reading, label) VALUES (-2.5, 'below'), (4, 'whole')")
(sql "SELECT reading, label FROM measurements ORDER BY n DESC LIMIT 2")
```
---
```output
┌─────────┬─────────┐
│ reading │  label  │
│ double  │ varchar │
├─────────┼─────────┤
│     4.0 │ whole   │
│    -2.5 │ below   │
└─────────┴─────────┘
```

## refused, the file as it was

### a second row with a UNIQUE column's value

```x
(sql "INSERT INTO customers (name, email) VALUES ('B', 'al@x')")
```
---
```output
Invalid Error: UNIQUE constraint failed: customers.email
```

### a NULL in a NOT NULL column

```x
(sql "INSERT INTO customers (email) VALUES ('z@x')")
```
---
```output
Invalid Error: NOT NULL constraint failed: customers.name
```

### a rowid that is there already

```x
(sql "INSERT INTO orders VALUES (11, 1, NULL, NULL)")
```
---
```output
Invalid Error: UNIQUE constraint failed: orders.id
```

### and none of the three wrote anything

```x
(sql "SELECT count(*) AS n FROM customers")
```
---
```output
┌───────┐
│   n   │
│ int64 │
├───────┤
│     6 │
└───────┘
```

### a view

```x
(sql "INSERT INTO big_spenders VALUES ('x')")
```
---
```output
Catalog Error: big_spenders is not an table
```

### a table made WITHOUT ROWID, which this does not write yet

```x
(sql "INSERT INTO products VALUES ('zz', 't', 1.0, 2)")
```
---
```output
Not implemented Error: writing to a SQLite table made WITHOUT ROWID
```
