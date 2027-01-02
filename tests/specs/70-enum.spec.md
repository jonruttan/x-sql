# types of one's own, and the ENUM

`CREATE TYPE` and `DROP TYPE`, and a value that is one of a few texts in an
order (`lib/sql/types.x`).

Expected output is DuckDB 2.0.1's own, taken from `duckdb -no-agent -c`,
an error's first line but where a type is in use, whose error is whole.
Each case names its types and tables its own way, as the cases share a
session.

## a type made

### a column of one

```x
(sql "CREATE TYPE mood1 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p1 (n VARCHAR, m mood1); INSERT INTO p1 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT * FROM p1 ORDER BY n")
```
---
```output
┌─────────┬────────────────────────────┐
│    n    │             m              │
│ varchar │ enum('sad', 'ok', 'happy') │
├─────────┼────────────────────────────┤
│ a       │ happy                      │
│ b       │ sad                        │
│ c       │ NULL                       │
│ d       │ ok                         │
└─────────┴────────────────────────────┘
```

### its name in any case, and one in quotes

```x
(sql "CREATE TYPE mood2 AS ENUM ('ok'); CREATE TYPE \"My Type2\" AS ENUM ('it''s', 'B'); SELECT 'ok'::mood2 AS a, 'it''s'::\"My Type2\" AS b")
```
---
```output
┌────────────┬────────────────────┐
│     a      │         b          │
│ enum('ok') │ enum('it''s', 'B') │
├────────────┼────────────────────┤
│ ok         │ it's               │
└────────────┴────────────────────┘
```

### one written where it is used

```x
(sql "SELECT 'a'::ENUM('a', 'b'), {'a': 'x'}::STRUCT(a ENUM('x', 'Y')) AS s")
```
---
```output
┌─────────────────────────────┬──────────────────────────┐
│ CAST('a' AS ENUM('a', 'b')) │            s             │
│       enum('a', 'b')        │ struct(a enum('x', 'Y')) │
├─────────────────────────────┼──────────────────────────┤
│ a                           │ {'a': x}                 │
└─────────────────────────────┴──────────────────────────┘
```

### a type before a text

```x
(sql "CREATE TYPE mood4 AS ENUM ('sad', 'ok', 'happy'); SELECT mood4 'ok'")
```
---
```output
┌────────────────────────────┐
│    CAST('ok' AS mood4)     │
│ enum('sad', 'ok', 'happy') │
├────────────────────────────┤
│ ok                         │
└────────────────────────────┘
```

### the values of a column

```x
(sql "CREATE TYPE mood5 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p5 (n VARCHAR, m mood5); INSERT INTO p5 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); CREATE TYPE names5 AS ENUM (SELECT n FROM p5 UNION ALL SELECT n FROM p5 UNION ALL SELECT NULL); SELECT enum_range(NULL::names5) AS r")
```
---
```output
┌──────────────┐
│      r       │
│  varchar[]   │
├──────────────┤
│ [a, b, c, d] │
└──────────────┘
```

### another name for a type

```x
(sql "CREATE TYPE whole6 AS INTEGER; CREATE TYPE point6 AS STRUCT(x whole6, y whole6); SELECT 1::whole6 AS a, {'x': 1, 'y': 2}::point6 AS b")
```
---
```output
┌───────┬──────────────────────────────┐
│   a   │              b               │
│ int32 │ struct(x integer, y integer) │
├───────┼──────────────────────────────┤
│     1 │ {'x': 1, 'y': 2}             │
└───────┴──────────────────────────────┘
```

### one that is there already

```x
(sql "CREATE TYPE mood7 AS ENUM ('sad', 'ok', 'happy'); CREATE TYPE mood7 AS ENUM ('a')")
```
---
```output
Catalog Error: Type with name "mood7" already exists!
```

### IF NOT EXISTS keeps it, and OR REPLACE does not

```x
(sql "CREATE TYPE mood8 AS ENUM ('sad', 'ok', 'happy'); CREATE TYPE IF NOT EXISTS mood8 AS ENUM ('a'); SELECT 'ok'::mood8 AS a; CREATE OR REPLACE TYPE mood8 AS ENUM ('a'); SELECT 'a'::mood8 AS b")
```
---
```output
┌────────────────────────────┐
│             a              │
│ enum('sad', 'ok', 'happy') │
├────────────────────────────┤
│ ok                         │
└────────────────────────────┘
┌───────────┐
│     b     │
│ enum('a') │
├───────────┤
│ a         │
└───────────┘
```

