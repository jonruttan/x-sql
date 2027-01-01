# Tables written as Parquet files

`COPY ... TO` a file whose name ends `.parquet`, or with `FORMAT parquet`,
writes one (`lib/sql/parquet.x`), its columns in the types DuckDB writes
them in.  Each case writes a file and reads it back.  `sql-files` is the
harness's: a case's statements with `{S}` in them as a directory git does
not keep.

Expected output is DuckDB 2.0.1's own for the same statements, taken from
`duckdb -no-agent -c`, unless a case says otherwise.

## parquet writing: types

### a statement's rows are written in the types they have, a NULL among them

```x
(sql-files "COPY (SELECT * FROM (VALUES (1, 10000000000, 1.5::DOUBLE, 'ann', true, DATE '2024-01-02', 12.34::DECIMAL(10,2)), (NULL, NULL, NULL, NULL, NULL, NULL, NULL), (-3, -7, -0.125::DOUBLE, '', false, DATE '1969-12-31', -0.05::DECIMAL(10,2))) AS v(i, b, d, name, ok, day, price)) TO '{S}65-a.parquet'; FROM '{S}65-a.parquet'")
```
---
```output
┌───────┬─────────────┬────────┬─────────┬─────────┬────────────┬───────────────┐
│   i   │      b      │   d    │  name   │   ok    │    day     │     price     │
│ int32 │    int64    │ double │ varchar │ boolean │    date    │ decimal(10,2) │
├───────┼─────────────┼────────┼─────────┼─────────┼────────────┼───────────────┤
│     1 │ 10000000000 │    1.5 │ ann     │ true    │ 2024-01-02 │         12.34 │
│  NULL │        NULL │   NULL │ NULL    │ NULL    │ NULL       │          NULL │
│    -3 │          -7 │ -0.125 │         │ false   │ 1969-12-31 │         -0.05 │
└───────┴─────────────┴────────┴─────────┴─────────┴────────────┴───────────────┘
```

### whole numbers at the ends of their types

```x
(sql-files "COPY (SELECT * FROM (VALUES (127::TINYINT, (-32768)::SMALLINT, (-2147483648)::INTEGER, 9223372036854775807::BIGINT, 255::UTINYINT, 65535::USMALLINT, 4294967295::UINTEGER, 18446744073709551615::UBIGINT), ((-128)::TINYINT, 32767::SMALLINT, 2147483647::INTEGER, (-9223372036854775807)::BIGINT, 0::UTINYINT, 0::USMALLINT, 0::UINTEGER, 0::UBIGINT)) AS v(a, b, c, d, e, f, g, h)) TO '{S}65-b.parquet'; FROM '{S}65-b.parquet'")
```
---
```output
┌──────┬────────┬─────────────┬──────────────────────┬───────┬────────┬────────────┬──────────────────────┐
│  a   │   b    │      c      │          d           │   e   │   f    │     g      │          h           │
│ int8 │ int16  │    int32    │        int64         │ uint8 │ uint16 │   uint32   │        uint64        │
├──────┼────────┼─────────────┼──────────────────────┼───────┼────────┼────────────┼──────────────────────┤
│  127 │ -32768 │ -2147483648 │  9223372036854775807 │   255 │  65535 │ 4294967295 │ 18446744073709551615 │
│ -128 │  32767 │  2147483647 │ -9223372036854775807 │     0 │      0 │          0 │                    0 │
└──────┴────────┴─────────────┴──────────────────────┴───────┴────────┴────────────┴──────────────────────┘
```

### a HUGEINT is written as a DOUBLE, as DuckDB writes one

```x
(sql-files "COPY (SELECT 5::HUGEINT AS a, 7::UHUGEINT AS b) TO '{S}65-c.parquet'; FROM '{S}65-c.parquet'")
```
---
```output
┌────────┬────────┐
│   a    │   b    │
│ double │ double │
├────────┼────────┤
│    5.0 │    7.0 │
└────────┴────────┘
```

### floats: the greatest, the least, an infinity and no number

```x
(sql-files "COPY (SELECT * FROM (VALUES (1e308::DOUBLE, 1.1::FLOAT), (5e-324::DOUBLE, 1e-45::FLOAT), ('inf'::DOUBLE, '-inf'::FLOAT), ('nan'::DOUBLE, 'nan'::FLOAT), (0.0::DOUBLE, -3.4e38::FLOAT)) AS v(d, f)) TO '{S}65-d.parquet'; FROM '{S}65-d.parquet'")
```
---
```output
┌────────┬──────────┐
│   d    │    f     │
│ double │  float   │
├────────┼──────────┤
│ 1e+308 │      1.1 │
│ 5e-324 │    1e-45 │
│    inf │     -inf │
│    nan │      nan │
│    0.0 │ -3.4e+38 │
└────────┴──────────┘
```

