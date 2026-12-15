# Parquet files as tables
# @weight 3

A Parquet file's name in a `FROM`, and `read_parquet`, read it as a table
(`lib/sql/parquet.x`): its footer, its pages plain or by a dictionary, as
they are or in Snappy, gzip or Zstandard, and its columns in the types the
file says,
lists and structs among them.
`sql-files` is the harness's: a case's statements with `{F}` in them as
the bundle's `tests/fixtures/`.  The files were written by DuckDB, with
`tests/fixtures/make-parquet.sh`, but for `delta-byte-array.parquet`, an
encoding DuckDB reads and does not write, which
`tests/fixtures/make-delta-byte-array.py` writes.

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

### Snappy pages hold the same

```x
(sql-files "SELECT i, name, day, price FROM '{F}types-snappy.parquet' WHERE i IS NOT NULL ORDER BY i DESC")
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

### Zstandard pages hold the same

```x
(sql-files "SELECT i, name, day, price FROM '{F}types-zstd.parquet' WHERE i IS NOT NULL ORDER BY i DESC")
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

## parquet encodings

Pages of the second kind, as DuckDB writes them with `PARQUET_VERSION V2`.

### whole numbers written as their differences, some wider than a machine's

```x
(sql-files "SELECT n, big, edge, down, m FROM '{F}v2.parquet' WHERE n < 4 OR n > 296 ORDER BY n")
```
---
```output
┌───────┬───────────┬──────────────────────┬───────┬───────┐
│   n   │    big    │         edge         │ down  │   m   │
│ int32 │   int64   │        int64         │ int32 │ int64 │
├───────┼───────────┼──────────────────────┼───────┼───────┤
│     0 │         0 │ -4611686018427387904 │   100 │  NULL │
│     1 │   1000003 │  2252688008889208728 │    93 │   -99 │
│     2 │   2000006 │ -3581292336468598487 │    86 │   -98 │
│     3 │   3000009 │   545784124188128413 │    79 │   -97 │
│   297 │ 297000891 │  1145095716193948932 │ -1979 │  NULL │
│   298 │ 298000894 │  2467412672657972445 │ -1986 │   198 │
│   299 │ 299000897 │ -4519151913590798189 │ -1993 │   199 │
└───────┴───────────┴──────────────────────┴───────┴───────┘
```

### every difference is read

```x
(sql-files "SELECT count(*), sum(n), sum(big), sum(edge), sum(down), count(m), sum(m) FROM '{F}v2.parquet'")
```
---
```output
┌──────────────┬────────┬─────────────┬──────────────────────┬───────────┬──────────┬────────┐
│ count_star() │ sum(n) │  sum(big)   │      sum(edge)       │ sum(down) │ count(m) │ sum(m) │
│    int64     │ int128 │   int128    │        int128        │  int128   │  int64   │ int128 │
├──────────────┼────────┼─────────────┼──────────────────────┼───────────┼──────────┼────────┤
│          300 │  44850 │ 44850134550 │ 23021717920255072013 │   -283950 │      272 │  13492 │
└──────────────┴────────┴─────────────┴──────────────────────┴───────────┴──────────┴────────┘
```

### texts written as their lengths and their bytes

```x
(sql-files "SELECT uniq FROM '{F}v2.parquet' WHERE n IN (0, 9, 10, 299) ORDER BY n")
```
---
```output
┌─────────┐
│  uniq   │
│ varchar │
├─────────┤
│ k0      │
│ k9      │
│ k10     │
│ k299    │
└─────────┘
```

### floats with their bytes split into streams, a NULL among them

```x
(sql-files "SELECT n, f, g FROM '{F}v2.parquet' WHERE n < 3 OR n = 9 OR n = 299 ORDER BY n")
```
---
```output
┌───────┬────────┬───────┐
│   n   │   f    │   g   │
│ int32 │ double │ float │
├───────┼────────┼───────┤
│     0 │   NULL │   0.0 │
│     1 │  0.125 │  0.25 │
│     2 │   0.25 │   0.5 │
│     9 │   NULL │  2.25 │
│   299 │ 37.375 │ 74.75 │
└───────┴────────┴───────┘
```

### every float is read

```x
(sql-files "SELECT count(f), sum(f), sum(g) FROM '{F}v2.parquet'")
```
---
```output
┌──────────┬──────────┬─────────┐
│ count(f) │  sum(f)  │ sum(g)  │
│  int64   │  double  │ double  │
├──────────┼──────────┼─────────┤
│      266 │ 4975.125 │ 11212.5 │
└──────────┴──────────┴─────────┘
```

### Snappy pages long enough to copy what they hold are read whole