### both at once

```x
(sql "CREATE OR REPLACE TYPE IF NOT EXISTS mood9 AS ENUM ('a')")
```
---
```output
Parser Error: Cannot specify both OR REPLACE and IF NOT EXISTS within single create statement
```

### a name DuckDB has

```x
(sql "CREATE TYPE integer AS ENUM ('a')")
```
---
```output
Catalog Error: Type with name "integer" already exists!
```

### a value twice

```x
(sql "CREATE TYPE mood11 AS ENUM ('a', 'b', 'a')")
```
---
```output
Invalid Input Error: Attempted to create ENUM type with duplicate value a
```

### two columns for the values

```x
(sql "CREATE TYPE mood12 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p12 (n VARCHAR, m mood12); INSERT INTO p12 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); CREATE TYPE two AS ENUM (SELECT n, m FROM p12)")
```
---
```output
Binder Error: The query must return a single column
```

### a name nothing has

```x
(sql "SELECT 1::nothing")
```
---
```output
Catalog Error: Type with name nothing does not exist!
```

### a table with such a column

```x
(sql "CREATE TABLE u (a nothing)")
```
---
```output
Catalog Error: Type with name nothing does not exist!
```

## a type gone

### dropped

```x
(sql "CREATE TYPE mood15 AS ENUM ('sad', 'ok', 'happy'); DROP TYPE mood15; SELECT 'ok'::mood15")
```
---
```output
Catalog Error: Type with name mood15 does not exist!
```

### one that is not there

```x
(sql "DROP TYPE nothing")
```
---
```output
Catalog Error: Type with name nothing does not exist!
```

### IF EXISTS

```x
(sql "DROP TYPE IF EXISTS nothing; SELECT 1 AS a")
```
---
```output
┌───────┐
│   a   │
│ int32 │
├───────┤
│     1 │
└───────┘
```

### one a table is made with

```x
(sql "CREATE TYPE dep18 AS ENUM ('a'); CREATE TABLE p18 (l dep18[]); DROP TYPE dep18")
```
---
```output
Dependency Error: Cannot drop entry "dep18" because there are entries that depend on it.
table "p18" depends on type "dep18".
Use DROP...CASCADE to drop all dependents.
```

### one a type is made with

```x
(sql "CREATE TYPE dep19 AS ENUM ('a'); CREATE TYPE w19 AS STRUCT(a dep19); CREATE OR REPLACE TYPE dep19 AS ENUM ('b')")
```
---
```output
Dependency Error: Cannot drop entry "dep19" because there are entries that depend on it.
type "w19" depends on type "dep19".
Use DROP...CASCADE to drop all dependents.
```

### the table gone first

```x
(sql "CREATE TYPE mood20 AS ENUM ('a'); CREATE TABLE p20 (a mood20); DROP TABLE p20; DROP TYPE mood20; SELECT 1 AS a")
```
---
```output
┌───────┐
│   a   │
│ int32 │
├───────┤
│     1 │
└───────┘
```

## a value

### made of a text

```x
(sql "CREATE TYPE mood21 AS ENUM ('sad', 'ok', 'happy'); SELECT 'ok'::mood21, typeof('ok'::mood21), NULL::mood21 IS NULL AS n")
```
---
```output
┌────────────────────────────┬──────────────────────────────┬─────────┐
│    CAST('ok' AS mood21)    │ typeof(CAST('ok' AS mood21)) │    n    │
│ enum('sad', 'ok', 'happy') │           varchar            │ boolean │
├────────────────────────────┼──────────────────────────────┼─────────┤
│ ok                         │ ENUM('sad', 'ok', 'happy')   │ true    │
└────────────────────────────┴──────────────────────────────┴─────────┘
```

### a text that is none of them

```x
(sql "CREATE TYPE mood22 AS ENUM ('sad', 'ok', 'happy'); SELECT 'x'::mood22")
```
---
```output
Conversion Error: Could not convert string 'x' to ENUM('sad', 'ok', 'happy')
```

### put in a table

