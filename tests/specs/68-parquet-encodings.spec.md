# Parquet files: how values are written
# @weight 3

The encodings a page's values may have, and Snappy pages long enough to
copy what they hold.  `56-parquet` holds the types, the pages, the nested
columns and what is refused; the two are apart so that each ends well
inside the time a spec file is given.

Expected output is DuckDB 2.0.1's own, as in `56-parquet`.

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