### a DECIMAL of each width it is written in

```x
(sql-files "COPY (SELECT * FROM (VALUES (-12.34::DECIMAL(4,2), 1234567890.123::DECIMAL(18,3), -12345678901234567890.12::DECIMAL(30,2)), (NULL, -0.001::DECIMAL(18,3), 0.01::DECIMAL(30,2))) AS v(a, b, c)) TO '{S}65-e.parquet'; FROM '{S}65-e.parquet'")
```
---
```output
┌──────────────┬────────────────┬──────────────────────────┐
│      a       │       b        │            c             │
│ decimal(4,2) │ decimal(18,3)  │      decimal(30,2)       │
├──────────────┼────────────────┼──────────────────────────┤
│       -12.34 │ 1234567890.123 │ -12345678901234567890.12 │
│         NULL │         -0.001 │                     0.01 │
└──────────────┴────────────────┴──────────────────────────┘
```

### moments, an interval to a thousandth of a second, and a BLOB

```x
(sql-files "COPY (SELECT TIME '01:02:03.123456' AS t, TIMESTAMP '1969-12-31 23:59:59.5' AS s, INTERVAL '1 month 2 days 3 seconds' AS i, TIMESTAMP '2024-01-01 00:00:03.123456' - TIMESTAMP '2024-01-01 00:00:00' AS j, '\\x00\\xFFab'::BLOB AS raw) TO '{S}65-f.parquet'; FROM '{S}65-f.parquet'")
```
---
```output
┌─────────────────┬───────────────────────┬─────────────────────────┬──────────────┬────────────┐
│        t        │           s           │            i            │      j       │    raw     │
│      time       │       timestamp       │        interval         │   interval   │    blob    │
├─────────────────┼───────────────────────┼─────────────────────────┼──────────────┼────────────┤
│ 01:02:03.123456 │ 1969-12-31 23:59:59.5 │ 1 month 2 days 00:00:03 │ 00:00:03.123 │ \x00\xFFab │
└─────────────────┴───────────────────────┴─────────────────────────┴──────────────┴────────────┘
```

### a moment with a time zone is the same moment

```x
(sql-files "COPY (SELECT TIMESTAMPTZ '2024-01-02 03:04:05+00' AS z) TO '{S}65-g.parquet'; SELECT typeof(z) AS t, z = TIMESTAMPTZ '2024-01-02 03:04:05+00' AS same FROM '{S}65-g.parquet'")
```
---
```output
┌──────────────────────────┬─────────┐
│            t             │  same   │
│         varchar          │ boolean │
├──────────────────────────┼─────────┤
│ TIMESTAMP WITH TIME ZONE │ true    │
└──────────────────────────┴─────────┘
```

### a column with no type but NULL's

```x
(sql-files "COPY (SELECT NULL AS a, 1 AS b) TO '{S}65-h.parquet'; FROM '{S}65-h.parquet'")
```
---
```output
┌────────┬───────┐
│   a    │   b   │
│ "null" │ int32 │
├────────┼───────┤
│ NULL   │     1 │
└────────┴───────┘
```

## parquet writing: lists and structs

### lists and structs inside each other, an empty one and a NULL told apart

```x
(sql-files "COPY (SELECT [1, NULL, 3] AS l, {'a': 1, 'b': [{'c': 'x'}, NULL, {'c': NULL}]} AS s, [[1], [], NULL, [2, 3]] AS n UNION ALL SELECT [], {'a': NULL, 'b': []}, [] UNION ALL SELECT NULL, NULL, NULL) TO '{S}65-i.parquet'; FROM '{S}65-i.parquet'")
```
---
```output
┌──────────────┬──────────────────────────────────────────────┬─────────────────────────┐
│      l       │                      s                       │            n            │
│   int32[]    │   struct(a integer, b struct(c varchar)[])   │        int32[][]        │
├──────────────┼──────────────────────────────────────────────┼─────────────────────────┤
│ [1, NULL, 3] │ {'a': 1, 'b': [{'c': x}, NULL, {'c': NULL}]} │ [[1], [], NULL, [2, 3]] │
│ []           │ {'a': NULL, 'b': []}                         │ []                      │
│ NULL         │ NULL                                         │ NULL                    │
└──────────────┴──────────────────────────────────────────────┴─────────────────────────┘
```

### a tuple's fields are named by their places

```x
(sql-files "COPY (SELECT row(1, 'x') AS r) TO '{S}65-j.parquet'; FROM '{S}65-j.parquet'")
```
---
```output
┌────────────────────────────────────────────┐
│                     r                      │
│ struct(element1 integer, element2 varchar) │
├────────────────────────────────────────────┤
│ {'element1': 1, 'element2': x}             │
└────────────────────────────────────────────┘
```