```x
(sql-files "SELECT count(*), sum(big), sum(edge), sum(down), sum(m), sum(f), sum(g), max(uniq) FROM '{F}snappy.parquet'")
```
---
```output
┌──────────────┬─────────────┬──────────────────────┬───────────┬────────┬──────────┬─────────┬───────────┐
│ count_star() │  sum(big)   │      sum(edge)       │ sum(down) │ sum(m) │  sum(f)  │ sum(g)  │ max(uniq) │
│    int64     │   int128    │        int128        │  int128   │ int128 │  double  │ double  │  varchar  │
├──────────────┼─────────────┼──────────────────────┼───────────┼────────┼──────────┼─────────┼───────────┤
│          300 │ 44850134550 │ 23021717920255072013 │   -283950 │  13492 │ 4975.125 │ 11212.5 │ k99       │
└──────────────┴─────────────┴──────────────────────┴───────────┴────────┴──────────┴─────────┴───────────┘
```

### pages of the second kind in Snappy

```x
(sql-files "SELECT count(*), sum(big), sum(edge), sum(down), sum(m), sum(f), sum(g), max(uniq) FROM '{F}v2-snappy.parquet'")
```
---
```output
┌──────────────┬─────────────┬──────────────────────┬───────────┬────────┬──────────┬─────────┬───────────┐
│ count_star() │  sum(big)   │      sum(edge)       │ sum(down) │ sum(m) │  sum(f)  │ sum(g)  │ max(uniq) │
│    int64     │   int128    │        int128        │  int128   │ int128 │  double  │ double  │  varchar  │
├──────────────┼─────────────┼──────────────────────┼───────────┼────────┼──────────┼─────────┼───────────┤
│          300 │ 44850134550 │ 23021717920255072013 │   -283950 │  13492 │ 4975.125 │ 11212.5 │ k99       │
└──────────────┴─────────────┴──────────────────────┴───────────┴────────┴──────────┴─────────┴───────────┘
```

### texts written by the start each shares with the one before

The `url` column is two pages, the second starting again from no text
before it; `tag` has NULLs, the empty text, and texts that share nothing.

```x
(sql-files "SELECT n, url, tag FROM '{F}delta-byte-array.parquet' WHERE n IN (0, 1, 3, 25, 149, 150, 151, 299) ORDER BY n")
```
---
```output
┌───────┬─────────────────────────────────┬─────────┐
│   n   │               url               │   tag   │
│ int32 │             varchar             │ varchar │
├───────┼─────────────────────────────────┼─────────┤
│     0 │ https://example.org/items/00000 │ NULL    │
│     1 │ https://example.org/items/00001 │ tag-0   │
│     3 │ https://example.org/items/00003 │ other-3 │
│    25 │ https://example.org/items/00025 │         │
│   149 │ https://example.org/items/00149 │ tag-14  │
│   150 │ https://example.org/items/00150 │         │
│   151 │ https://example.org/items/00151 │ tag-15  │
│   299 │ https://example.org/items/00299 │ tag-29  │
└───────┴─────────────────────────────────┴─────────┘
```

### every text written by its shared start is read

```x
(sql-files "SELECT count(*), count(tag), count(DISTINCT url), sum(length(url)), sum(length(tag)), max(tag) FROM '{F}delta-byte-array.parquet'")
```
---
```output
┌──────────────┬────────────┬─────────────────────┬──────────────────┬──────────────────┬──────────┐
│ count_star() │ count(tag) │ count(DISTINCT url) │ sum(length(url)) │ sum(length(tag)) │ max(tag) │
│    int64     │   int64    │        int64        │      int128      │      int128      │ varchar  │
├──────────────┼────────────┼─────────────────────┼──────────────────┼──────────────────┼──────────┤
│          300 │        257 │                 300 │             9300 │             1477 │ tag-9    │
└──────────────┴────────────┴─────────────────────┴──────────────────┴──────────────────┴──────────┘
```

## parquet nested

Columns inside lists and structs, as DuckDB writes its `LIST` and `STRUCT`.

### lists, structs and the two inside each other are values of their types

NULL and empty at each depth: a list that is NULL, one that is empty, one that holds a NULL;
a struct that is NULL and one whose field is.

