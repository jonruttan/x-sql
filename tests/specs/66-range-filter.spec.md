# range as a table, and FILTER

`range` and `generate_series` in a `FROM` are tables of the numbers or the
moments they give, and an aggregate's `FILTER (WHERE ...)` says which rows
of a group it takes.

Expected output is DuckDB 2.0.1's own, taken from `duckdb -no-agent -c`,
an error's first line, unless a case says otherwise.

## range as a table

### the numbers before the end, and up to it with generate_series

```x
(sql "FROM range(3); FROM generate_series(1, 3); SELECT * FROM range(1, 10, 4) AS t(x); FROM range(5, 1, -2)")
```
---
```output
┌───────┐
│ range │
│ int64 │
├───────┤
│     0 │
│     1 │
│     2 │
└───────┘
┌─────────────────┐
│ generate_series │
│      int64      │
├─────────────────┤
│               1 │
│               2 │
│               3 │
└─────────────────┘
┌───────┐
│   x   │
│ int64 │
├───────┤
│     1 │
│     5 │
│     9 │
└───────┘
┌───────┐
│ range │
│ int64 │
├───────┤
│     5 │
│     3 │
└───────┘
```

### no numbers, and a NULL for an end, are a table with no rows

```x
(sql "FROM range(0); FROM range(1, NULL)")
```
---
```output
┌────────┐
│ range  │
│ int64  │
└────────┘
  0 rows
┌────────┐
│ range  │
│ int64  │
└────────┘
  0 rows
```

### an alias names the column, and the function's name still finds it

```x
(sql "SELECT * FROM range(2) r; SELECT range, r, r.range FROM range(2) r; SELECT u.* FROM unnest([1]) u")
```
---
```output
┌───────┐
│   r   │
│ int64 │
├───────┤
│     0 │
│     1 │
└───────┘
┌───────┬───────┬───────┐
│ range │   r   │ range │
│ int64 │ int64 │ int64 │
├───────┼───────┼───────┤
│     0 │     0 │     0 │
│     1 │     1 │     1 │
└───────┴───────┴───────┘
┌───────┐
│   u   │
│ int32 │
├───────┤
│     1 │
└───────┘
```

### an alias that names the column leaves the function's name out

```x
(sql "SELECT range FROM range(1) t(x)")
```
---
```output
Binder Error: Referenced column "range" not found in FROM clause!
```

### a range reads the row of the table before it

```x
(sql "SELECT * FROM range(1, 4) a, range(a.range) b ORDER BY a, b")
```
---
```output
┌───────┬───────┐
│   a   │   b   │
│ int64 │ int64 │
├───────┼───────┤
│     1 │     0 │
│     2 │     0 │
│     2 │     1 │
│     3 │     0 │
│     3 │     1 │
│     3 │     2 │
└───────┴───────┘
```

### ranges joined, filtered, grouped and counted

```x
(sql "SELECT * FROM range(2) a LEFT JOIN range(1) b ON a.range = b.range ORDER BY a; SELECT x % 3 AS m, count(*) AS c FROM range(10) t(x) WHERE x > 1 GROUP BY m ORDER BY m; SELECT (SELECT max(y) FROM range(3) t(y)), (SELECT count(*) FROM range(2) x)")
```
---
```output
┌───────┬───────┐
│   a   │   b   │
│ int64 │ int64 │
├───────┼───────┤
│     0 │     0 │
│     1 │  NULL │
└───────┴───────┘
┌───────┬───────┐
│   m   │   c   │
│ int64 │ int64 │
├───────┼───────┤
│     0 │     3 │
│     1 │     2 │
│     2 │     3 │
└───────┴───────┘
┌─────────────────────────────────────────┬────────────────────────────────────────────┐
│ (SELECT max(y) FROM "range"(3) AS t(y)) │ (SELECT count_star() FROM "range"(2) AS x) │
│                  int64                  │                   int64                    │
├─────────────────────────────────────────┼────────────────────────────────────────────┤
│                                       2 │                                          2 │
└─────────────────────────────────────────┴────────────────────────────────────────────┘
```

