# Parquet files as tables
# @weight 3

A Parquet file's name in a `FROM`, and `read_parquet`, read it as a table
(`lib/sql/parquet.x`): its footer, its pages plain or by a dictionary, as
they are or in gzip, and its columns in the types the file says.
`sql-files` is the harness's: a case's statements with `{F}` in them as
the bundle's `tests/fixtures/`.  The files were written by DuckDB, with
`tests/fixtures/make-parquet.sh`.

Expected output is DuckDB 2.0.1's own, taken from `duckdb -no-agent -c`, unless a case says otherwise.

## parquet types

### a file's name in a FROM is a table, its columns the types the file says

```x
(sql-files "FROM '{F}types.parquet'")
```
---
```output
┌───────┬─────────────────────┬───────┬──────┬────────┬────────────────┬─────────┬─────────┬────────────┬────────────────────────────┬───────────────┬──────────┐
│   i   │          b          │   s   │  ti  │   d    │       r        │   ok    │  name   │    day     │           stamp            │     price     │   raw    │
│ int32 │        int64        │ int16 │ int8 │ double │     double     │ boolean │ varchar │    date    │         timestamp          │ decimal(10,2) │   blob   │
├───────┼─────────────────────┼───────┼──────┼────────┼────────────────┼─────────┼─────────┼────────────┼────────────────────────────┼───────────────┼──────────┤
│     1 │                  10 │     3 │    1 │    1.5 │           2.25 │ true    │ ann     │ 2024-01-02 │ 2024-01-02 03:04:05.123456 │         12.34 │ \x00\x01 │
│     2 │                 -20 │    -4 │   -2 │ -0.125 │            0.5 │ false   │ bob     │ 1969-12-31 │ 1970-01-01 00:00:00        │         -0.05 │ ab       │
│  NULL │                NULL │  NULL │ NULL │   NULL │           NULL │ NULL    │ NULL    │ NULL       │ NULL                       │          NULL │ NULL     │
│     4 │ 9223372036854775807 │ 32767 │  127 │ 1e+300 │ -10000000000.0 │ true    │ ann     │ 2000-02-29 │ 2099-12-31 23:59:59        │   99999999.99 │          │
└───────┴─────────────────────┴───────┴──────┴────────┴────────────────┴─────────┴─────────┴────────────┴────────────────────────────┴───────────────┴──────────┘
```

### gzip pages hold the same

```x
(sql-files "SELECT i, name, day, price FROM '{F}types-gzip.parquet' WHERE i IS NOT NULL ORDER BY i DESC")
```
---
```output
┌───────┬─────────┬────────────┬───────────────┐
│   i   │  name   │    day     │     price     │
│ int32 │ varchar │    date    │ decimal(10,2) │
├───────┼─────────┼────────────┼───────────────┤
│     4 │ ann     │ 2000-02-29 │   99999999.99 │
│     2 │ bob     │ 1969-12-31 │         -0.05 │
│     1 │ ann     │ 2024-01-02 │         12.34 │
└───────┴─────────┴────────────┴───────────────┘
```

### read_parquet reads a file whatever its name ends in

```x
(sql-files "SELECT count(*), sum(b), max(stamp), min(d) FROM read_parquet('{F}types.parquet')")
```
---
```output
┌──────────────┬─────────────────────┬─────────────────────┬────────┐
│ count_star() │       sum(b)        │     max(stamp)      │ min(d) │
│    int64     │       int128        │      timestamp      │ double │
├──────────────┼─────────────────────┼─────────────────────┼────────┤
│            4 │ 9223372036854775797 │ 2099-12-31 23:59:59 │ -0.125 │
└──────────────┴─────────────────────┴─────────────────────┴────────┘
```

## parquet pages

### a dictionary page's values, a column with no NULL, a FLOAT

```x
(sql-files "SELECT n, colour, w, flag FROM '{F}many.parquet' WHERE n < 6")
```
---
```output
┌───────┬─────────┬───────┬─────────┐
│   n   │ colour  │   w   │  flag   │
│ int32 │ varchar │ float │ boolean │
├───────┼─────────┼───────┼─────────┤
│     0 │ red     │  NULL │ true    │
│     1 │ green   │  0.25 │ false   │
│     2 │ blue    │   0.5 │ true    │
│     3 │ red     │  0.75 │ false   │
│     4 │ green   │   1.0 │ true    │
│     5 │ blue    │  NULL │ false   │
└───────┴─────────┴───────┴─────────┘
```

### every row is read

```x
(sql-files "SELECT colour, count(*), sum(n), sum(w), sum(CASE WHEN flag THEN 1 ELSE 0 END) AS flagged FROM '{F}many.parquet' GROUP BY colour ORDER BY 1")
```
---
```output
┌─────────┬──────────────┬────────┬────────┬─────────┐
│ colour  │ count_star() │ sum(n) │ sum(w) │ flagged │
│ varchar │    int64     │ int128 │ double │ int128  │
├─────────┼──────────────┼────────┼────────┼─────────┤
│ blue    │           13 │    260 │   50.0 │       7 │
│ green   │           13 │    247 │   53.0 │       6 │
│ red     │           14 │    273 │   57.0 │       7 │
└─────────┴──────────────┴────────┴────────┴─────────┘
```

### row groups follow one another

```x
(sql-files "SELECT count(*), sum(n), sum(k), min(n), max(n) FROM '{F}groups.parquet'")
```
---
```output
┌──────────────┬─────────┬────────┬────────┬────────┐
│ count_star() │ sum(n)  │ sum(k) │ min(n) │ max(n) │
│    int64     │ int128  │ int128 │ int32  │ int32  │
├──────────────┼─────────┼────────┼────────┼────────┤
│         4100 │ 8402950 │  12295 │      0 │   4099 │
└──────────────┴─────────┴────────┴────────┴────────┘
```

### a file joins a table as any other does

```x
(sql-files "SELECT m.colour, count(*) FROM '{F}many.parquet' m JOIN '{F}types.parquet' t ON m.n = t.i GROUP BY ALL ORDER BY 1")
```
---
```output
┌─────────┬──────────────┐
│ colour  │ count_star() │
│ varchar │    int64     │
├─────────┼──────────────┤
│ blue    │            1 │
│ green   │            2 │
└─────────┴──────────────┘
```

## parquet refused

These are x-sql's own: DuckDB reads each.

### a file in Snappy is refused by the compression's name

```x
(sql-files "FROM '{F}types-snappy.parquet'")
```
---
```output
Not implemented Error: a Parquet file compressed with SNAPPY
```

### a file that is not Parquet says so

```x
(sql-files "FROM read_parquet('{F}people.csv')")
```
---
```output
Invalid Input Error: the file is not a Parquet file
```

### read_parquet takes no option

```x
(sql-files "FROM read_parquet('{F}types.parquet', union_by_name = true)")
```
---
```output
Binder Error: Invalid named parameter "union_by_name" for function read_parquet
```
