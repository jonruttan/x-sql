# moments read and written by a format, age and time_bucket

`strptime` and `strftime` (`lib/sql/format.x`), the time between two moments
on a calendar, and the buckets moments are counted in.

Expected output is DuckDB 2.0.1's own, taken from `duckdb -no-agent -c`,
an error's first line.  DuckDB goes on to suggest a cast where no function
matches, which this leaves out, and calls a text written out a
STRING_LITERAL there, where this says VARCHAR.

## text read by a format

### a date, a time and both

```x
(sql "SELECT strptime('2024-02-03', '%Y-%m-%d') AS c0, strptime('3/2/24', '%d/%m/%y') AS c1, strptime('3/2/69', '%d/%m/%y') AS c2, strptime('20240203', '%Y%m%d') AS c3, strptime('04:05', '%H:%M') AS c4, strptime('2024-02-03T04', '%Y-%m-%dT%H') AS c5; SELECT strptime('2024-02-03 04:05:06', '%c') AS c0, strptime('04:05:06', '%X') AS c1, strptime('2024-02-03', '%x') AS c2, strptime('100%', '%H0%%') AS c3, strptime('May', '%b') AS c4")
```
---
```output
┌─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┐
│         c0          │         c1          │         c2          │         c3          │         c4          │         c5          │
│      timestamp      │      timestamp      │      timestamp      │      timestamp      │      timestamp      │      timestamp      │
├─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┤
│ 2024-02-03 00:00:00 │ 2024-02-03 00:00:00 │ 1969-02-03 00:00:00 │ 2024-02-03 00:00:00 │ 1900-01-01 04:05:00 │ 2024-02-03 04:00:00 │
└─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┘
┌─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┐
│         c0          │         c1          │         c2          │         c3          │         c4          │
│      timestamp      │      timestamp      │      timestamp      │      timestamp      │      timestamp      │
├─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┤
│ 2024-02-03 04:05:06 │ 1900-01-01 04:05:06 │ 2024-02-03 00:00:00 │ 1900-01-01 10:00:00 │ 1900-05-01 00:00:00 │
└─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┘
```

### names of months and days, in any case

```x
(sql "SELECT strptime('february 3 2024', '%B %-d %Y') AS c0, strptime('MAY 1', '%b %d') AS c1, strptime('Mon Feb 3 2024', '%a %b %d %Y') AS c2, strptime('Saturday 3 Feb 2024', '%A %d %b %Y') AS c3")
```
---
```output
┌─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┐
│         c0          │         c1          │         c2          │         c3          │
│      timestamp      │      timestamp      │      timestamp      │      timestamp      │
├─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┤
│ 2024-02-03 00:00:00 │ 1900-05-01 00:00:00 │ 2024-02-03 00:00:00 │ 2024-02-03 00:00:00 │
└─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┘
```

### AM and PM

```x
(sql "SELECT strptime('04:05 PM', '%I:%M %p') AS c0, strptime('12:05 am', '%I:%M %p') AS c1, strptime('12:00 PM', '%H:%M %p') AS c2, strptime('PM 3', '%p %I') AS c3, strptime('12', '%I') AS c4")
```
---
```output
┌─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┐
│         c0          │         c1          │         c2          │         c3          │         c4          │
│      timestamp      │      timestamp      │      timestamp      │      timestamp      │      timestamp      │
├─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┤
│ 1900-01-01 16:05:00 │ 1900-01-01 00:05:00 │ 1900-01-01 12:00:00 │ 1900-01-01 15:00:00 │ 1900-01-01 12:00:00 │
└─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┘
```

### what is past the second

```x
(sql "SELECT strptime('04:05:06.789', '%H:%M:%S.%f') AS c0, strptime('.05', '.%f') AS c1, strptime('.5', '.%g') AS c2")
```
---
```output
┌─────────────────────────┬────────────────────────┬───────────────────────┐
│           c0            │           c1           │          c2           │
│        timestamp        │       timestamp        │       timestamp       │
├─────────────────────────┼────────────────────────┼───────────────────────┤
│ 1900-01-01 04:05:06.789 │ 1900-01-01 00:00:00.05 │ 1900-01-01 00:00:00.5 │
└─────────────────────────┴────────────────────────┴───────────────────────┘
```

