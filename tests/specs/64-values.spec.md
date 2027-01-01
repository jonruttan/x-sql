VALUES as a table: after FROM, in parentheses, and as a statement of its
own (`lib/sql/parse.x`, `lib/sql/exec.x`). Its columns are col0, col1
and on unless an alias names them, each in the type its values share, a
string written as it is cast to that type.

Expected output is DuckDB 2.0.1's own, taken from `duckdb -no-agent -c`, unless a case says otherwise.

## values

### a VALUES list is a table of a FROM, its columns col0 and on

```x
(sql "select v.* from values (1), (3), (3), (7) as v")
```
---
```output
┌───────┐
│ col0  │
│ int32 │
├───────┤
│     1 │
│     3 │
│     3 │
│     7 │
└───────┘
```

### an alias names its columns

```x
(sql "from values ([1], [2, 3]) as v(a, b)")
```
---
```output
┌─────────┬─────────┐
│    a    │    b    │
│ int32[] │ int32[] │
├─────────┼─────────┤
│ [1]     │ [2, 3]  │
└─────────┴─────────┘
```

### VALUES in parentheses, its alias after them

```x
(sql "select * from (values (1, 'x'), (2, 'y')) t(n, s) where n > 1")
```
---
```output
┌───────┬─────────┐
│   n   │    s    │
│ int32 │ varchar │
├───────┼─────────┤
│     2 │ y       │
└───────┴─────────┘
```

### VALUES alone is a statement, each column in the type its values share

```x
(sql "values (1, 'a'), (2.5, NULL)")
```
---
```output
┌───────────────┬─────────┐
│     col0      │  col1   │
│ decimal(11,1) │ varchar │
├───────────────┼─────────┤
│           1.0 │ a       │
│           2.5 │ NULL    │
└───────────────┴─────────┘
```

### a string written as it is takes the type of the column's other values

```x
(sql "values (1), ('2')")
```
---
```output
┌───────┐
│ col0  │
│ int32 │
├───────┤
│     1 │
│     2 │
└───────┘
```

### a column of NULLs alone

```x
(sql "values (NULL), (NULL)")
```
---
```output
┌────────┐
│  col0  │
│ "null" │
├────────┤
│ NULL   │
│ NULL   │
└────────┘
```

### VALUES with ORDER BY and LIMIT

```x
(sql "values (3), (1), (2) order by col0 limit 2")
```
---
```output
┌───────┐
│ col0  │
│ int32 │
├───────┤
│     1 │
│     2 │
└───────┘
```

### VALUES as a side of a set operation

```x
(sql "values (1) union all select 2")
```
---
```output
┌───────┐
│ col0  │
│ int32 │
├───────┤
│     1 │
│     2 │
└───────┘
```

### a table made AS a VALUES list

```x
(sql "create or replace table t as values (1, 'a'); from t")
```
---
```output
┌───────┬─────────┐
│ col0  │  col1   │
│ int32 │ varchar │
├───────┼─────────┤
│     1 │ a       │
└───────┴─────────┘
```

### VALUES in a subquery is spelled back as DuckDB spells it

```x
(sql "select (select count(*) from (values (1, 'a'), (2 + 3, 'b')))")
```
---
```output
┌────────────────────────────────────────────────────────────────────────────────────────────┐
│ (SELECT count_star() FROM (SELECT * FROM (VALUES (1, 'a'), ((2 + 3), 'b')) AS valueslist)) │
│                                           int64                                            │
├────────────────────────────────────────────────────────────────────────────────────────────┤
│                                                                                          2 │
└────────────────────────────────────────────────────────────────────────────────────────────┘
```

### rows of different lengths are refused

```x
(sql "values (1), (2, 3)")
```
---
```output
Parser Error: VALUES lists must all be the same length, expected 1 entry but found a list with 2 entries
```