```x
(sql "CREATE TYPE mood23 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p23 (n VARCHAR, m mood23); INSERT INTO p23 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); INSERT INTO p23 VALUES ('z', 'angry')")
```
---
```output
Conversion Error: Could not convert string 'angry' to ENUM('sad', 'ok', 'happy')
```

### a number is none

```x
(sql "CREATE TYPE mood24 AS ENUM ('sad', 'ok', 'happy'); SELECT 1::mood24")
```
---
```output
Conversion Error: Unimplemented type for cast (INTEGER -> ENUM('sad', 'ok', 'happy'))
```

### made a text, and a text made a number

```x
(sql "CREATE TYPE mood25 AS ENUM ('sad', 'ok', 'happy'); CREATE TYPE digit25 AS ENUM ('1', '2'); SELECT 'ok'::mood25::VARCHAR AS a, '2'::digit25::INTEGER + 1 AS b")
```
---
```output
┌─────────┬───────┐
│    a    │   b   │
│ varchar │ int32 │
├─────────┼───────┤
│ ok      │     3 │
└─────────┴───────┘
```

### made one of another

```x
(sql "CREATE TYPE mood26 AS ENUM ('sad', 'ok', 'happy'); CREATE TYPE other26 AS ENUM ('ok', 'x'); SELECT 'ok'::mood26::other26 AS a")
```
---
```output
┌─────────────────┐
│        a        │
│ enum('ok', 'x') │
├─────────────────┤
│ ok              │
└─────────────────┘
```

### another that has it not

```x
(sql "CREATE TYPE mood27 AS ENUM ('sad', 'ok', 'happy'); CREATE TYPE other27 AS ENUM ('ok', 'x'); SELECT 'sad'::mood27::other27 AS a")
```
---
```output
Conversion Error: Type ENUM('sad', 'ok', 'happy') with value sad can't be cast to the destination type ENUM('ok', 'x')
```

### changed

```x
(sql "CREATE TYPE mood28 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p28 (n VARCHAR, m mood28); INSERT INTO p28 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); UPDATE p28 SET m = 'ok' WHERE m IS NULL; SELECT m, count(*) AS n FROM p28 GROUP BY m ORDER BY m")
```
---
```output
┌────────────────────────────┬───────┐
│             m              │   n   │
│ enum('sad', 'ok', 'happy') │ int64 │
├────────────────────────────┼───────┤
│ sad                        │     1 │
│ ok                         │     2 │
│ happy                      │     1 │
└────────────────────────────┴───────┘
```

### in a list and in a struct

```x
(sql "CREATE TYPE mood29 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p29 (n VARCHAR, m mood29); INSERT INTO p29 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT [m, 'sad'::mood29] AS l, {'k': m} AS s, [m, 'ok'] AS t FROM p29 ORDER BY n")
```
---
```output
┌──────────────────────────────┬──────────────────────────────────────┬─────────────┐
│              l               │                  s                   │      t      │
│ enum('sad', 'ok', 'happy')[] │ struct(k enum('sad', 'ok', 'happy')) │  varchar[]  │
├──────────────────────────────┼──────────────────────────────────────┼─────────────┤
│ [happy, sad]                 │ {'k': happy}                         │ [happy, ok] │
│ [sad, sad]                   │ {'k': sad}                           │ [sad, ok]   │
│ [NULL, sad]                  │ {'k': NULL}                          │ [NULL, ok]  │
│ [ok, sad]                    │ {'k': ok}                            │ [ok, ok]    │
└──────────────────────────────┴──────────────────────────────────────┴─────────────┘
```

### a list of texts made a list of them

```x
(sql "CREATE TYPE mood30 AS ENUM ('sad', 'ok', 'happy'); SELECT ['ok', 'sad']::mood30[] AS l")
```
---
```output
┌──────────────────────────────┐
│              l               │
│ enum('sad', 'ok', 'happy')[] │
├──────────────────────────────┤
│ [ok, sad]                    │
└──────────────────────────────┘
```

## the order of its values

### sorted by it