### days of the year, and weeks

```x
(sql "SELECT strptime('2024 034', '%Y %j') AS c0, strptime('2024 366', '%Y %j') AS c1, strptime('2024 5', '%Y %U') AS c2, strptime('2024 5 6', '%Y %U %w') AS c3, strptime('2024 0 1', '%Y %W %w') AS c4; SELECT strptime('2024 5 1', '%G %V %u') AS c0, strptime('2020 53 7', '%G %V %u') AS c1, strptime('2024 3', '%G %u') AS c2, strptime('2024 034 05', '%Y %j %m') AS c3")
```
---
```output
┌─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┐
│         c0          │         c1          │         c2          │         c3          │         c4          │
│      timestamp      │      timestamp      │      timestamp      │      timestamp      │      timestamp      │
├─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┤
│ 2024-02-03 00:00:00 │ 2024-12-31 00:00:00 │ 2024-02-04 00:00:00 │ 2024-02-10 00:00:00 │ 2023-12-25 00:00:00 │
└─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┘
┌─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┐
│         c0          │         c1          │         c2          │         c3          │
│      timestamp      │      timestamp      │      timestamp      │      timestamp      │
├─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┤
│ 2024-01-29 00:00:00 │ 2021-01-03 00:00:00 │ 2024-01-03 00:00:00 │ 2024-05-01 00:00:00 │
└─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┘
```

### blanks: a run of them is as one, and those at the ends are left out

```x
(sql "SELECT strptime('  2024-02-03 ', '%Y-%m-%d') AS c0, strptime('2024  02', '%Y %m') AS c1")
```
---
```output
┌─────────────────────┬─────────────────────┐
│         c0          │         c1          │
│      timestamp      │      timestamp      │
├─────────────────────┼─────────────────────┤
│ 2024-02-03 00:00:00 │ 2024-02-01 00:00:00 │
└─────────────────────┴─────────────────────┘
```

### an offset or a zone makes it a moment with a zone

```x
(sql "SET TimeZone = 'America/New_York'; SELECT strptime('2024-02-03 04:05:06+02', '%Y-%m-%d %H:%M:%S%z') AS c0, strptime('2024-02-03 04:05 +05:30', '%Y-%m-%d %H:%M %z') AS c1, strptime('2024-02-03 04:05 -0330', '%Y-%m-%d %H:%M %z') AS c2, strptime('2024-02-03 04:05 Europe/Paris', '%Y-%m-%d %H:%M %Z') AS c3")
```
---
```output
┌──────────────────────────┬──────────────────────────┬──────────────────────────┬──────────────────────────┐
│            c0            │            c1            │            c2            │            c3            │
│ timestamp with time zone │ timestamp with time zone │ timestamp with time zone │ timestamp with time zone │
├──────────────────────────┼──────────────────────────┼──────────────────────────┼──────────────────────────┤
│ 2024-02-02 21:05:06-05   │ 2024-02-02 17:35:00-05   │ 2024-02-03 02:35:00-05   │ 2024-02-02 22:05:00-05   │
└──────────────────────────┴──────────────────────────┴──────────────────────────┴──────────────────────────┘
```

### of a list of formats, the first that reads it

```x
(sql "SELECT strptime(t, ['%Y-%m-%d', NULL, '%d/%m/%Y']) AS d FROM (VALUES ('3/2/2024'), ('2024-02-03'), (NULL)) v(t)")
```
---
```output
┌─────────────────────┐
│          d          │
│      timestamp      │
├─────────────────────┤
│ 2024-02-03 00:00:00 │
│ 2024-02-03 00:00:00 │
│ NULL                │
└─────────────────────┘
```

