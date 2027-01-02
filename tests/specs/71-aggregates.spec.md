# the aggregates past counting and adding

An aggregate answers one value for a group of rows (`lib/sql/eval.x`), and
may have an `ORDER BY` after its arguments, which says what order the rows
come in.

Expected output is DuckDB 2.0.1's own, taken from `duckdb -no-agent -c`,
an error's first line.  DuckDB goes on to suggest a cast where no function
matches, which this leaves out, and calls a constant a literal there, where
this says its type.

## one row's value

### the first and the last, a NULL counting

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT first(n), last(s), first(s ORDER BY n NULLS FIRST) AS a, last(n ORDER BY n DESC) AS b FROM t")
```
---
```output
┌────────────┬───────────┬─────────┬───────┐
│ "first"(n) │ "last"(s) │    a    │   b   │
│   int32    │  varchar  │ varchar │ int32 │
├────────────┼───────────┼─────────┼───────┤
│          1 │ w         │ NULL    │  NULL │
└────────────┴───────────┴─────────┴───────┘
```

### any that is not NULL

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT any_value(n ORDER BY n DESC) AS a, arbitrary(s) AS b, any_value(n) FILTER (WHERE n IS NULL) AS c FROM t")
```
---
```output
┌───────┬─────────┬───────┐
│   a   │    b    │   c   │
│ int32 │ varchar │ int32 │
├───────┼─────────┼───────┤
│     7 │ x       │  NULL │
└───────┴─────────┴───────┘
```

### the one beside the greatest and the least

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT g, arg_max(s, n) AS a, arg_min(s, d) AS b, max_by(dt, x) AS c, min_by(n, s) AS e FROM t GROUP BY g ORDER BY g")
```
---
```output
┌─────────┬─────────┬─────────┬────────────┬───────┐
│    g    │    a    │    b    │     c      │   e   │
│ varchar │ varchar │ varchar │    date    │ int32 │
├─────────┼─────────┼─────────┼────────────┼───────┤
│ a       │ y       │ x       │ 2024-01-04 │     1 │
│ b       │ w       │ x       │ 2024-03-01 │     7 │
└─────────┴─────────┴─────────┴────────────┴───────┘
```

### several of them

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT arg_max(s, n, 2) AS a, arg_min(n, d, 3) AS b, max(n, 2) AS c, min(s, 10) AS e FROM t")
```
---
```output
┌───────────┬───────────┬─────────┬─────────────────┐
│     a     │     b     │    c    │        e        │
│ varchar[] │  int32[]  │ int32[] │    varchar[]    │
├───────────┼───────────┼─────────┼─────────────────┤
│ [w, y]    │ [2, 1, 3] │ [7, 3]  │ [w, x, x, y, z] │
└───────────┴───────────┴─────────┴─────────────────┘
```

### none of them, and of no rows

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT arg_max(s, n) AS a, arg_max(s, n, 2) AS b, max(n, 2) AS c, first(n) AS e, any_value(n) AS f FROM t WHERE false")
```
---
```output
┌─────────┬───────────┬─────────┬───────┬───────┐
│    a    │     b     │    c    │   e   │   f   │
│ varchar │ varchar[] │ int32[] │ int32 │ int32 │
├─────────┼───────────┼─────────┼───────┼───────┤
│ NULL    │ NULL      │ NULL    │  NULL │  NULL │
└─────────┴───────────┴─────────┴───────┴───────┘
```

### so many as zero

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT arg_max(s, n, 0) FROM t")
```
---
```output
Invalid Input Error: Invalid input for arg_min/arg_max: n value must be > 0
```

### and as NULL

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT max(n, NULL::INTEGER) FROM t")
```
---
```output
Invalid Input Error: Invalid input for MIN/MAX: n value cannot be NULL
```

### the value there are most of

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT mode(n), mode(s) AS a, mode(g) AS b FROM t; SELECT mode(v) AS a FROM (VALUES (3), (1), (3), (1)) v(v) WHERE v < 3")
```
---
```output
┌───────────┬─────────┬─────────┐
│ "mode"(n) │    a    │    b    │
│   int32   │ varchar │ varchar │
├───────────┼─────────┼─────────┤
│         2 │ x       │ a       │
└───────────┴─────────┴─────────┘
┌───────┐
│   a   │
│ int32 │
├───────┤
│     1 │
└───────┘
```