```x
(sql-files "FROM '{F}nested.parquet'")
```
---
```output
┌───────┬───────────┬──────────────────────────────┬────────────────────────────┬─────────────────────────────────────────────┬──────────────────────────────────────────────────┐
│   i   │     l     │              s               │             ll             │                     ls                      │                        ss                        │
│ int32 │  int32[]  │ struct(a integer, b varchar) │        varchar[][]         │    struct(k integer, v decimal(2,1)[])[]    │ struct(mid struct(deep integer), tags varchar[]) │
├───────┼───────────┼──────────────────────────────┼────────────────────────────┼─────────────────────────────────────────────┼──────────────────────────────────────────────────┤
│     1 │ [1, 2, 3] │ {'a': 1, 'b': x}             │ [[p], [], NULL, [q, NULL]] │ [{'k': 1, 'v': [1.5]}]                      │ {'mid': {'deep': 7}, 'tags': [m, n]}             │
│     2 │ []        │ {'a': NULL, 'b': y}          │ []                         │ []                                          │ {'mid': NULL, 'tags': []}                        │
│     3 │ NULL      │ NULL                         │ NULL                       │ NULL                                        │ NULL                                             │
│     4 │ [NULL, 5] │ {'a': 4, 'b': NULL}          │ [NULL]                     │ [{'k': NULL, 'v': NULL}, {'k': 2, 'v': []}] │ {'mid': {'deep': NULL}, 'tags': NULL}            │
└───────┴───────────┴──────────────────────────────┴────────────────────────────┴─────────────────────────────────────────────┴──────────────────────────────────────────────────┘
```

### their elements and fields are reached, the pages of the second kind

```x
(sql-files "SELECT i, l[2], s.b, len(ll), ll[4][1], ls[2].k, ls[1].v, ss.mid.deep, ss.tags FROM '{F}nested-v2.parquet' ORDER BY i")
```
---
```output
┌───────┬───────┬─────────┬─────────┬──────────┬───────────┬────────────────┬───────┬───────────┐
│   i   │ l[2]  │    b    │ len(ll) │ ll[4][1] │ (ls[2]).k │   (ls[1]).v    │ deep  │   tags    │
│ int32 │ int32 │ varchar │  int64  │ varchar  │   int32   │ decimal(2,1)[] │ int32 │ varchar[] │
├───────┼───────┼─────────┼─────────┼──────────┼───────────┼────────────────┼───────┼───────────┤
│     1 │     2 │ x       │       4 │ q        │      NULL │ [1.5]          │     7 │ [m, n]    │
│     2 │  NULL │ y       │       0 │ NULL     │      NULL │ NULL           │  NULL │ []        │
│     3 │  NULL │ NULL    │    NULL │ NULL     │      NULL │ NULL           │  NULL │ NULL      │
│     4 │     5 │ NULL    │       1 │ NULL     │         2 │ NULL           │  NULL │ NULL      │
└───────┴───────┴─────────┴─────────┴──────────┴───────────┴────────────────┴───────┴───────────┘
```

### lists of differing lengths over many rows

```x
(sql-files "SELECT n, l, p FROM '{F}nested-many.parquet' WHERE n IN (0, 1, 5, 13, 59) ORDER BY n")
```
---
```output
┌───────┬───────────────────────────┬─────────────────────────────────┐
│   n   │             l             │                p                │
│ int32 │          int32[]          │ struct(w varchar, z bigint[])[] │
├───────┼───────────────────────────┼─────────────────────────────────┤
│     0 │ NULL                      │ [{'w': w0, 'z': NULL}]          │
│     1 │ [10]                      │ [{'w': w1, 'z': [1, 1]}]        │
│     5 │ [50, 51, 52, 53, 54]      │ [{'w': w5, 'z': [2, 0]}]        │
│    13 │ NULL                      │ [{'w': w13, 'z': [1, 3]}]       │
│    59 │ [590, 591, 592, 593, 594] │ [{'w': w59, 'z': [2, 4]}]       │
└───────┴───────────────────────────┴─────────────────────────────────┘
```

### every element of them is read

```x
(sql-files "SELECT count(l), sum(len(l)), sum(list_sum(l)), count(p[1].z), sum(list_sum(p[1].z)), max(p[1].w) FROM '{F}nested-many.parquet'")
```
---
```output
┌──────────┬─────────────┬──────────────────┬─────────────────┬─────────────────────────┬───────────────┐
│ count(l) │ sum(len(l)) │ sum(list_sum(l)) │ count((p[1]).z) │ sum(list_sum((p[1]).z)) │ max((p[1]).w) │
│  int64   │   int128    │      int128      │      int64      │         int128          │    varchar    │
├──────────┼─────────────┼──────────────────┼─────────────────┼─────────────────────────┼───────────────┤
│       55 │         140 │            42290 │              45 │                     135 │ w9            │
└──────────┴─────────────┴──────────────────┴─────────────────┴─────────────────────────┴───────────────┘
```

## parquet refused

These are x-sql's own: DuckDB reads each.

### a file in LZ4 is refused by the compression's name

```x
(sql-files "FROM '{F}types-lz4.parquet'")
```
---
```output
Not implemented Error: a Parquet file compressed with LZ4_RAW
```

### a map is refused by name

```x
(sql-files "FROM '{F}map.parquet'")
```
---
```output
Not implemented Error: a Parquet column of maps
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