```x
(sql "CREATE TYPE mood31 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p31 (n VARCHAR, m mood31); INSERT INTO p31 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT m FROM p31 ORDER BY m; SELECT m FROM p31 ORDER BY m DESC NULLS LAST")
```
---
```output
┌────────────────────────────┐
│             m              │
│ enum('sad', 'ok', 'happy') │
├────────────────────────────┤
│ sad                        │
│ ok                         │
│ happy                      │
│ NULL                       │
└────────────────────────────┘
┌────────────────────────────┐
│             m              │
│ enum('sad', 'ok', 'happy') │
├────────────────────────────┤
│ happy                      │
│ ok                         │
│ sad                        │
│ NULL                       │
└────────────────────────────┘
```

### beside another of the type

```x
(sql "CREATE TYPE mood32 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p32 (n VARCHAR, m mood32); INSERT INTO p32 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT m, m > 'sad'::mood32 AS a, m = 'ok'::mood32 AS b, m BETWEEN 'sad'::mood32 AND 'ok'::mood32 AS c FROM p32 ORDER BY n")
```
---
```output
┌────────────────────────────┬─────────┬─────────┬─────────┐
│             m              │    a    │    b    │    c    │
│ enum('sad', 'ok', 'happy') │ boolean │ boolean │ boolean │
├────────────────────────────┼─────────┼─────────┼─────────┤
│ happy                      │ true    │ false   │ false   │
│ sad                        │ false   │ false   │ true    │
│ NULL                       │ NULL    │ NULL    │ NULL    │
│ ok                         │ true    │ true    │ true    │
└────────────────────────────┴─────────┴─────────┴─────────┘
```

### beside a text, as a text

```x
(sql "CREATE TYPE mood33 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p33 (n VARCHAR, m mood33); INSERT INTO p33 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT m, m > 'ok' AS a, m = 'ok' AS b, m = 'Ok' AS c, m IN ('ok', 'other') AS d FROM p33 ORDER BY n")
```
---
```output
┌────────────────────────────┬─────────┬─────────┬─────────┬─────────┐
│             m              │    a    │    b    │    c    │    d    │
│ enum('sad', 'ok', 'happy') │ boolean │ boolean │ boolean │ boolean │
├────────────────────────────┼─────────┼─────────┼─────────┼─────────┤
│ happy                      │ false   │ false   │ false   │ false   │
│ sad                        │ true    │ false   │ false   │ false   │
│ NULL                       │ NULL    │ NULL    │ NULL    │ NULL    │
│ ok                         │ false   │ true    │ false   │ true    │
└────────────────────────────┴─────────┴─────────┴─────────┴─────────┘
```

### beside one of another type, as a text

```x
(sql "CREATE TYPE mood34 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p34 (n VARCHAR, m mood34); INSERT INTO p34 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); CREATE TYPE other34 AS ENUM ('happy', 'sad', 'ok'); SELECT m, m > 'ok'::other34 AS a, m = 'ok'::other34 AS b FROM p34 ORDER BY n")
```
---
```output
┌────────────────────────────┬─────────┬─────────┐
│             m              │    a    │    b    │
│ enum('sad', 'ok', 'happy') │ boolean │ boolean │
├────────────────────────────┼─────────┼─────────┤
│ happy                      │ false   │ false   │
│ sad                        │ true    │ false   │
│ NULL                       │ NULL    │ NULL    │
│ ok                         │ false   │ true    │
└────────────────────────────┴─────────┴─────────┘
```

### the least and the greatest

```x
(sql "CREATE TYPE mood35 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p35 (n VARCHAR, m mood35); INSERT INTO p35 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT min(m) AS a, max(m) AS b, greatest('ok'::mood35, 'sad'::mood35) AS c, typeof(min(m)) AS d FROM p35")
```
---
```output
┌────────────────────────────┬────────────────────────────┬────────────────────────────┬────────────────────────────┐
│             a              │             b              │             c              │             d              │
│ enum('sad', 'ok', 'happy') │ enum('sad', 'ok', 'happy') │ enum('sad', 'ok', 'happy') │          varchar           │
├────────────────────────────┼────────────────────────────┼────────────────────────────┼────────────────────────────┤
│ sad                        │ happy                      │ ok                         │ ENUM('sad', 'ok', 'happy') │
└────────────────────────────┴────────────────────────────┴────────────────────────────┴────────────────────────────┘
```

### a list in order