## texts put together

### with a comma, and with another text

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT string_agg(s), string_agg(s, ' - ') AS a, string_agg(n, '') AS b, group_concat(d) AS c, listagg(dt, ' ') AS e FROM t WHERE n < 7")
```
---
```output
┌───────────────┬───────────────┬─────────┬─────────────────┬─────────────────────────────────────────────┐
│ string_agg(s) │       a       │    b    │        c        │                      e                      │
│    varchar    │    varchar    │ varchar │     varchar     │                   varchar                   │
├───────────────┼───────────────┼─────────┼─────────────────┼─────────────────────────────────────────────┤
│ x,y,z,x       │ x - y - z - x │ 1322    │ 1.5,2.5,4.0,0.5 │ 2024-01-01 2024-01-04 2024-02-01 2023-12-31 │
└───────────────┴───────────────┴─────────┴─────────────────┴─────────────────────────────────────────────┘
```

### in an order

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT string_agg(s, ',' ORDER BY n DESC), string_agg(s ORDER BY g DESC, n) AS a, string_agg(DISTINCT s, '-' ORDER BY s) AS b FROM t")
```
---
```output
┌────────────────────────────────────┬───────────┬─────────┐
│ string_agg(s, ',' ORDER BY n DESC) │     a     │    b    │
│              varchar               │  varchar  │ varchar │
├────────────────────────────────────┼───────────┼─────────┤
│ w,y,z,x,x                          │ z,x,w,x,y │ w-x-y-z │
└────────────────────────────────────┴───────────┴─────────┘
```

### a text a group

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT g, string_agg(upper(s), ', ' ORDER BY s) AS a FROM t GROUP BY g ORDER BY g")
```
---
```output
┌─────────┬─────────┐
│    g    │    a    │
│ varchar │ varchar │
├─────────┼─────────┤
│ a       │ X, Y    │
│ b       │ W, X, Z │
└─────────┴─────────┘
```

### with NULL between, and of no rows

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT string_agg(s, NULL) AS a, string_agg(s, ',') FILTER (WHERE false) AS b FROM t")
```
---
```output
┌─────────┬─────────┐
│    a    │    b    │
│ varchar │ varchar │
├─────────┼─────────┤
│ NULL    │ NULL    │
└─────────┴─────────┘
```

### the text between is one for all

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT string_agg(s, g) FROM t")
```
---
```output
Binder Error: The "arg" argument in function "string_agg" must be a constant expression
```

## an order in any aggregate

### a list

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT list(s ORDER BY n DESC, s), array_agg(DISTINCT s ORDER BY s DESC) AS a, sum(n ORDER BY n) AS b FROM t")
```
---
```output
┌────────────────────────────┬────────────────────┬────────┐
│ list(s ORDER BY n DESC, s) │         a          │   b    │
│         varchar[]          │     varchar[]      │ int128 │
├────────────────────────────┼────────────────────┼────────┤
│ [w, y, x, z, x, NULL]      │ [z, y, x, w, NULL] │     15 │
└────────────────────────────┴────────────────────┴────────┘
```

### with a FILTER after it

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT first(s ORDER BY n DESC) FILTER (WHERE n < 5), list(n ORDER BY n) FILTER (WHERE b) AS a FROM t")
```
---
```output
┌───────────────────────────────────────────────────┬───────────┐
│ "first"(s ORDER BY n DESC) FILTER (WHERE (n < 5)) │     a     │
│                      varchar                      │  int32[]  │
├───────────────────────────────────────────────────┼───────────┤
│ y                                                 │ [1, 2, 2] │
└───────────────────────────────────────────────────┴───────────┘
```

### by what DISTINCT does not see

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT list(DISTINCT n ORDER BY s) FROM t")
```
---
```output
Binder Error: In a DISTINCT aggregate, ORDER BY expressions must appear in the argument list
```