### one of them with a zone makes them all so

```x
(sql "SET TimeZone = 'America/New_York'; SELECT strptime('2024-02-03 04', ['%Y-%m-%d %H', '%Y-%m-%d %H %z']) AS a")
```
---
```output
┌──────────────────────────┐
│            a             │
│ timestamp with time zone │
├──────────────────────────┤
│ 2024-02-03 04:00:00-05   │
└──────────────────────────┘
```

### try_strptime is NULL where strptime refuses

```x
(sql "SELECT try_strptime(t, '%Y-%m-%d') AS d FROM (VALUES ('2024-02-03'), ('2024-02-30'), ('x'), (NULL)) v(t); SELECT try_strptime('04 Nowhere', '%H %Z') IS NULL AS z, strptime('2024', NULL) AS n")
```
---
```output
┌─────────────────────┐
│          d          │
│      timestamp      │
├─────────────────────┤
│ 2024-02-03 00:00:00 │
│ NULL                │
│ NULL                │
│ NULL                │
└─────────────────────┘
┌─────────┬───────────┐
│    z    │     n     │
│ boolean │ timestamp │
├─────────┼───────────┤
│ true    │ NULL      │
└─────────┴───────────┘
```

### text that is not so written

```x
(sql "SELECT strptime('2024-02-03x', '%Y-%m-%d')")
```
---
```output
Invalid Input Error: Could not parse string "2024-02-03x" according to format specifier "%Y-%m-%d"
```

### text that stops short

```x
(sql "SELECT strptime('2024-02', '%Y-%m-%d')")
```
---
```output
Invalid Input Error: Could not parse string "2024-02" according to format specifier "%Y-%m-%d"
```

### a month there is not

```x
(sql "SELECT strptime('2024-13-01', '%Y-%m-%d')")
```
---
```output
Invalid Input Error: Could not parse string "2024-13-01" according to format specifier "%Y-%m-%d"
```

### a day there is not

```x
(sql "SELECT strptime('2024-02-30', '%Y-%m-%d')")
```
---
```output
Conversion Error: Date out of range: 2024-2-30
```

### an hour past noon with AM

```x
(sql "SELECT strptime('15:04 AM', '%H:%M %p')")
```
---
```output
Invalid Input Error: Could not parse string "15:04 AM" according to format specifier "%H:%M %p"
```

### day 366 of a shorter year

```x
(sql "SELECT strptime('2023 366', '%Y %j')")
```
---
```output
Invalid Input Error: Could not parse string "2023 366" according to format specifier "%Y %j"
```

### an ISO week of a calendar year

```x
(sql "SELECT strptime('2024 5', '%Y %V')")
```
---
```output
Invalid Input Error: Could not parse string "2024 5" according to format specifier "%Y %V"
```

### an offset with no sign

```x
(sql "SELECT strptime('04:05 05', '%H:%M %z')")
```
---
```output
Invalid Input Error: Could not parse string "04:05 05" according to format specifier "%H:%M %z"
```

### more digits than a part has

```x
(sql "SELECT strptime('.1234567', '.%f')")
```
---
```output
Invalid Input Error: Could not parse string ".1234567" according to format specifier ".%f"
```

### a letter that stands for nothing

```x
(sql "SELECT strptime('2024', '%q')")
```
---
```output
Invalid Input Error: Failed to parse format specifier %q: Unrecognized format for strftime/strptime: %q
```

### a format that ends with %

```x
(sql "SELECT strptime('2024', '%Y%')")
```
---
```output
Invalid Input Error: Failed to parse format specifier %Y%: Trailing format character %
```

### an empty format

```x
(sql "SELECT strptime('', '')")
```
---
```output
Invalid Input Error: Failed to parse format specifier : Empty format string
```

### a zone there is not

```x
(sql "SELECT strptime('04 Nowhere', '%H %Z')")
```
---
```output
Not implemented Error: Unknown TimeZone 'Nowhere'!
```

### a number is no text