```x
(sql "CREATE TYPE mood36 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p36 (n VARCHAR, m mood36); INSERT INTO p36 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT list_sort(list(m)) AS a, list_max(list(m)) AS b FROM p36")
```
---
```output
┌──────────────────────────────┬────────────────────────────┐
│              a               │             b              │
│ enum('sad', 'ok', 'happy')[] │ enum('sad', 'ok', 'happy') │
├──────────────────────────────┼────────────────────────────┤
│ [sad, ok, happy, NULL]       │ happy                      │
└──────────────────────────────┴────────────────────────────┘
```

### a window by it

```x
(sql "CREATE TYPE mood37 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p37 (n VARCHAR, m mood37); INSERT INTO p37 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT n, rank() OVER (ORDER BY m) AS r, lag(m) OVER (ORDER BY n) AS g FROM p37 ORDER BY n")
```
---
```output
┌─────────┬───────┬────────────────────────────┐
│    n    │   r   │             g              │
│ varchar │ int64 │ enum('sad', 'ok', 'happy') │
├─────────┼───────┼────────────────────────────┤
│ a       │     3 │ NULL                       │
│ b       │     1 │ happy                      │
│ c       │     4 │ sad                        │
│ d       │     2 │ NULL                       │
└─────────┴───────┴────────────────────────────┘
```

## with other values

### functions of a text

```x
(sql "CREATE TYPE mood38 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p38 (n VARCHAR, m mood38); INSERT INTO p38 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT m || '!' AS a, upper(m) AS b, length(m) AS c, m LIKE 'h%' AS d, m[1] AS e, concat(m, '-', m) AS f, replace(m, 'a', 'o') AS g FROM p38 ORDER BY n")
```
---
```output
┌─────────┬─────────┬───────┬─────────┬─────────┬─────────────┬─────────┐
│    a    │    b    │   c   │    d    │    e    │      f      │    g    │
│ varchar │ varchar │ int64 │ boolean │ varchar │   varchar   │ varchar │
├─────────┼─────────┼───────┼─────────┼─────────┼─────────────┼─────────┤
│ happy!  │ HAPPY   │     5 │ true    │ h       │ happy-happy │ hoppy   │
│ sad!    │ SAD     │     3 │ false   │ s       │ sad-sad     │ sod     │
│ NULL    │ NULL    │  NULL │ NULL    │ NULL    │ -           │ NULL    │
│ ok!     │ OK      │     2 │ false   │ o       │ ok-ok       │ ok      │
└─────────┴─────────┴───────┴─────────┴─────────┴─────────────┴─────────┘
```

### one type for it and a text

```x
(sql "CREATE TYPE mood39 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p39 (n VARCHAR, m mood39); INSERT INTO p39 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT coalesce(m, 'none') AS a, typeof(coalesce(m, 'ok')) AS b, typeof(coalesce(m, m)) AS c, typeof(CASE WHEN n = 'a' THEN m ELSE 'ok' END) AS d, nullif(m, 'ok') AS e FROM p39 ORDER BY n")
```
---
```output
┌─────────┬─────────┬────────────────────────────┬─────────┬────────────────────────────┐
│    a    │    b    │             c              │    d    │             e              │
│ varchar │ varchar │          varchar           │ varchar │ enum('sad', 'ok', 'happy') │
├─────────┼─────────┼────────────────────────────┼─────────┼────────────────────────────┤
│ happy   │ VARCHAR │ ENUM('sad', 'ok', 'happy') │ VARCHAR │ happy                      │
│ sad     │ VARCHAR │ ENUM('sad', 'ok', 'happy') │ VARCHAR │ sad                        │
│ none    │ VARCHAR │ ENUM('sad', 'ok', 'happy') │ VARCHAR │ NULL                       │
│ ok      │ VARCHAR │ ENUM('sad', 'ok', 'happy') │ VARCHAR │ NULL                       │
└─────────┴─────────┴────────────────────────────┴─────────┴────────────────────────────┘
```

### grouped and counted