### by an aggregate

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT list(s ORDER BY sum(n)) FROM t")
```
---
```output
Binder Error: aggregate function calls cannot be nested
```

### in a function of a row

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT upper(s ORDER BY n) FROM t")
```
---
```output
Invalid Input Error: Function "upper" is a Scalar Function. "DISTINCT", "FILTER", and "ORDER BY" are only applicable to window and aggregate functions.
```

## the middle and the parts

### the median of numbers

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT median(n), median(d) AS a, median(x) AS b FROM t; SELECT median(n) AS a, median(d) AS b, median(x) AS c FROM t WHERE n IN (1, 3); SELECT median(v) AS a FROM (VALUES (-1.5), (-1.2)) v(v)")
```
---
```output
┌───────────┬────────┬──────────────┐
│ median(n) │   a    │      b       │
│  double   │ double │ decimal(6,2) │
├───────────┼────────┼──────────────┤
│       2.0 │    2.5 │         2.25 │
└───────────┴────────┴──────────────┘
┌────────┬────────┬──────────────┐
│   a    │   b    │      c       │
│ double │ double │ decimal(6,2) │
├────────┼────────┼──────────────┤
│    2.0 │    2.0 │         1.87 │
└────────┴────────┴──────────────┘
┌──────────────┐
│      a       │
│ decimal(2,1) │
├──────────────┤
│         -1.3 │
└──────────────┘
```

### of moments, times and intervals

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT median(dt) AS a FROM t WHERE n IN (1, 3); SELECT median(a) AS a, median(b) AS b, median(c) AS c FROM (VALUES (TIME '01:00:00', TIMESTAMP '2024-01-01 01:00:00', INTERVAL 1 DAY), (TIME '02:00:01', TIMESTAMP '2024-01-02 00:00:00', INTERVAL 1 MONTH)) v(a, b, c)")
```
---
```output
┌─────────────────────┐
│          a          │
│      timestamp      │
├─────────────────────┤
│ 2024-01-02 12:00:00 │
└─────────────────────┘
┌────────────┬─────────────────────┬──────────────────┐
│     a      │          b          │        c         │
│    time    │      timestamp      │     interval     │
├────────────┼─────────────────────┼──────────────────┤
│ 01:30:00.5 │ 2024-01-01 12:30:00 │ 15 days 12:00:00 │
└────────────┴─────────────────────┴──────────────────┘
```

### of what nothing is between

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT median(s) AS a, median(b) AS b FROM t")
```
---
```output
┌─────────┬─────────┐
│    a    │    b    │
│ varchar │ boolean │
├─────────┼─────────┤
│ x       │ true    │
└─────────┴─────────┘
```

### between two values, and one of them

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT quantile_cont(n, 0.3) AS a, quantile_disc(n, 0.3) AS b, quantile_cont(x, 0.3) AS c, quantile_cont(dt, 0.3) AS e, quantile_disc(s, 0.5) AS f, quantile(n, 0.9) AS h FROM t")
```
---
```output
┌────────┬───────┬──────────────┬─────────────────────┬─────────┬───────┐
│   a    │   b   │      c       │          e          │    f    │   h   │
│ double │ int32 │ decimal(6,2) │      timestamp      │ varchar │ int32 │
├────────┼───────┼──────────────┼─────────────────────┼─────────┼───────┤
│    2.0 │     2 │         1.65 │ 2024-01-01 14:24:00 │ x       │     7 │
└────────┴───────┴──────────────┴─────────────────────┴─────────┴───────┘
```