```x
(sql "SELECT strptime(1.5, '%Y')")
```
---
```output
Binder Error: No function matches the given name and argument types 'strptime(DECIMAL(2,1), VARCHAR)'.
```

### no format

```x
(sql "SELECT strptime('2024', [])")
```
---
```output
Invalid Input Error: strptime format list must not be empty
```

### try_strptime refuses a format all the same

```x
(sql "SELECT try_strptime('2024', '%q')")
```
---
```output
Invalid Input Error: Failed to parse format specifier %q: Unrecognized format for strftime/strptime: %q
```

## a moment written by a format

### the hour by the half day, and numbers with no zeros before

```x
(sql "SELECT strftime(TIMESTAMP '2024-02-29 15:04:05.123456', '%I %p|%-I %-d %-m %-H %-M %-S %-j') AS a, strftime(TIMESTAMP '2024-02-09 00:04:05', '%I %p %-y') AS b")
```
---
```output
┌────────────────────────┬──────────┐
│           a            │    b     │
│        varchar         │ varchar  │
├────────────────────────┼──────────┤
│ 03 PM|3 29 2 15 4 5 60 │ 12 AM 24 │
└────────────────────────┴──────────┘
```

### parts of a second

```x
(sql "SELECT strftime(TIMESTAMP '2024-02-29 15:04:05.123456', '%f %g %n') AS a")
```
---
```output
┌──────────────────────┐
│          a           │
│       varchar        │
├──────────────────────┤
│ 123456 123 123456000 │
└──────────────────────┘
```

### whole dates and times

```x
(sql "SELECT strftime(TIMESTAMP '2024-02-29 15:04:05.123456', '%x|%X|%c|%h') AS a")
```
---
```output
┌─────────────────────────────────────────────┐
│                      a                      │
│                   varchar                   │
├─────────────────────────────────────────────┤
│ 2024-02-29|15:04:05|2024-02-29 15:04:05|Feb │
└─────────────────────────────────────────────┘
```

### weeks

```x
(sql "SELECT strftime(d, '%U %W %V %G %u %w') AS w FROM (VALUES (DATE '2024-01-01'), (DATE '2023-01-01'), (DATE '2024-12-31'), (DATE '2024-02-29')) v(d)")
```
---
```output
┌───────────────────┐
│         w         │
│      varchar      │
├───────────────────┤
│ 00 01 01 2024 1 1 │
│ 01 00 52 2022 7 0 │
│ 52 53 01 2025 2 2 │
│ 08 09 09 2024 4 4 │
└───────────────────┘
```

### the zone

```x
(sql "SET TimeZone = 'America/New_York'; SELECT strftime(TIMESTAMPTZ '2024-07-01 12:00:00+00', '%c %z %Z') AS a, strftime(TIMESTAMP '2024-07-01 12:00:00', '[%z][%Z]') AS b")
```
---
```output
┌──────────────────────────────────────────┬─────────┐
│                    a                     │    b    │
│                 varchar                  │ varchar │
├──────────────────────────────────────────┼─────────┤
│ 2024-07-01 08:00:00 -04 America/New_York │ [+00][] │
└──────────────────────────────────────────┴─────────┘
```

### the format may come first

```x
(sql "SELECT strftime('%Y', DATE '2024-02-29') AS y")
```
---
```output
┌─────────┐
│    y    │
│ varchar │
├─────────┤
│ 2024    │
└─────────┘
```

### a letter that takes no -

```x
(sql "SELECT strftime(TIMESTAMP '2024-02-29 15:04:05.123456', '%-B')")
```
---
```output
Invalid Input Error: Failed to parse format specifier %-B: Unrecognized format for strftime/strptime: %-B
```

## the time between two moments

### years, months, days and the time