```x
(sql "CREATE TYPE mood40 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p40 (n VARCHAR, m mood40); INSERT INTO p40 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT m, count(*) AS n FROM p40 GROUP BY m ORDER BY m; SELECT count(DISTINCT m) AS a, list(m) AS b FROM p40")
```
---
```output
┌────────────────────────────┬───────┐
│             m              │   n   │
│ enum('sad', 'ok', 'happy') │ int64 │
├────────────────────────────┼───────┤
│ sad                        │     1 │
│ ok                         │     1 │
│ happy                      │     1 │
│ NULL                       │     1 │
└────────────────────────────┴───────┘
┌───────┬──────────────────────────────┐
│   a   │              b               │
│ int64 │ enum('sad', 'ok', 'happy')[] │
├───────┼──────────────────────────────┤
│     3 │ [happy, sad, NULL, ok]       │
└───────┴──────────────────────────────┘
```

### tables joined by it

```x
(sql "CREATE TYPE mood41 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p41 (n VARCHAR, m mood41); INSERT INTO p41 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT a.n, b.w, b.i FROM p41 a JOIN (VALUES ('ok', 1), ('sad', 2)) b(w, i) ON a.m = b.w ORDER BY b.i; SELECT a.n, b.n AS o FROM p41 a JOIN p41 b ON a.m = b.m ORDER BY a.n")
```
---
```output
┌─────────┬─────────┬───────┐
│    n    │    w    │   i   │
│ varchar │ varchar │ int32 │
├─────────┼─────────┼───────┤
│ d       │ ok      │     1 │
│ b       │ sad     │     2 │
└─────────┴─────────┴───────┘
┌─────────┬─────────┐
│    n    │    o    │
│ varchar │ varchar │
├─────────┼─────────┤
│ a       │ a       │
│ b       │ b       │
│ d       │ d       │
└─────────┴─────────┘
```

### rows of two statements

```x
(sql "CREATE TYPE mood42 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p42 (n VARCHAR, m mood42); INSERT INTO p42 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); SELECT m FROM p42 UNION SELECT 'sad'::mood42 ORDER BY m; SELECT m FROM p42 INTERSECT SELECT 'ok'")
```
---
```output
┌────────────────────────────┐
│             m              │
│ enum('sad', 'ok', 'happy') │
├────────────────────────────┤
│ sad                        │
│ ok                         │
│ happy                      │
│ NULL                       │
└────────────────────────────┘
┌─────────┐
│    m    │
│ varchar │
├─────────┤
│ ok      │
└─────────┘
```

### rows of values

```x
(sql "CREATE TYPE mood43 AS ENUM ('sad', 'ok', 'happy'); SELECT typeof(a) AS a FROM (VALUES ('ok'::mood43), ('sad'::mood43)) v(a); SELECT typeof(a) AS a FROM (VALUES ('ok'::mood43), ('sad')) v(a)")
```
---
```output
┌────────────────────────────┐
│             a              │
│          varchar           │
├────────────────────────────┤
│ ENUM('sad', 'ok', 'happy') │
│ ENUM('sad', 'ok', 'happy') │
└────────────────────────────┘
┌─────────┐
│    a    │
│ varchar │
├─────────┤
│ VARCHAR │
│ VARCHAR │
└─────────┘
```

### no number is added to it

```x
(sql "CREATE TYPE mood44 AS ENUM ('sad', 'ok', 'happy'); SELECT sum('ok'::mood44)")
```
---
```output
Binder Error: No function matches the given name and argument types 'sum(ENUM('sad', 'ok', 'happy'))'.
```

### no truth

```x
(sql "CREATE TYPE mood45 AS ENUM ('sad', 'ok', 'happy'); SELECT NOT 'ok'::mood45")
```
---
```output
Conversion Error: Could not convert string 'ok' to BOOL
```

## what an ENUM holds

### its values

```x
(sql "CREATE TYPE mood46 AS ENUM ('sad', 'ok', 'happy'); SELECT enum_range(NULL::mood46) AS a, enum_first(NULL::mood46) AS b, enum_last('ok'::mood46) AS c, enum_code('ok'::mood46) AS d, enum_code(NULL::mood46) AS e")
```
---
```output
┌──────────────────┬─────────┬─────────┬───────┬───────┐
│        a         │    b    │    c    │   d   │   e   │
│    varchar[]     │ varchar │ varchar │ uint8 │ uint8 │
├──────────────────┼─────────┼─────────┼───────┼───────┤
│ [sad, ok, happy] │ sad     │ happy   │     1 │  NULL │
└──────────────────┴─────────┴─────────┴───────┴───────┘
```