### several parts, and from the greatest

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT quantile_cont(n, [0.25, 0.5, 1]) AS a, quantile_disc(n, [0.1, 0.9]) AS b, quantile_cont(n, -0.25) AS c, quantile_disc(n, -0.25) AS e FROM t")
```
---
```output
┌─────────────────┬─────────┬────────┬───────┐
│        a        │    b    │   c    │   e   │
│    double[]     │ int32[] │ double │ int32 │
├─────────────────┼─────────┼────────┼───────┤
│ [2.0, 2.0, 7.0] │ [1, 7]  │    3.0 │     3 │
└─────────────────┴─────────┴────────┴───────┘
```

### a 32-bit float stays one

```x
(sql "SELECT median(r) AS a, quantile_cont(r, 0.3) AS b FROM (VALUES (1.1::REAL), (2.2::REAL)) v(r)")
```
---
```output
┌───────────┬───────────┐
│     a     │     b     │
│   float   │   float   │
├───────────┼───────────┤
│ 1.6500001 │ 1.4300001 │
└───────────┴───────────┘
```

### a part past the whole

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT quantile_cont(n, 1.5) FROM t")
```
---
```output
Binder Error: QUANTILE can only take parameters in the range [-1, 1]
```

### a part that is NULL

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT quantile_disc(n, NULL) FROM t")
```
---
```output
Binder Error: The "quantile" argument in function "quantile_disc" must not be NULL
```

### a part that is a column

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT quantile_cont(n, d) FROM t")
```
---
```output
Binder Error: The "quantile" argument in function "quantile_cont" must be a constant expression
```

### between two texts

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT quantile_cont(s, 0.5) FROM t")
```
---
```output
Binder Error: No function matches the given name and argument types 'quantile_cont(VARCHAR, DECIMAL(2,1))'.
```

## the spread of numbers

### a sample's and a population's

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT stddev(n), var_samp(n) AS a, stddev_pop(n) AS b, var_pop(n) AS c, sem(n) AS e FROM t")
```
---
```output
┌───────────────────┬────────┬────────────────────┬────────┬───────────────────┐
│     stddev(n)     │   a    │         b          │   c    │         e         │
│      double       │ double │       double       │ double │      double       │
├───────────────────┼────────┼────────────────────┼────────┼───────────────────┤
│ 2.345207879911715 │    5.5 │ 2.0976176963403033 │    4.4 │ 0.938083151964686 │
└───────────────────┴────────┴────────────────────┴────────┴───────────────────┘
```

### doubles and decimals

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT stddev(d) AS a, variance(d) AS b, stddev_pop(x) AS c, var_pop(x) AS e FROM t")
```
---
```output
┌──────────────────┬────────────────────┬───────────────────┬────────────────────┐
│        a         │         b          │         c         │         e          │
│      double      │       double       │      double       │       double       │
├──────────────────┼────────────────────┼───────────────────┼────────────────────┤
│ 3.43874977280988 │ 11.825000000000001 │ 3.448752818048867 │ 11.893896000000002 │
└──────────────────┴────────────────────┴───────────────────┴────────────────────┘
```

### one value, and none

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT stddev(n) AS a, var_pop(n) AS b, sem(n) AS c FROM t WHERE n = 1; SELECT stddev(n) AS a, var_pop(n) AS b, covar_pop(n, d) AS c FROM t WHERE false")
```
---
```output
┌────────┬────────┬────────┐
│   a    │   b    │   c    │
│ double │ double │ double │
├────────┼────────┼────────┤
│   NULL │    0.0 │    0.0 │
└────────┴────────┴────────┘
┌────────┬────────┬────────┐
│   a    │   b    │   c    │
│ double │ double │ double │
├────────┼────────┼────────┤
│   NULL │   NULL │   NULL │
└────────┴────────┴────────┘
```

### two numbers together

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT corr(n, d) AS a, covar_pop(n, d) AS b, covar_samp(n, d) AS c, corr(n, 1) AS e FROM t")
```
---
```output
┌────────────────────┬────────┬────────┬────────┐
│         a          │   b    │   c    │   e    │
│       double       │ double │ double │ double │
├────────────────────┼────────┼────────┼────────┤
│ 0.9144924097444985 │    5.9 │  7.375 │    nan │
└────────────────────┴────────┴────────┴────────┘
```

### a text has none

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT stddev(s) FROM t")
```
---
```output
Binder Error: No function matches the given name and argument types 'stddev(VARCHAR)'.
```