```x
(sql "SELECT age(TIMESTAMP '2001-04-10', TIMESTAMP '1957-06-13') AS a, age(DATE '2024-03-01', DATE '2024-01-31') AS b, age(TIMESTAMP '2024-03-01 01:00:00', TIMESTAMP '2024-02-28 02:30:00.5') AS c, age(TIMESTAMP '2025-02-28', TIMESTAMP '2024-02-29') AS d, age(TIMESTAMP '2024-01-01', TIMESTAMP '2024-01-01') AS e")
```
---
```output
┌───────────────────────────┬───────────────┬──────────────────┬───────────────────┬──────────┐
│             a             │       b       │        c         │         d         │    e     │
│         interval          │   interval    │     interval     │     interval      │ interval │
├───────────────────────────┼───────────────┼──────────────────┼───────────────────┼──────────┤
│ 43 years 9 months 27 days │ 1 month 1 day │ 1 day 22:29:59.5 │ 11 months 28 days │ 00:00:00 │
└───────────────────────────┴───────────────┴──────────────────┴───────────────────┴──────────┘
```

### the other way round

```x
(sql "SELECT age(TIMESTAMP '2024-01-31', TIMESTAMP '2024-03-01') AS a, age(TIMESTAMP '2024-02-29 12:00:00', TIMESTAMP '2024-05-30') AS b")
```
---
```output
┌─────────────────┬─────────────────────┐
│        a        │          b          │
│    interval     │      interval       │
├─────────────────┼─────────────────────┤
│ -1 month -1 day │ -3 months -12:00:00 │
└─────────────────┴─────────────────────┘
```

### on the session's clock

```x
(sql "SET TimeZone = 'America/New_York'; SELECT age(TIMESTAMPTZ '2024-03-11 00:00:00-04', TIMESTAMPTZ '2024-03-09 00:00:00-05') AS a")
```
---
```output
┌──────────┐
│    a     │
│ interval │
├──────────┤
│ 2 days   │
└──────────┘
```

### of one moment, to the start of today

```x
(sql "SELECT age(current_date) AS a, age(DATE '2024-01-31') = age(current_date, DATE '2024-01-31') AS b, age(NULL::DATE) AS c")
```
---
```output
┌──────────┬─────────┬──────────┐
│    a     │    b    │    c     │
│ interval │ boolean │ interval │
├──────────┼─────────┼──────────┤
│ 00:00:00 │ true    │ NULL     │
└──────────┴─────────┴──────────┘
```

### a time of day has none

```x
(sql "SELECT age(TIME '01:00:00')")
```
---
```output
Binder Error: No function matches the given name and argument types 'age(TIME)'.
```

## buckets of time

### by days and weeks

```x
(sql "SELECT time_bucket(INTERVAL '1 week', d) AS a, time_bucket(INTERVAL '10 days', d) AS b, time_bucket(INTERVAL '2 days', d) AS c, time_bucket('1 day', d) AS d FROM (VALUES (DATE '2024-02-29'), (DATE '1969-12-28'), (NULL)) v(d)")
```
---
```output
┌────────────┬────────────┬────────────┬────────────┐
│     a      │     b      │     c      │     d      │
│    date    │    date    │    date    │    date    │
├────────────┼────────────┼────────────┼────────────┤
│ 2024-02-26 │ 2024-02-26 │ 2024-02-28 │ 2024-02-29 │
│ 1969-12-22 │ 1969-12-21 │ 1969-12-27 │ 1969-12-28 │
│ NULL       │ NULL       │ NULL       │ NULL       │
└────────────┴────────────┴────────────┴────────────┘
```

### by months and years

```x
(sql "SELECT time_bucket(INTERVAL '1 month', d) AS a, time_bucket(INTERVAL '5 months', d) AS b, time_bucket(INTERVAL '1 year', d) AS c, time_bucket(INTERVAL '10 years', d) AS e FROM (VALUES (DATE '2024-02-29'), (DATE '1969-12-28')) v(d)")
```
---
```output
┌────────────┬────────────┬────────────┬────────────┐
│     a      │     b      │     c      │     e      │
│    date    │    date    │    date    │    date    │
├────────────┼────────────┼────────────┼────────────┤
│ 2024-02-01 │ 2023-10-01 │ 2024-01-01 │ 2020-01-01 │
│ 1969-12-01 │ 1969-08-01 │ 1969-01-01 │ 1960-01-01 │
└────────────┴────────────┴────────────┴────────────┘
```