### dates and timestamps an interval apart, a table and a list

```x
(sql "FROM range(DATE '2024-01-31', DATE '2024-05-01', INTERVAL 1 MONTH); FROM generate_series(TIMESTAMP '2024-01-02', TIMESTAMP '2024-01-01', INTERVAL '-12 hours'); SELECT range(DATE '2024-01-01', DATE '2024-03-01', INTERVAL 1 MONTH) AS r")
```
---
```output
┌─────────────────────┐
│        range        │
│      timestamp      │
├─────────────────────┤
│ 2024-01-31 00:00:00 │
│ 2024-02-29 00:00:00 │
│ 2024-03-29 00:00:00 │
│ 2024-04-29 00:00:00 │
└─────────────────────┘
┌─────────────────────┐
│   generate_series   │
│      timestamp      │
├─────────────────────┤
│ 2024-01-02 00:00:00 │
│ 2024-01-01 12:00:00 │
│ 2024-01-01 00:00:00 │
└─────────────────────┘
┌────────────────────────────────────────────────┐
│                       r                        │
│                  timestamp[]                   │
├────────────────────────────────────────────────┤
│ ['2024-01-01 00:00:00', '2024-02-01 00:00:00'] │
└────────────────────────────────────────────────┘
```

### a step of nothing makes an empty list

```x
(sql "SELECT range(1, 5, 0) AS r")
```
---
```output
┌─────────┐
│    r    │
│ int64[] │
├─────────┤
│ []      │
└─────────┘
```

### a step of nothing is refused in a table

```x
(sql "FROM range(1, 5, 0)")
```
---
```output
Binder Error: interval cannot be 0!
```

### a step of two signs is refused

```x
(sql "SELECT range(DATE '2024-01-01', DATE '2024-03-01', INTERVAL '1 month' - INTERVAL '1 day')")
```
---
```output
Invalid Input Error: Interval with mix of negative/positive entries not supported
```

### a number with a point is no end

DuckDB goes on to suggest a cast, which this leaves out.

```x
(sql "FROM range(1.5)")
```
---
```output
Binder Error: No function matches the given name and argument types 'range(DECIMAL(2,1))'.
```

### a name given to an argument is refused

```x
(sql "FROM range(3, step := 1)")
```
---
```output
Binder Error: Invalid named parameter "step" for function range
```

### more rows than a list walked by hand would hold

```x
(sql "SELECT count(*), sum(range) FROM range(20000)")
```
---
```output
┌──────────────┬──────────────┐
│ count_star() │ sum("range") │
│    int64     │    int128    │
├──────────────┼──────────────┤
│        20000 │    199990000 │
└──────────────┴──────────────┘
```

## filter

### each aggregate of a group has its own rows

```x
(sql "CREATE OR REPLACE TABLE t (n INT, k VARCHAR); INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'a'), (NULL, 'b'); SELECT k, count(*) FILTER (WHERE n > 1), sum(n) FILTER (n < 3) FROM t GROUP BY k ORDER BY k")
```
---
```output
┌─────────┬─────────────────────────────────────┬───────────────────────────────┐
│    k    │ count_star() FILTER (WHERE (n > 1)) │ sum(n) FILTER (WHERE (n < 3)) │
│ varchar │                int64                │            int128             │
├─────────┼─────────────────────────────────────┼───────────────────────────────┤
│ a       │                                   1 │                             1 │
│ b       │                                   1 │                             2 │
└─────────┴─────────────────────────────────────┴───────────────────────────────┘
```

### no row is a count of 0 and a sum of NULL