### nor have a number and a text

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT corr(n, s) FROM t")
```
---
```output
Binder Error: No function matches the given name and argument types 'corr(INTEGER, VARCHAR)'.
```

## truths and products

### all, any and how many

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT bool_and(n > 0) AS a, bool_or(n > 5) AS b, bool_and(b) AS c, count_if(n > 1) AS e, countif(b) AS f FROM t; SELECT bool_and(b) AS a, count_if(b) AS b FROM t WHERE b IS NULL")
```
---
```output
┌─────────┬─────────┬─────────┬────────┬────────┐
│    a    │    b    │    c    │   e    │   f    │
│ boolean │ boolean │ boolean │ int128 │ int128 │
├─────────┼─────────┼─────────┼────────┼────────┤
│ true    │ true    │ false   │      4 │      3 │
└─────────┴─────────┴─────────┴────────┴────────┘
┌─────────┬────────┐
│    a    │   b    │
│ boolean │ int128 │
├─────────┼────────┤
│ NULL    │   NULL │
└─────────┴────────┘
```

### a number is no truth

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT bool_and(n) FROM t")
```
---
```output
Binder Error: No function matches the given name and argument types 'bool_and(INTEGER)'.
```

### values multiplied

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT product(n), product(DISTINCT n) AS a, product(x) AS b FROM t")
```
---
```output
┌────────────┬────────┬────────────────────┐
│ product(n) │   a    │         b          │
│   double   │ double │       double       │
├────────────┼────────┼────────────────────┤
│       84.0 │   42.0 │ 13.486500000000001 │
└────────────┴────────┴────────────────────┘
```

## with the rest of a statement

### over a window

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT n, string_agg(s, ',') OVER (PARTITION BY g ORDER BY n) AS a, median(n) OVER (ORDER BY n ROWS BETWEEN 1 PRECEDING AND CURRENT ROW) AS b, arg_max(s, n) OVER (ORDER BY n) AS c FROM t ORDER BY n, a")
```
---
```output
┌───────┬─────────┬────────┬─────────┐
│   n   │    a    │   b    │    c    │
│ int32 │ varchar │ double │ varchar │
├───────┼─────────┼────────┼─────────┤
│     1 │ x       │    1.0 │ x       │
│     2 │ z,x     │    1.5 │ z       │
│     2 │ z,x     │    2.0 │ z       │
│     3 │ x,y     │    2.5 │ y       │
│     7 │ z,x,w   │    5.0 │ w       │
│  NULL │ x,y     │    7.0 │ w       │
└───────┴─────────┴────────┴─────────┘
```

### in HAVING and in ORDER BY

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT g, median(d) AS m FROM t GROUP BY g HAVING median(d) > 1 ORDER BY max(d) DESC")
```
---
```output
┌─────────┬────────┐
│    g    │   m    │
│ varchar │ double │
├─────────┼────────┤
│ b       │    4.0 │
│ a       │    2.0 │
└─────────┴────────┘
```

### too many arguments

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT first(s, n) FROM t")
```
---
```output
Binder Error: No function matches the given name and argument types 'first(VARCHAR, INTEGER)'.
```

### a star

```x
(sql "CREATE OR REPLACE TABLE t (g VARCHAR, n INTEGER, s VARCHAR, d DOUBLE, x DECIMAL(6,2), dt DATE, b BOOLEAN); INSERT INTO t VALUES ('a', 1, 'x', 1.5, 1.50, '2024-01-01', true), ('a', 3, 'y', 2.5, 2.25, '2024-01-04', false), ('a', NULL, NULL, NULL, NULL, NULL, NULL), ('b', 2, 'z', 4.0, 4.00, '2024-02-01', true), ('b', 2, 'x', 0.5, 0.10, '2023-12-31', true), ('b', 7, 'w', 9.25, 9.99, '2024-03-01', false); SELECT median(*) FROM t")
```
---
```output
Binder Error: No function matches the given name and argument types 'median()'.
```