### of a timestamp, by hours and minutes

```x
(sql "SELECT time_bucket(INTERVAL '15 minutes', t) AS a, time_bucket(INTERVAL '7 hours', t) AS b, time_bucket(INTERVAL '2 days 12 hours', t) AS c, time_bucket(INTERVAL '1 month', t) AS d FROM (SELECT TIMESTAMP '2024-02-29 15:04:05.123456' AS t)")
```
---
```output
┌─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┐
│          a          │          b          │          c          │          d          │
│      timestamp      │      timestamp      │      timestamp      │      timestamp      │
├─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┤
│ 2024-02-29 15:00:00 │ 2024-02-29 12:00:00 │ 2024-02-28 12:00:00 │ 2024-02-01 00:00:00 │
└─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┘
```

### moved by an interval

```x
(sql "SELECT time_bucket(INTERVAL '1 week', t, INTERVAL '1 day') AS a, time_bucket(INTERVAL '1 month', t, INTERVAL '10 days') AS b, time_bucket(INTERVAL '1 week', t, INTERVAL '-2 days') AS c, time_bucket(INTERVAL '1 month', DATE '2024-03-31', INTERVAL '-1 day') AS d FROM (SELECT TIMESTAMP '2024-02-29 15:04:05.123456' AS t)")
```
---
```output
┌─────────────────────┬─────────────────────┬─────────────────────┬────────────┐
│          a          │          b          │          c          │     d      │
│      timestamp      │      timestamp      │      timestamp      │    date    │
├─────────────────────┼─────────────────────┼─────────────────────┼────────────┤
│ 2024-02-27 00:00:00 │ 2024-02-11 00:00:00 │ 2024-02-24 00:00:00 │ 2024-03-31 │
└─────────────────────┴─────────────────────┴─────────────────────┴────────────┘
```

### one beginning at a moment

```x
(sql "SELECT time_bucket(INTERVAL '1 week', t, TIMESTAMP '2024-01-03 05:00:00') AS a, time_bucket(INTERVAL '1 month', t, TIMESTAMP '2024-01-31 05:00:00') AS b, time_bucket(INTERVAL '1 day', DATE '2024-02-29', t) AS c, time_bucket(INTERVAL '2 months', DATE '2024-02-29', DATE '2023-12-31') AS d FROM (SELECT TIMESTAMP '2024-02-29 15:04:05.123456' AS t)")
```
---
```output
┌─────────────────────┬─────────────────────┬────────────────────────────┬────────────┐
│          a          │          b          │             c              │     d      │
│      timestamp      │      timestamp      │         timestamp          │    date    │
├─────────────────────┼─────────────────────┼────────────────────────────┼────────────┤
│ 2024-02-28 05:00:00 │ 2024-02-01 00:00:00 │ 2024-02-28 15:04:05.123456 │ 2024-02-01 │
└─────────────────────┴─────────────────────┴────────────────────────────┴────────────┘
```

### the last argument with a zone, and the value with none

```x
(sql "SET TimeZone = 'America/New_York'; SELECT time_bucket(INTERVAL '1 day', TIMESTAMP '2024-07-29 23:30:00', TIMESTAMPTZ '2024-01-01 05:00:00+00') AS a")
```
---
```output
┌──────────────────────────┐
│            a             │
│ timestamp with time zone │
├──────────────────────────┤
│ 2024-07-29 01:00:00-04   │
└──────────────────────────┘
```

### with a zone, by UTC or by the zone named

