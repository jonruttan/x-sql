# x-sql — SQL on x-lang

<p align="center"><img src="docs/bitwise-banner.svg" alt="x-sql, with Bitwise the owl" width="100%"></p>

A database language on [x-lang](https://github.com/jonruttan/x-lang),
loaded as a lang, following [DuckDB](https://duckdb.org/)'s dialect and
its way of showing a result. The names of its functions and the order
of their arguments are DuckDB's; what `.help` says of them is written
here.

    x -l sql                                  # a prompt
    x -l sql -- -c "SELECT 1 + 2 AS three"    # run and exit
    x -l sql -- postgres://me@localhost/shop -c "SELECT version()"
    x -l sql -- mysql://me@localhost/shop -c "SELECT version()"
    x -l sql -- postgres://me@localhost/shop  # the prompt, on that server
    x -l sql -- shop.sqlite3                  # the prompt, on a SQLite file
    x -l sql -- shop.sqlite3 -c "SELECT count(*) FROM orders"
    x -l sql -f report.sql                    # a file of statements
    x -l sql -f report.sql -- postgres://me@localhost/shop
    echo "SELECT 42 AS answer;" | x -l sql    # statements piped in

    ┌───────┐
    │ three │
    │ int32 │
    ├───────┤
    │     3 │
    └───────┘

## Status

Pre-release: no release has been cut. Paired with x-lang v0.75.0
(`bundle.xon` is the checkable row).

What is built:

- **Values.** TINYINT, SMALLINT, INTEGER, BIGINT and HUGEINT, and the
  unsigned UTINYINT to UHUGEINT; an integer constant is the narrowest of
  INTEGER, BIGINT, HUGEINT and UHUGEINT that holds it; DECIMAL, exact,
  a constant with a point taking the width and scale it is written with;
  DOUBLE and the 32-bit REAL, each shown in the fewest digits that read
  back as it; VARCHAR; BOOLEAN; NULL; BLOB, bytes, written as text with
  `\xFF` for a byte that is no plain character, with `octet_length`,
  `hex`, `unhex` and `encode`.
- **Dates and times.** DATE, TIME, TIMESTAMP to the microsecond, and
  INTERVAL. A date and a count of days, a moment and
  an interval, two moments apart; a month added keeps the day or takes
  the month's last. `year month day hour minute second quarter
  week isoyear yearweek decade century millennium era millisecond
  microsecond nanosecond dayofweek isodow dayofyear julian date_part
  EXTRACT date_trunc date_diff dayname monthname last_day age
  time_bucket strftime strptime try_strptime now current_date today`. To
  and from a count since 1970: `epoch epoch_ms epoch_us epoch_ns
  to_timestamp`. Of numbers: `make_date make_time make_timestamp
  make_timestamp_ms make_timestamptz`, and an interval by `to_years`,
  `to_days`, `to_seconds` and the like.
- **Time zones.** TIMESTAMP WITH TIME ZONE, or TIMESTAMPTZ: a moment,
  shown on the session's clock with its offset. Text may end in an
  offset or a zone's name. `SET TimeZone = 'Europe/Paris'` names the
  session's zone, the system's to begin with; `AT TIME ZONE` reads a
  timestamp on a zone's clock or shows a moment on one. A day added is
  the same time on the clock the next day. `now()` is a moment. The
  zones are the system's, read from `/usr/share/zoneinfo` by the
  platform's `x/sys/zone`.
- **Lists and structs.** `[1, 2, 3]` and `{'a': 1, 'b': 'x'}`, inside one
  another to any depth, as values and as columns: `INTEGER[]`,
  `STRUCT(a INTEGER, b VARCHAR)`. `list[2]`, `list[-1]` and the runs
  `list[2:3]`, `list[:2]`, `list[4:]`, which text takes too; `struct.a`
  and `struct['a']`. Compared, sorted and grouped element by element.
  `list(x)` and `array_agg(x)` gather a group. Functions: `len
  list_contains list_position list_concat list_append list_prepend
  list_sort list_reverse_sort list_reverse flatten list_slice
  list_extract list_sum list_min list_max list_avg list_count list_first
  list_last list_any_value array_to_string range generate_series
  string_split list_distinct list_unique list_has_any list_has_all
  list_intersect list_resize list_where list_select list_grade_up
  array_pop_front array_pop_back list_product list_string_agg
  list_bool_and list_bool_or list_aggregate repeat struct_pack
  struct_extract`, and the `array_` names of the `list_` ones. `&&` is
  `list_has_any`, `@>` `list_has_all` and `<@` the same the other way
  round. `list_distinct` and `list_intersect` leave each value where it
  first stood, where DuckDB's order is its hash table's. A lambda is
  `lambda x: x + 1`, or `lambda x, i: ...` with the element's place:
  `list_transform(list, lambda)`, `list_filter(list, lambda)` and
  `list_reduce(list, lambda [, start])` take one, and it reads the row
  it is written in. `[x * 2 for x in list if x > 1]` is a list
  comprehension. `unnest(list)` in the list of a `SELECT` is a row for each element, two
  of them side by side; of a struct, a column for each field. In a
  `FROM` it is a table, read for each row of the table before it: `FROM
  t, unnest(t.tags) AS u(tag)`. `range` and `generate_series`, of whole
  numbers or of dates and timestamps an interval apart, are tables there
  too, `FROM range(10)`. In a `SELECT`'s list `unnest(x,
  recursive := true)` unnests every level, lists inside lists and
  structs inside structs, `max_depth := n` so many, and
  `keep_parent_names := true` names a field `b.c`.
  `list_zip(list, ...)` is a list of tuples, the lists' first elements
  and then their second; a tuple is a struct whose fields have no
  names, written `(1, 'a')` or `row(1, 'a')`, shown as `(1, a)`, and
  its members are read by place, `t[1]`. Not yet: the statistics
  (`list_median`, `list_stddev_samp` and the like), `list_histogram`,
  the bit aggregates, the distances between lists of numbers, maps,
  and text read as a list (`'[1, 2]'::INT[]`).
- **Operators.** `+ - *` on any numbers: integers in the wider type with
  an overflow an error, decimals exactly with DuckDB's widths and scales,
  a double when either is one, a REAL when either is one and neither a
  double. `/` answers a DOUBLE, or a REAL of REALs. `// %` on integers.
  `= == <> != < <= > >=` across the numeric types; `AND OR NOT` in three
  values; `IS [NOT] NULL`; `||`.
- **Conditions.** `CASE` in both forms, its answers going into one
  type; `[NOT] IN (...)`; `[NOT] BETWEEN`; `[NOT] LIKE` and `ILIKE` with
  `%` and `_`.
- **Functions.** Text: `lower upper length trim ltrim rtrim substring
  substr left right replace reverse repeat concat starts_with contains`,
  counting characters, not bytes. Numbers: `abs floor ceil round sqrt
  power`. Choices: `coalesce ifnull nullif greatest least typeof`.
- **Casts.** `CAST(x AS type)` and `x::type` among the numbers, text and
  booleans, rounding as DuckDB does: a double's half to the even integer,
  a decimal's away from zero.
- **Tables.** In memory, for the life of the process: `CREATE [OR
  REPLACE] TABLE [IF NOT EXISTS]`, with columns or `AS` a select
  statement; `INSERT INTO ... VALUES` or from a `SELECT`, with or without
  a column list; `UPDATE ... SET ... [WHERE]`; `DELETE FROM ... [WHERE]`;
  `DROP TABLE [IF EXISTS]`. A value is cast to its column's type as it
  goes in.
- **Types of one's own.** `CREATE [OR REPLACE] TYPE [IF NOT EXISTS] name AS`
  a type, or `ENUM ('small', 'large')`, or `ENUM (SELECT ...)`, whose
  values are a column's; `DROP TYPE [IF EXISTS]`, which is refused while a
  table or a type was made with it. Two values of an `ENUM` stand in the
  order its values were written in; beside a text, or a value of another,
  a value is its text. In a file it is its text too. `enum_range
  enum_range_boundary enum_first enum_last enum_code` say what an `ENUM`
  holds.
- **Queries.** `SELECT [DISTINCT]` with `*` and `t.*`, table aliases
  that may name the columns too (`AS s(p, q)`),
  `WHERE`, `ORDER BY` with `ASC`, `DESC` and `NULLS FIRST` or `LAST`,
  `LIMIT` and `OFFSET`; and DuckDB's order, `FROM t` alone or
  `FROM t SELECT ...`. `VALUES (1, 'a'), (2, 'b')` is a table: after
  `FROM`, in parentheses, or as a statement of its own, its columns
  `col0`, `col1` and on unless an alias names them.
- **Star lists.** After `*` or `t.*`: `EXCLUDE (column, ...)` leaves
  columns out, `REPLACE (expression AS column, ...)` puts an expression in
  a column's place, and `RENAME (column AS name, ...)` shows a column
  under another name, in that order when there is more than one.
- **Joins.** `JOIN ... ON`, `LEFT`, `RIGHT` and `FULL [OUTER] JOIN`,
  `CROSS JOIN`, and tables listed with commas; `JOIN ... USING (...)` and
  `NATURAL JOIN`, inner and left, the shared columns shown once; a table
  joined to itself under two aliases. A condition with an equality of
  the two sides in it is joined by that key, each row tried only beside
  the rows of its own; any other tries every pair.
- **Set operations.** `UNION`, `INTERSECT` and `EXCEPT`, each with or
  without `ALL`; a trailing `ORDER BY` and `LIMIT` are the whole's. A
  select statement in parentheses is a side, with an `ORDER BY` and
  `LIMIT` of its own.
- **Files.** `FROM 'people.csv'` and `FROM 'people.json'`: a CSV or JSON
  file is a table, its columns' types found from its values as DuckDB
  finds them. An array in a JSON file is a list and an object a struct,
  its fields in the order the file first has them; values that are not
  all one of those are text, where DuckDB has a JSON type. A CSV's
  separator is found, a comma, a semicolon, a tab or a bar. `read_csv`
  and `read_json`; `read_csv` takes `delim` (or `sep`), `header`,
  `skip`, `nullstr`, `names`, `columns`, `types`, `all_varchar`, and
  the marks `quote`, `escape` and `comment`, each one byte, as
  `read_csv('f.csv', delim = ';', header = false)`. A quote that is
  said, other than the double quote, is escaped by itself written twice
  unless `escape` says another byte; a line that starts with the comment
  mark is no row, and the mark later on a line ends what the line
  holds. `FROM
  'people.parquet'` and `read_parquet`: a Parquet file
  (`lib/sql/parquet.x`), its columns flat or inside lists and structs, its pages plain, dictionary encoded, as differences,
  as texts by their shared starts or as split streams, as they are or in Snappy, gzip or Zstandard, its columns in DuckDB's types for what the file says
  they are; a map, another compression and another encoding are refused
  by name. `ATTACH 'file.db' AS shop` names a SQLite database file, whose
  tables are then `shop.customers`, in `.tables` and `.schema` too, until
  `DETACH shop`; `sqlite_scan('file.db', 'table')` is one table of such
  a file with nothing attached. A session opened on a file, by `x -l sql --
  file.db` (or `sqlite://file.db`, `sqlite3://file.db`) or by `.open
  file.db` at the prompt, has it attached under its own name and reads its
  tables by their bare names too, which is how `.tables` and `.schema`
  show them; a table made in the session before the file was opened, with the same name, is read first. `INSERT` into one of the file's tables writes the file, one made `WITHOUT ROWID` too, its indexes kept and its `NOT NULL`, `UNIQUE` and `PRIMARY KEY` held as SQLite holds them, a statement whose rows break one writing none of them, `DELETE` from one takes its rows out of the file and out of its indexes, `UPDATE` of one changes its rows in the file a row at a time, as SQLite does, its indexes kept with them, and both write a table made `WITHOUT ROWID` too, as SQLite writes one, where DuckDB refuses to, `DROP TABLE` of one takes it and its indexes out of the file, and `CREATE TABLE`, with its columns or `AS` a select statement, makes the table in the file, its columns in the types DuckDB gives a SQLite table; the other statements that write to one of its tables are refused as DuckDB refuses one on a file attached read-only, and an empty file, as SQLite makes one before anything is written to it, is a database with no tables. Either way a table is read from the file's
  pages, its columns in DuckDB's types for their declared ones, a table
  made `WITHOUT ROWID` from the index its rows are in, and a view by
  running the statement the file keeps for it. `COPY table TO 'file'`, `COPY
  (SELECT ...) TO 'file'` and `COPY table FROM 'file'`, as CSV, as
  JSON, an object a line, a list written as an array and a struct as an
  object, or as Parquet, each column in the type DuckDB writes it in,
  lists and structs too; `COPY` takes `DELIMITER` (or `SEP`), `NULLSTR`,
  `QUOTE`, `ESCAPE` and, reading, `COMMENT` beside `FORMAT` and `HEADER`
  for a CSV, and `COMPRESSION` (or `CODEC`) for a Parquet file it writes:
  `snappy`, which is what it is when nothing is said, `gzip` or
  `uncompressed`.
- **Subqueries.** A select statement in parentheses for its one value,
  after `[NOT] IN`, after `[NOT] EXISTS`, and as a table of a `FROM`;
  `WITH name AS (...)`, with the columns named after the name if
  wanted. A subquery reads the row it is answered for.
- **Recursion.** `WITH RECURSIVE`: a table that is a `UNION` or `UNION
  ALL` whose second side reads the table itself, answered over the rows
  last added until none is. Nothing stops a recursion that never ends
  but the memory it is given.
- **Groups.** `count sum avg min max list first last any_value string_agg
  arg_max arg_min median quantile_cont quantile_disc mode stddev
  stddev_pop variance var_pop sem corr covar_samp covar_pop bool_and
  bool_or count_if product`, and DuckDB's other names for them, with
  `DISTINCT` inside a call, `ORDER BY` after its arguments and `FILTER
  (WHERE ...)` after it, `OVER` a window too; `GROUP BY` an expression,
  an alias, a place in the list, or `ALL`; `HAVING`. Of values that tie,
  `mode`, `arg_max` and `arg_min` take the one that comes first, where
  DuckDB may take another.
- **Windows.** `row_number`, `rank`, `dense_rank`, `percent_rank`,
  `cume_dist`, `ntile`, `lag`, `lead`, `first_value`, `last_value`,
  `nth_value` and the aggregates, each `OVER` a window with `PARTITION
  BY`, `ORDER BY` and a `ROWS`, `RANGE` or `GROUPS` frame, with
  `EXCLUDE`; a `WINDOW` clause names windows; `QUALIFY` keeps the rows
  a window says. A window is answered for each row from the rows of its
  frame, so a long partition is slow.
- **Results.** DuckDB's box, a column as wide as its widest text in
  terminal cells, headed by the alias, the column's name, or the
  expression spelled out. A result of ten rows or more has its rows
  counted under the box, and its columns when the box has room. On a
  terminal a result of more than forty rows is cut as DuckDB cuts it,
  to its first and last rows with dots between, and says how many it
  shows; `.maxrows N` says another most. To a file, a pipe or a notebook
  every row is written. On a
  terminal the box and the types are dim, the names bold, a NULL dim,
  and a value the colour the theme gives its kind in a statement: a
  number, a text, a truth.
- **The prompt.** A statement ends at a semicolon and may span lines.
  A line is coloured as it is typed, by the grammar `lib/sql/syntax.x`, in
  the colours of x-lang's theme; brackets take their depth's colour and
  the pair beside the cursor is inverse. Tab completes a keyword, a
  type, a function, a table or a column. `.help`, `.help TOPIC` and, for a function, `.help NAME`,
  `.tables`, `.schema [table]` and `.quit`. `x -l sql -f FILE` runs a
  file of statements and of these commands, here or at a server whose
  URL follows `--`; the first statement that fails ends the run with
  status 1, as DuckDB's `-f` does. Statements piped in are run the same
  way, except that the run goes on after one that fails and ends with
  status 1 then, which is also DuckDB's way.
- **Servers.** `.connect URL` at the prompt, or the URL as an operand,
  sends statements to a server and shows what it answers in the same
  box, headed by the server's own names for its types; an error, a
  notice and what a statement did are in the server's client's words.
  `.disconnect` comes back to the engine here. A password the server
  wants and was not given is asked for at the terminal, unechoed.
  ctrl-c while a statement runs asks the server, on a connection of its
  own, to stop it: the statement ends with the server's error and the
  session goes on.
  - `postgres://user:password@host:port/database`: PostgreSQL's wire
    protocol (`lib/sql/pg.x`), the simple query, with sign-in by trust, a
    password in the clear, MD5 and SCRAM-SHA-256.
  - `mysql://` and `mariadb://`: the protocol MySQL and MariaDB share
    (`lib/sql/my.x`), with sign-in by `mysql_native_password`, and by
    `caching_sha2_password` where the server has the password cached.
- **TLS.** `?sslmode=` after a URL: `disable`; `prefer`, TLS when the
  server has it; `require`, TLS or no connection; `verify-full`, that
  with the server's certificate checked for its name against Mozilla's
  roots, or, with `&sslrootcert=FILE`, against the certificates of the PEM
  file FILE: a certificate authority of one's own. Only `verify-full`
  knows who the server is, and `sslrootcert` with any other mode is
  refused. It is TLS 1.3, the
  platform's (`x/net/tls13`). Nothing said is `prefer`. Over TLS a
  MySQL server may be given the whole password, which
  `caching_sha2_password` asks for when it has not the password cached.
- **Files.** `bundle.xon` declares the grammar, so x-lang's tools colour a
  `.sql` file with it.

Anything else is refused by name (`Not implemented Error: the type UUID`) and not
answered differently.

## Planned

Nothing is planned now.

## Tests

    make test       # the spec suite
    make check      # the suite against tests/contract/known-failures.txt
    make card       # docs/card.md: its format, its rows and its programs

[docs/card.md](docs/card.md) is the card: the command line and SQL as
x-sql takes it, in tables and programs that `make card` runs.

The specs under `tests/specs/` take their expected output from DuckDB
itself (`duckdb -no-agent -c`), version 2.0.0, except where a case says
it differs and why. The two wire protocols' specs need no server: the
bytes of both sides are spelled in the cases.

    X=/path/to/x.sh sh tests/oracle/postgres.sh
    X=/path/to/x.sh sh tests/oracle/mariadb.sh

run the drivers against a real PostgreSQL and a real MariaDB, each one
the script starts in a scratch directory with a user for each way of
signing in, and stops again. They need the servers' programs (`PG_BIN`
and `MY_BIN` name their directories) and are not part of `make check`.
No script runs against Oracle's MySQL.

## Differences from DuckDB

- A parser error names the place in one line; DuckDB's second line, the
  statement with a caret under the place, is not built.
- A statement that stops short is `syntax error at end of input`; DuckDB
  names the last token it read.
- Every row of a result is shown; DuckDB cuts a long one to forty rows.
- `//` and `%` take integers only; DuckDB's `//` on a decimal or a double
  is its `/`.
- A time's minutes and seconds past 59 are not refused.
- A time zone is one the system has a file for; DuckDB carries its own.
  There is no TIME WITH TIME ZONE.
- `round` takes one argument; `LIKE` has no `ESCAPE`; `ILIKE` folds
  ASCII letters only.
- Groups come in the order their keys first appear; DuckDB promises no
  order.
- A file is read whole into memory, and its types are found from every
  row: it is for files of thousands of rows, not millions. A CSV's
  separator is one byte and its quote the double quote. A JSON value that is a list or an object is
  refused.
- `USING` and `NATURAL` are not built for RIGHT and FULL joins, where
  DuckDB shows the shared column as whichever side has a row.
- A join compares every pair of rows, and a subquery is run again for
  every row it is asked of, whether or not it reads that row.
- A subquery's heading is the statement spelled back, as DuckDB's is, but
  not in every detail of its spelling.
- A table lasts as long as the process: there is no database file.
- A division by zero is an error, as in DuckDB 2.0, without its hint
  about `TRY` and `error_on_division_by_zero`.

## Install

    make install    # into <share>/bundles/sql, where `x -l sql` looks

<p align="center"><img src="docs/bitwise-mark.svg" alt="Bitwise" width="96"></p>
