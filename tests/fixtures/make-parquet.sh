#!/bin/sh
# # x-sql -- SQL on x-lang
#
# ## tests/fixtures/make-parquet.sh -- the Parquet files the specs read
#
# @description Writes the Parquet files under tests/fixtures with the
#   duckdb tool.  The files are kept in the repository; this is how they
#   were made, and how to make them again when a case needs more in them.
# @author [Jon Ruttan](jonruttan@gmail.com)
# @copyright 2026 Jon Ruttan
# @license MIT No Attribution (MIT-0)
#
# Usage: sh tests/fixtures/make-parquet.sh
#
# What is in them, and why:
#   types.parquet         a column of every type read, a row of NULLs,
#                         pages as they are
#   types-gzip.parquet    the same table, its pages in gzip
#   types-snappy.parquet  the same table, its pages in Snappy
#   types-zstd.parquet    the same table, its pages in Zstandard
#   types-lz4.parquet     the same table in LZ4, which is refused by name
#   many.parquet          a dictionary page and the numbers of its values,
#                         a column that holds no NULL, a FLOAT
#   groups.parquet        three row groups
#   v2.parquet            pages of the second kind: whole numbers as their
#                         differences, some too wide for a machine number,
#                         texts as their lengths, floats split into streams
#   snappy.parquet        v2.parquet's table in pages of the first kind, in
#                         Snappy, long enough for copies of what is written
#   v2-snappy.parquet     v2.parquet's table, its pages in Snappy
#   nested.parquet        lists, structs, lists of lists and of structs, a
#                         struct of a struct and a list, NULL and empty at
#                         each depth
#   nested-v2.parquet     the same in pages of the second kind
#   nested-many.parquet   60 rows of lists of differing lengths, in pages of
#                         the second kind
#   map.parquet           a MAP, which is refused by name

set -eu
cd "$(dirname "$0")"
rm -f types.parquet types-gzip.parquet types-snappy.parquet types-zstd.parquet types-lz4.parquet many.parquet groups.parquet v2.parquet \
  snappy.parquet v2-snappy.parquet nested.parquet nested-v2.parquet nested-many.parquet map.parquet

duckdb -no-agent <<'SQL'
CREATE TABLE t AS SELECT * FROM (VALUES
 (1, 10::BIGINT, 3::SMALLINT, 1::TINYINT, 1.5::DOUBLE, 2.25::REAL, true, 'ann', DATE '2024-01-02', TIMESTAMP '2024-01-02 03:04:05.123456', 12.34::DECIMAL(10,2), '\x00\x01'::BLOB),
 (2, -20, -4, -2, -0.125, 0.5, false, 'bob', DATE '1969-12-31', TIMESTAMP '1970-01-01 00:00:00', -0.05, 'ab'::BLOB),
 (NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
 (4, 9223372036854775807, 32767, 127, 1e300, -1e10, true, 'ann', DATE '2000-02-29', TIMESTAMP '2099-12-31 23:59:59', 99999999.99, ''::BLOB)
) v(i, b, s, ti, d, r, ok, name, day, stamp, price, raw);
COPY t TO 'types.parquet' (FORMAT parquet, COMPRESSION uncompressed);
COPY t TO 'types-gzip.parquet' (FORMAT parquet, COMPRESSION gzip);
COPY t TO 'types-snappy.parquet' (FORMAT parquet, COMPRESSION snappy);
COPY t TO 'types-zstd.parquet' (FORMAT parquet, COMPRESSION zstd);
COPY t TO 'types-lz4.parquet' (FORMAT parquet, COMPRESSION lz4_raw);

CREATE TABLE m (n INTEGER NOT NULL, colour VARCHAR NOT NULL, w FLOAT, flag BOOLEAN NOT NULL);
INSERT INTO m SELECT x, ['red','green','blue'][1 + x % 3], CASE WHEN x % 5 = 0 THEN NULL ELSE (x / 4)::FLOAT END, x % 2 = 0 FROM range(0, 40) r(x);
COPY m TO 'many.parquet' (FORMAT parquet, COMPRESSION uncompressed);

COPY (SELECT x::INTEGER AS n, (x % 7)::SMALLINT AS k FROM range(0, 4100) r(x))
  TO 'groups.parquet' (FORMAT parquet, COMPRESSION gzip, ROW_GROUP_SIZE 2048);

CREATE TABLE v AS SELECT x::INTEGER AS n, (x * 1000003)::BIGINT AS big,
                   ((hash(x) // 2)::BIGINT - 4611686018427387904) * (CASE WHEN x % 2 = 0 THEN 1 ELSE -1 END) AS edge,
                   (100 - x * 7)::INTEGER AS down,
                   'k' || x AS uniq,
                   CASE WHEN x % 9 = 0 THEN NULL ELSE (x / 8)::DOUBLE END AS f,
                   (x / 4)::FLOAT AS g,
                   CASE WHEN x % 11 = 0 THEN NULL ELSE x - 100 END AS m
            FROM range(0, 300) r(x);
COPY v TO 'v2.parquet' (FORMAT parquet, COMPRESSION uncompressed, PARQUET_VERSION V2);
COPY v TO 'snappy.parquet' (FORMAT parquet, COMPRESSION snappy);
COPY v TO 'v2-snappy.parquet' (FORMAT parquet, COMPRESSION snappy, PARQUET_VERSION V2);
CREATE TABLE nest AS SELECT * FROM (VALUES
 (1, [1, 2, 3], {'a': 1, 'b': 'x'}, [['p'], [], NULL, ['q', NULL]], [{'k': 1, 'v': [1.5]}], {'mid': {'deep': 7}, 'tags': ['m', 'n']}),
 (2, [], {'a': NULL, 'b': 'y'}, [], [], {'mid': NULL, 'tags': []}),
 (3, NULL, NULL, NULL, NULL, NULL),
 (4, [NULL, 5], {'a': 4, 'b': NULL}, [NULL], [{'k': NULL, 'v': NULL}, {'k': 2, 'v': []}], {'mid': {'deep': NULL}, 'tags': NULL})
) v(i, l, s, ll, ls, ss);
COPY nest TO 'nested.parquet' (FORMAT parquet, COMPRESSION uncompressed);
COPY nest TO 'nested-v2.parquet' (FORMAT parquet, COMPRESSION uncompressed, PARQUET_VERSION V2);
COPY (SELECT x::INTEGER AS n,
             CASE WHEN x % 13 = 0 THEN NULL ELSE list_transform(range(x % 6), lambda y: (x * 10 + y)::INTEGER) END AS l,
             [{'w': 'w' || x, 'z': CASE WHEN x % 4 = 0 THEN NULL ELSE [x % 3, x % 5] END}] AS p
      FROM range(0, 60) r(x))
  TO 'nested-many.parquet' (FORMAT parquet, COMPRESSION uncompressed, PARQUET_VERSION V2);
COPY (SELECT MAP {'a': 1} AS m) TO 'map.parquet' (FORMAT parquet, COMPRESSION uncompressed);
SQL