```x
(sql "SET TimeZone = 'America/New_York'; SELECT time_bucket(INTERVAL '1 day', t) AS a, time_bucket(INTERVAL '1 month', t) AS b, time_bucket(INTERVAL '1 day', t, 'Europe/Paris') AS c, time_bucket(INTERVAL '1 month', t, 'Europe/Paris') AS d, time_bucket(INTERVAL '3 hours', t, 'Europe/Paris') AS e, time_bucket(INTERVAL '1 day', t, INTERVAL '3 hours') AS f FROM (SELECT TIMESTAMPTZ '2024-07-29 23:30:00+00' AS t)")
```
---
```output
┌──────────────────────────┬──────────────────────────┬──────────────────────────┬──────────────────────────┬──────────────────────────┬──────────────────────────┐
│            a             │            b             │            c             │            d             │            e             │            f             │
│ timestamp with time zone │ timestamp with time zone │ timestamp with time zone │ timestamp with time zone │ timestamp with time zone │ timestamp with time zone │
├──────────────────────────┼──────────────────────────┼──────────────────────────┼──────────────────────────┼──────────────────────────┼──────────────────────────┤
│ 2024-07-28 20:00:00-04   │ 2024-06-30 20:00:00-04   │ 2024-07-29 18:00:00-04   │ 2024-06-30 18:00:00-04   │ 2024-07-29 19:00:00-04   │ 2024-07-28 23:00:00-04   │
└──────────────────────────┴──────────────────────────┴──────────────────────────┴──────────────────────────┴──────────────────────────┴──────────────────────────┘
```

### of a time of day

```x
(sql "SELECT time_bucket(INTERVAL '7 hours', TIME '23:30:00') AS a, time_bucket(INTERVAL '1 hour', TIME '00:10:00', INTERVAL '15 minutes') AS b, time_bucket(INTERVAL '1 hour', TIME '05:10:00', TIME '00:20:00') AS c, time_bucket(INTERVAL '7 hours', TIME '23:30:00', INTERVAL '1 hour') AS d, time_bucket(INTERVAL '1 day', TIME '23:30:00') AS e, time_bucket(INTERVAL '7 hours', TIME '23:30:00', TIME '01:00:00') AS f")
```
---
```output
┌──────────┬──────────┬──────────┬──────────┬──────────┬──────────┐
│    a     │    b     │    c     │    d     │    e     │    f     │
│   time   │   time   │   time   │   time   │   time   │   time   │
├──────────┼──────────┼──────────┼──────────┼──────────┼──────────┤
│ 19:00:00 │ 23:15:00 │ 04:20:00 │ 20:00:00 │ 00:00:00 │ 22:00:00 │
└──────────┴──────────┴──────────┴──────────┴──────────┴──────────┘
```

### rows counted by one

```x
(sql "SELECT time_bucket(INTERVAL '6 hours', t) AS b, count(*) AS n FROM (SELECT TIMESTAMP '2024-01-01 03:00:00' + to_hours(range) AS t FROM range(20)) s GROUP BY b ORDER BY b")
```
---
```output
┌─────────────────────┬───────┐
│          b          │   n   │
│      timestamp      │ int64 │
├─────────────────────┼───────┤
│ 2024-01-01 00:00:00 │     3 │
│ 2024-01-01 06:00:00 │     6 │
│ 2024-01-01 12:00:00 │     6 │
│ 2024-01-01 18:00:00 │     5 │
└─────────────────────┴───────┘
```

### months and days together

```x
(sql "SELECT time_bucket(INTERVAL '1 month 1 day', TIMESTAMP '2024-02-29 15:04:05.123456')")
```
---
```output
Not implemented Error: Month intervals cannot have day or time component
```

### no width

```x
(sql "SELECT time_bucket(INTERVAL '0 days', TIMESTAMP '2024-02-29 15:04:05.123456')")
```
---
```output
Not implemented Error: Period must be greater than 0
```

### a number has no bucket

```x
(sql "SELECT time_bucket(INTERVAL '1 day', 1.5)")
```
---
```output
Binder Error: No function matches the given name and argument types 'time_bucket(INTERVAL, DECIMAL(2,1))'.
```