```x
(sql "CREATE OR REPLACE TABLE t (n INT, k VARCHAR); INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'a'), (NULL, 'b'); SELECT count(*) FILTER (WHERE false) AS c, sum(n) FILTER (WHERE n > 9) AS s, avg(n) FILTER (WHERE n <> 2) AS a, list(n) FILTER (WHERE n IS NOT NULL) AS l, max(k) FILTER (WHERE n = 1) AS m FROM t")
```
---
```output
┌───────┬────────┬────────┬───────────┬─────────┐
│   c   │   s    │   a    │     l     │    m    │
│ int64 │ int128 │ double │  int32[]  │ varchar │
├───────┼────────┼────────┼───────────┼─────────┤
│     0 │   NULL │    2.0 │ [1, 2, 3] │ a       │
└───────┴────────┴────────┴───────────┴─────────┘
```

### with DISTINCT, in HAVING and in ORDER BY

```x
(sql "CREATE OR REPLACE TABLE t (n INT, k VARCHAR); INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'a'), (NULL, 'b'); SELECT count(DISTINCT k) FILTER (WHERE n <> 2) FROM t; SELECT k FROM t GROUP BY k HAVING count(*) FILTER (WHERE n > 2) > 0 ORDER BY sum(n) FILTER (WHERE n > 0)")
```
---
```output
┌───────────────────────────────────────────┐
│ count(DISTINCT k) FILTER (WHERE (n != 2)) │
│                   int64                   │
├───────────────────────────────────────────┤
│                                         1 │
└───────────────────────────────────────────┘
┌─────────┐
│    k    │
│ varchar │
├─────────┤
│ a       │
└─────────┘
```

### an aggregate OVER a window takes the rows of its frame it is true of

```x
(sql "CREATE OR REPLACE TABLE t (n INT, k VARCHAR); INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'a'), (NULL, 'b'); SELECT n, sum(n) FILTER (WHERE k = 'a') OVER (ORDER BY n) AS s FROM t WHERE n > 0 ORDER BY n; SELECT count(*) FILTER (WHERE n > 1) OVER () FROM t LIMIT 1")
```
---
```output
┌───────┬────────┐
│   n   │   s    │
│ int32 │ int128 │
├───────┼────────┤
│     1 │      1 │
│     2 │      1 │
│     3 │      4 │
└───────┴────────┘
┌────────────────────────────────────────┐
│ count() FILTER (WHERE (n > 1)) OVER () │
│                 int64                  │
├────────────────────────────────────────┤
│                                      2 │
└────────────────────────────────────────┘
```

### a count with nothing in its parentheses, and a word that is only a name

```x
(sql "SELECT count() FILTER (WHERE range > 0) AS c FROM range(3); SELECT filter FROM (SELECT 1 AS filter)")
```
---
```output
┌───────┐
│   c   │
│ int64 │
├───────┤
│     2 │
└───────┘
┌────────┐
│ filter │
│ int32  │
├────────┤
│      1 │
└────────┘
```

### what is no aggregate takes none

```x
(sql "CREATE OR REPLACE TABLE t (n INT, k VARCHAR); INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'a'), (NULL, 'b'); SELECT upper(k) FILTER (WHERE n > 1) FROM t")
```
---
```output
Invalid Input Error: Function "upper" is a Scalar Function. "DISTINCT", "FILTER", and "ORDER BY" are only applicable to window and aggregate functions.
```

### a window function takes none

```x
(sql "CREATE OR REPLACE TABLE t (n INT, k VARCHAR); INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'a'), (NULL, 'b'); SELECT rank() FILTER (WHERE n > 1) OVER (ORDER BY n) FROM t")
```
---
```output
Binder Error: FILTER is not implemented for the window function "rank"
```

### unnest takes none

```x
(sql "SELECT unnest([1]) FILTER (WHERE true)")
```
---
```output
Invalid Input Error: "DISTINCT", "FILTER", and "ORDER BY" are not applicable to "UNNEST"
```

### an aggregate in it is refused

```x
(sql "CREATE OR REPLACE TABLE t (n INT, k VARCHAR); INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'a'), (NULL, 'b'); SELECT sum(n) FILTER (WHERE sum(n) > 1) FROM t")
```
---
```output
Binder Error: aggregate functions are not allowed in FILTER
```