### from one to another

```x
(sql "CREATE TYPE mood47 AS ENUM ('sad', 'ok', 'happy'); SELECT enum_range_boundary('sad'::mood47, 'ok'::mood47) AS a, enum_range_boundary(NULL, 'ok'::mood47) AS b, enum_range_boundary('ok'::mood47, NULL) AS c, enum_range_boundary('happy'::mood47, 'sad'::mood47) AS d")
```
---
```output
┌───────────┬───────────┬─────────────┬───────────┐
│     a     │     b     │      c      │     d     │
│ varchar[] │ varchar[] │  varchar[]  │ varchar[] │
├───────────┼───────────┼─────────────┼───────────┤
│ [sad, ok] │ [sad, ok] │ [ok, happy] │ []        │
└───────────┴───────────┴─────────────┴───────────┘
```

### of a text

```x
(sql "SELECT enum_range('a')")
```
---
```output
Binder Error: This function needs an ENUM as an argument
```

### of two types

```x
(sql "CREATE TYPE mood49 AS ENUM ('sad', 'ok', 'happy'); SELECT enum_range_boundary('ok'::mood49, 'a'::ENUM('a'))")
```
---
```output
Binder Error: The parameters need to link to ONLY one enum OR be NULL
```

### one with no values

```x
(sql "CREATE TYPE none50 AS ENUM (); SELECT enum_range(NULL::none50) AS a, enum_first(NULL::none50) AS b")
```
---
```output
┌───────────┬─────────┐
│     a     │    b    │
│ varchar[] │ varchar │
├───────────┼─────────┤
│ []        │ NULL    │
└───────────┴─────────┘
```

## in a file

### a Parquet file has its text

```x
(sql-files "CREATE TYPE mood51 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p51 (n VARCHAR, m mood51); INSERT INTO p51 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); COPY (SELECT m, [m] AS l, {'k': m} AS s FROM p51 ORDER BY n) TO '{S}70-a.parquet'; FROM '{S}70-a.parquet'")
```
---
```output
┌─────────┬───────────┬───────────────────┐
│    m    │     l     │         s         │
│ varchar │ varchar[] │ struct(k varchar) │
├─────────┼───────────┼───────────────────┤
│ happy   │ [happy]   │ {'k': happy}      │
│ sad     │ [sad]     │ {'k': sad}        │
│ NULL    │ [NULL]    │ {'k': NULL}       │
│ ok      │ [ok]      │ {'k': ok}         │
└─────────┴───────────┴───────────────────┘
```

### a JSON file has its text

```x
(sql-files "CREATE TYPE mood52 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p52 (n VARCHAR, m mood52); INSERT INTO p52 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); COPY (SELECT m, [m] AS l, {'k': m} AS s FROM p52 ORDER BY n) TO '{S}70-b.json'; FROM '{S}70-b.json'")
```
---
```output
┌─────────┬───────────┬───────────────────┐
│    m    │     l     │         s         │
│ varchar │ varchar[] │ struct(k varchar) │
├─────────┼───────────┼───────────────────┤
│ happy   │ [happy]   │ {'k': happy}      │
│ sad     │ [sad]     │ {'k': sad}        │
│ NULL    │ [NULL]    │ {'k': NULL}       │
│ ok      │ [ok]      │ {'k': ok}         │
└─────────┴───────────┴───────────────────┘
```

### a CSV file read as one

```x
(sql-files "CREATE TYPE mood53 AS ENUM ('sad', 'ok', 'happy'); CREATE TABLE p53 (n VARCHAR, m mood53); INSERT INTO p53 VALUES ('a', 'happy'), ('b', 'sad'), ('c', NULL), ('d', 'ok'); COPY p53 TO '{S}70-c.csv'; SELECT * FROM read_csv('{S}70-c.csv', types = {'m': 'mood53'}) ORDER BY m")
```
---
```output
┌─────────┬────────────────────────────┐
│    n    │             m              │
│ varchar │ enum('sad', 'ok', 'happy') │
├─────────┼────────────────────────────┤
│ b       │ sad                        │
│ d       │ ok                         │
│ a       │ happy                      │
│ c       │ NULL                       │
└─────────┴────────────────────────────┘
```