## parquet writing: names and rows

### a name written twice, in either case, has a number after it

```x
(sql-files "COPY (SELECT 1 AS a, 2 AS a, 3 AS a_1, 4 AS \"A\") TO '{S}65-k.parquet'; FROM '{S}65-k.parquet'")
```
---
```output
┌───────┬───────┬───────┬───────┐
│   a   │  a_1  │ a_1_1 │  A_2  │
│ int32 │ int32 │ int32 │ int32 │
├───────┼───────┼───────┼───────┤
│     1 │     2 │     3 │     4 │
└───────┴───────┴───────┴───────┘
```

### no rows keep their columns and their types

```x
(sql-files "COPY (SELECT 1 AS a, 'x' AS b, [1] AS c WHERE false) TO '{S}65-l.parquet'; FROM '{S}65-l.parquet'")
```
---
```output
┌───────┬─────────┬─────────┐
│   a   │    b    │    c    │
│ int32 │ varchar │ int32[] │
└───────┴─────────┴─────────┘
           0 rows          
```

### a table, and a thousand of its rows

```x
(sql-files "CREATE OR REPLACE TABLE many AS SELECT n, CASE WHEN n % 3 = 0 THEN NULL ELSE 'name ' || n END AS name, n % 2 = 0 AS even FROM (SELECT unnest(range(1000)) AS n); COPY many TO '{S}65-m.parquet'; SELECT count(*), sum(n), count(name), max(name), count(CASE WHEN even THEN 1 END) AS evens FROM '{S}65-m.parquet'")
```
---
```output
┌──────────────┬────────┬───────────────┬─────────────┬───────┐
│ count_star() │ sum(n) │ count("name") │ max("name") │ evens │
│    int64     │ int128 │     int64     │   varchar   │ int64 │
├──────────────┼────────┼───────────────┼─────────────┼───────┤
│         1000 │ 499500 │           666 │ name 998    │   500 │
└──────────────┴────────┴───────────────┴─────────────┴───────┘
```

## parquet writing: options

### FORMAT parquet, whatever the name ends in

```x
(sql-files "COPY (SELECT 1 AS a) TO '{S}65-n.out' (FORMAT parquet); FROM read_parquet('{S}65-n.out')")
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

### COMPRESSION, or CODEC, says how the pages are compressed

```x
(sql-files "COPY (SELECT 'aaaaaaaaaaaaaaaaaaaaaaaa' AS a, 1 AS b) TO '{S}65-o.parquet' (COMPRESSION gzip); COPY (SELECT 'aaaaaaaaaaaaaaaaaaaaaaaa' AS a, 2 AS b) TO '{S}65-p.parquet' (FORMAT parquet, CODEC 'uncompressed'); FROM '{S}65-o.parquet' UNION ALL FROM '{S}65-p.parquet'")
```
---
```output
┌──────────────────────────┬───────┐
│            a             │   b   │
│         varchar          │ int32 │
├──────────────────────────┼───────┤
│ aaaaaaaaaaaaaaaaaaaaaaaa │     1 │
│ aaaaaaaaaaaaaaaaaaaaaaaa │     2 │
└──────────────────────────┴───────┘
```

### a compression there is not

```x
(sql-files "COPY (SELECT 1 AS a) TO '{S}65-q.parquet' (COMPRESSION squash)")
```
---
```output
Binder Error: Expected "compression" argument to be any of [uncompressed, brotli, gzip, snappy, lz4, lz4_raw or zstd]
```

### a CSV's options are not a Parquet file's

```x
(sql-files "COPY (SELECT 1 AS a) TO '{S}65-q.parquet' (HEADER true)")
```
---
```output
Not implemented Error: Unrecognized option "header" for parquet
```

### a negative interval is refused

```x
(sql-files "COPY (SELECT INTERVAL '-1 day' AS i) TO '{S}65-q.parquet'")
```
---
```output
IO Error: Parquet files do not support negative intervals
```

### a compression DuckDB writes and this does not is refused by name

DuckDB writes one; the platform has no such encoder.

```x
(sql-files "COPY (SELECT 1 AS a) TO '{S}65-q.parquet' (COMPRESSION zstd)")
```
---
```output
Not implemented Error: writing a Parquet file compressed with zstd
```

### COMPRESSION of a CSV is refused

DuckDB compresses the CSV.

```x
(sql-files "COPY (SELECT 1 AS a) TO '{S}65-q.csv' (COMPRESSION gzip)")
```
---
```output
Not implemented Error: the COPY option COMPRESSION of a file that is not Parquet
```
