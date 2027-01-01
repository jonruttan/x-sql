# parts of a date, and counts since 1970

The parts of a date and a time that `23-date-functions` leaves out, the
`epoch` functions and `to_timestamp`, and the functions that make a date, a
time, a timestamp or an interval of numbers.

Expected output is DuckDB 2.0.1's own, taken from `duckdb -no-agent -c`,
an error's first line.  DuckDB goes on to suggest a cast where no function
matches, which this leaves out.

## parts of a moment

### the calendar's longer parts

```x
(sql "SELECT decade(d), century(d), millennium(d), era(d) FROM (SELECT DATE '2024-05-07' AS d); SELECT century(d), millennium(d) FROM (VALUES (DATE '2000-12-31'), (DATE '2001-01-01')) v(d)")
```
---
```output
┌─────────────┬──────────────┬─────────────────┬────────┐
│ "decade"(d) │ "century"(d) │ "millennium"(d) │ era(d) │
│    int64    │    int64     │      int64      │ int64  │
├─────────────┼──────────────┼─────────────────┼────────┤
│         202 │           21 │               3 │      1 │
└─────────────┴──────────────┴─────────────────┴────────┘
┌──────────────┬─────────────────┐
│ "century"(d) │ "millennium"(d) │
│    int64     │      int64      │
├──────────────┼─────────────────┤
│           20 │               2 │
│           21 │               3 │
└──────────────┴─────────────────┘
```

### a week is its Thursday's year's, and begins on a Monday

```x
(sql "SELECT d, week(d), weekofyear(d), isoyear(d), yearweek(d), isodow(d), weekday(d) FROM (VALUES (DATE '2000-12-31'), (DATE '2021-01-03'), (DATE '2021-01-04'), (DATE '1969-12-31'), (DATE '2024-12-30')) v(d)")
```
---
```output
┌────────────┬───────────┬───────────────┬────────────┬─────────────┬───────────┬────────────┐
│     d      │ "week"(d) │ weekofyear(d) │ isoyear(d) │ yearweek(d) │ isodow(d) │ weekday(d) │
│    date    │   int64   │     int64     │   int64    │    int64    │   int64   │   int64    │
├────────────┼───────────┼───────────────┼────────────┼─────────────┼───────────┼────────────┤
│ 2000-12-31 │        52 │            52 │       2000 │      200052 │         7 │          0 │
│ 2021-01-03 │        53 │            53 │       2020 │      202053 │         7 │          0 │
│ 2021-01-04 │         1 │             1 │       2021 │      202101 │         1 │          1 │
│ 1969-12-31 │         1 │             1 │       1970 │      197001 │         3 │          3 │
│ 2024-12-30 │         1 │             1 │       2025 │      202501 │         1 │          1 │
└────────────┴───────────┴───────────────┴────────────┴─────────────┴───────────┴────────────┘
```

### the seconds with what is past them

```x
(sql "SELECT millisecond(t), microsecond(t), nanosecond(t), second(t) FROM (SELECT TIMESTAMP '2024-05-07 03:04:05.678901' AS t); SELECT millisecond(TIME '01:02:03.25') AS a, microsecond(INTERVAL '-3250 milliseconds') AS b")
```
---
```output
┌──────────────────┬──────────────────┬───────────────┬─────────────┐
│ "millisecond"(t) │ "microsecond"(t) │ nanosecond(t) │ "second"(t) │
│      int64       │      int64       │     int64     │    int64    │
├──────────────────┼──────────────────┼───────────────┼─────────────┤
│             5678 │          5678901 │    5678901000 │           5 │
└──────────────────┴──────────────────┴───────────────┴─────────────┘
┌───────┬──────────┐
│   a   │    b     │
│ int64 │  int64   │
├───────┼──────────┤
│  3250 │ -3250000 │
└───────┴──────────┘
```

### the Julian day

```x
(sql "SELECT julian(DATE '2024-01-02'), julian(TIMESTAMP '1969-12-31 23:59:58.25')")
```
---
```output
┌────────────────────────────────────┬─────────────────────────────────────────────────────┐
│ julian(CAST('2024-01-02' AS DATE)) │ julian(CAST('1969-12-31 23:59:58.25' AS TIMESTAMP)) │
│               double               │                       double                        │
├────────────────────────────────────┼─────────────────────────────────────────────────────┤
│                          2460312.0 │                                  2440587.9999797456 │
└────────────────────────────────────┴─────────────────────────────────────────────────────┘
```

### how far a clock is ahead

```x
(sql "SET TimeZone = 'Asia/Kolkata'; SELECT timezone(t), timezone_hour(t), timezone_minute(t) FROM (SELECT TIMESTAMPTZ '2024-05-07 03:04:05+00' AS t)")
```
---
```output
┌─────────────┬──────────────────┬────────────────────┐
│ timezone(t) │ timezone_hour(t) │ timezone_minute(t) │
│    int64    │      int64       │       int64        │
├─────────────┼──────────────────┼────────────────────┤
│       19800 │                5 │                 30 │
└─────────────┴──────────────────┴────────────────────┘
```

### date_part takes each part's other names

```x
(sql "SELECT date_part('y', t) AS y, date_part('mons', t) AS mons, date_part('dayofmonth', t) AS dom, date_part('w', t) AS w, date_part('weekday', t) AS wd, date_part('hrs', t) AS hrs, date_part('m', t) AS m, date_part('ms', t) AS ms, date_part('us', t) AS us, datepart('c', t) AS c, EXTRACT(epoch FROM t) AS e FROM (SELECT TIMESTAMP '2024-05-07 03:04:05.678901' AS t)")
```
---
```output
┌───────┬───────┬───────┬───────┬───────┬───────┬───────┬───────┬─────────┬───────┬───────────────────┐
│   y   │ mons  │  dom  │   w   │  wd   │  hrs  │   m   │  ms   │   us    │   c   │         e         │
│ int64 │ int64 │ int64 │ int64 │ int64 │ int64 │ int64 │ int64 │  int64  │ int64 │      double       │
├───────┼───────┼───────┼───────┼───────┼───────┼───────┼───────┼─────────┼───────┼───────────────────┤
│  2024 │     5 │     7 │    19 │     2 │     3 │     4 │  5678 │ 5678901 │    21 │ 1715051045.678901 │
└───────┴───────┴───────┴───────┴───────┴───────┴───────┴───────┴─────────┴───────┴───────────────────┘
```

### an interval's parts

```x
(sql "SELECT decade(i), century(i), millennium(i), quarter(i), epoch(i) FROM (SELECT INTERVAL '2134 years 5 months 45 days 30 hours' AS i)")
```
---
```output
┌─────────────┬──────────────┬─────────────────┬──────────────┬───────────────┐
│ "decade"(i) │ "century"(i) │ "millennium"(i) │ "quarter"(i) │   epoch(i)    │
│    int64    │    int64     │      int64      │    int64     │    double     │
├─────────────┼──────────────┼─────────────────┼──────────────┼───────────────┤
│         213 │           21 │               2 │            2 │ 67360874400.0 │
└─────────────┴──────────────┴─────────────────┴──────────────┴───────────────┘
```

### an interval has no week

```x
(sql "SELECT week(INTERVAL '1 day')")
```
---
```output
Not implemented Error: interval units "week" not recognized
```

### and a time has no year, by date_part's words

```x
(sql "SELECT date_part('year', TIME '01:00:00')")
```
---
```output
Not implemented Error: "time" units "year" not recognized
```

### nor by the function's

```x
(sql "SELECT week(TIME '01:00:00')")
```
---
```output
Binder Error: No function matches the given name and argument types 'week(TIME)'.
```

## since 1970

### epoch is seconds, a double

```x
(sql "SELECT epoch(DATE '2024-01-02'), epoch(TIMESTAMP '1969-12-31 23:59:58.25'), epoch(TIME '01:02:03.5'), epoch(NULL::DATE)")
```
---
```output
┌───────────────────────────────────┬────────────────────────────────────────────────────┬───────────────────────────────────┬───────────────────────────┐
│ epoch(CAST('2024-01-02' AS DATE)) │ epoch(CAST('1969-12-31 23:59:58.25' AS TIMESTAMP)) │ epoch(CAST('01:02:03.5' AS TIME)) │ epoch(CAST(NULL AS DATE)) │
│              double               │                       double                       │              double               │          double           │
├───────────────────────────────────┼────────────────────────────────────────────────────┼───────────────────────────────────┼───────────────────────────┤
│                      1704153600.0 │                                              -1.75 │                            3723.5 │                      NULL │
└───────────────────────────────────┴────────────────────────────────────────────────────┴───────────────────────────────────┴───────────────────────────┘
```

### epoch of an interval takes a year as 365 days and a quarter

```x
(sql "SELECT epoch(INTERVAL '1 year') AS a, epoch(INTERVAL '13 months') AS b, epoch_us(INTERVAL '13 months') AS c")
```
---
```output
┌────────────┬────────────┬────────────────┐
│     a      │     b      │       c        │
│   double   │   double   │     int64      │
├────────────┼────────────┼────────────────┤
│ 31557600.0 │ 34149600.0 │ 33696000000000 │
└────────────┴────────────┴────────────────┘
```

### epoch of a moment with a zone is the same on any clock

```x
(sql "SET TimeZone = 'Europe/Paris'; SELECT epoch(t), epoch_ms(t), hour(t) FROM (SELECT TIMESTAMPTZ '2024-01-02 03:04:05+02' AS t)")
```
---
```output
┌──────────────┬───────────────┬───────────┐
│   epoch(t)   │  epoch_ms(t)  │ "hour"(t) │
│    double    │     int64     │   int64   │
├──────────────┼───────────────┼───────────┤
│ 1704157445.0 │ 1704157445000 │         2 │
└──────────────┴───────────────┴───────────┘
```

### in milliseconds, microseconds and nanoseconds

```x
(sql "SELECT epoch_ms(t), epoch_us(t), epoch_ns(t) FROM (VALUES (TIMESTAMP '2024-05-07 03:04:05.678901'), (TIMESTAMP '1969-12-31 23:59:58.2599'), (NULL)) v(t)")
```
---
```output
┌───────────────┬──────────────────┬─────────────────────┐
│  epoch_ms(t)  │   epoch_us(t)    │     epoch_ns(t)     │
│     int64     │      int64       │        int64        │
├───────────────┼──────────────────┼─────────────────────┤
│ 1715051045679 │ 1715051045678901 │ 1715051045678901000 │
│         -1740 │         -1740100 │         -1740100000 │
│          NULL │             NULL │                NULL │
└───────────────┴──────────────────┴─────────────────────┘
```

### a moment goes to the nearest millisecond, and a time or an interval to the last whole one

```x
(sql "SELECT epoch_ms(make_timestamp(u)) AS moment, epoch_ms(to_microseconds(u)) AS interval_, epoch_ms(TIME '00:00:01' + to_microseconds(u)) AS time_ FROM (VALUES (499), (500), (1500), (-499), (-500), (-1500)) v(u)")
```
---
```output
┌────────┬───────────┬───────┐
│ moment │ interval_ │ time_ │
│ int64  │   int64   │ int64 │
├────────┼───────────┼───────┤
│      0 │         0 │  1000 │
│      1 │         0 │  1000 │
│      2 │         1 │  1001 │
│      0 │         0 │   999 │
│     -1 │         0 │   999 │
│     -2 │        -1 │   998 │
└────────┴───────────┴───────┘
```

### epoch_ms of an integer is a timestamp

```x
(sql "SELECT epoch_ms(1704164645500), epoch_ms(-1), epoch_ms(NULL); SELECT make_timestamp_ms(1500), make_timestamp(1500000)")
```
---
```output
┌─────────────────────────┬─────────────────────────┬────────────────┐
│ epoch_ms(1704164645500) │      epoch_ms(-1)       │ epoch_ms(NULL) │
│        timestamp        │        timestamp        │   timestamp    │
├─────────────────────────┼─────────────────────────┼────────────────┤
│ 2024-01-02 03:04:05.5   │ 1969-12-31 23:59:59.999 │ NULL           │
└─────────────────────────┴─────────────────────────┴────────────────┘
┌─────────────────────────┬─────────────────────────┐
│ make_timestamp_ms(1500) │ make_timestamp(1500000) │
│        timestamp        │        timestamp        │
├─────────────────────────┼─────────────────────────┤
│ 1970-01-01 00:00:01.5   │ 1970-01-01 00:00:01.5   │
└─────────────────────────┴─────────────────────────┘
```

### to_timestamp is a moment with a zone

```x
(sql "SET TimeZone = 'America/New_York'; SELECT to_timestamp(1704164645.5), to_timestamp(-1.25), to_timestamp(0.0000025), to_timestamp('12')")
```
---
```output
┌────────────────────────────┬───────────────────────────┬───────────────────────────────┬──────────────────────────┐
│ to_timestamp(1704164645.5) │    to_timestamp(-1.25)    │    to_timestamp(0.0000025)    │    to_timestamp('12')    │
│  timestamp with time zone  │ timestamp with time zone  │   timestamp with time zone    │ timestamp with time zone │
├────────────────────────────┼───────────────────────────┼───────────────────────────────┼──────────────────────────┤
│ 2024-01-01 22:04:05.5-05   │ 1969-12-31 18:59:58.75-05 │ 1969-12-31 19:00:00.000002-05 │ 1969-12-31 19:00:12-05   │
└────────────────────────────┴───────────────────────────┴───────────────────────────────┴──────────────────────────┘
```

### there and back

```x
(sql "SELECT count(*) FILTER (epoch_us(make_timestamp(u)) = u) AS same FROM (SELECT (range - 50) * 123456789012345 AS u FROM range(100)) t")
```
---
```output
┌───────┐
│ same  │
│ int64 │
├───────┤
│   100 │
└───────┘
```

### more nanoseconds than a BIGINT holds

```x
(sql "SELECT epoch_ns(TIMESTAMP '2300-01-01 00:00:00')")
```
---
```output
Conversion Error: Could not convert Timestamp(US) to Timestamp(NS)
```

### more milliseconds than a timestamp holds

```x
(sql "SELECT epoch_ms(9223372036854776)")
```
---
```output
Conversion Error: Could not convert Timestamp(MS) to Timestamp(US)
```

### more seconds than a timestamp holds

```x
(sql "SELECT to_timestamp(9300000000000)")
```
---
```output
Conversion Error: Epoch seconds out of range for TIMESTAMP WITH TIME ZONE
```

### epoch of a number

```x
(sql "SELECT epoch(DECIMAL '1.5')")
```
---
```output
Binder Error: No function matches the given name and argument types 'epoch(DECIMAL(18,3))'.
```

### epoch_ms of a number with a point

```x
(sql "SELECT epoch_ms(1.5)")
```
---
```output
Binder Error: No function matches the given name and argument types 'epoch_ms(DECIMAL(2,1))'.
```

## made of numbers

### a date, a time and a timestamp

```x
(sql "SELECT make_date(2024, 2, 29), make_date(10), make_time(1, 2, 3.5), make_time(24, 0, 0), make_time(1, NULL, 2); SELECT make_timestamp(2024, 1, 2, 3, 4, 5.678901) AS a, make_timestamp(2024, 1, 2, 3, 4, 60) AS b, make_timestamp(2024, 1, 2, 24, 0, 0) AS c")
```
---
```output
┌────────────────────────┬───────────────┬──────────────────────┬─────────────────────┬───────────────────────┐
│ make_date(2024, 2, 29) │ make_date(10) │ make_time(1, 2, 3.5) │ make_time(24, 0, 0) │ make_time(1, NULL, 2) │
│          date          │     date      │         time         │        time         │         time          │
├────────────────────────┼───────────────┼──────────────────────┼─────────────────────┼───────────────────────┤
│ 2024-02-29             │ 1970-01-11    │ 01:02:03.5           │ 24:00:00            │ NULL                  │
└────────────────────────┴───────────────┴──────────────────────┴─────────────────────┴───────────────────────┘
┌────────────────────────────┬─────────────────────┬─────────────────────┐
│             a              │          b          │          c          │
│         timestamp          │      timestamp      │      timestamp      │
├────────────────────────────┼─────────────────────┼─────────────────────┤
│ 2024-01-02 03:04:05.678901 │ 2024-01-02 03:05:00 │ 2024-01-03 00:00:00 │
└────────────────────────────┴─────────────────────┴─────────────────────┘
```

### seconds are rounded to the microsecond

```x
(sql "SELECT make_time(1, 2, 3.1234567) AS a, make_time(1, 2, 59.9999999) AS b, make_time(1, 2, 3.0000005) AS c")
```
---
```output
┌─────────────────┬──────────┬─────────────────┐
│        a        │    b     │        c        │
│      time       │   time   │      time       │
├─────────────────┼──────────┼─────────────────┤
│ 01:02:03.123457 │ 01:03:00 │ 01:02:03.000001 │
└─────────────────┴──────────┴─────────────────┘
```

### a timestamp with a zone, the session's or the one named

```x
(sql "SET TimeZone = 'America/New_York'; SELECT make_timestamptz(2024, 7, 2, 3, 4, 5.5) AS a, make_timestamptz(2024, 7, 2, 3, 4, 5.5, 'Europe/Paris') AS b, make_timestamptz(1500000) AS c")
```
---
```output
┌──────────────────────────┬──────────────────────────┬──────────────────────────┐
│            a             │            b             │            c             │
│ timestamp with time zone │ timestamp with time zone │ timestamp with time zone │
├──────────────────────────┼──────────────────────────┼──────────────────────────┤
│ 2024-07-02 03:04:05.5-04 │ 2024-07-01 21:04:05.5-04 │ 1969-12-31 19:00:01.5-05 │
└──────────────────────────┴──────────────────────────┴──────────────────────────┘
```

### a day there is not

```x
(sql "SELECT make_timestamp(2024, 2, 30, 3, 4, 5)")
```
---
```output
Conversion Error: Date out of range: 2024-2-30
```

### a time there is not

```x
(sql "SELECT make_time(25, 0, 0.5)")
```
---
```output
Conversion Error: Time out of range: 25:0:0.500000
```

### seconds there are not

```x
(sql "SELECT make_timestamp(2024, 1, 2, 3, 4, 61)")
```
---
```output
Conversion Error: Time out of range: 3:4:61.000000
```

### intervals

```x
(sql "SELECT to_years(2), to_months(14), to_quarters(2), to_decades(1), to_centuries(1), to_millennia(1); SELECT to_weeks(2), to_days(3), to_hours(30), to_minutes(90), to_seconds(1.5), to_milliseconds(1.5), to_microseconds(7), to_days(NULL)")
```
---
```output
┌─────────────┬─────────────────┬────────────────┬───────────────┬─────────────────┬─────────────────┐
│ to_years(2) │  to_months(14)  │ to_quarters(2) │ to_decades(1) │ to_centuries(1) │ to_millennia(1) │
│  interval   │    interval     │    interval    │   interval    │    interval     │    interval     │
├─────────────┼─────────────────┼────────────────┼───────────────┼─────────────────┼─────────────────┤
│ 2 years     │ 1 year 2 months │ 6 months       │ 10 years      │ 100 years       │ 1000 years      │
└─────────────┴─────────────────┴────────────────┴───────────────┴─────────────────┴─────────────────┘
┌─────────────┬────────────┬──────────────┬────────────────┬─────────────────┬──────────────────────┬────────────────────┬───────────────┐
│ to_weeks(2) │ to_days(3) │ to_hours(30) │ to_minutes(90) │ to_seconds(1.5) │ to_milliseconds(1.5) │ to_microseconds(7) │ to_days(NULL) │
│  interval   │  interval  │   interval   │    interval    │    interval     │       interval       │      interval      │   interval    │
├─────────────┼────────────┼──────────────┼────────────────┼─────────────────┼──────────────────────┼────────────────────┼───────────────┤
│ 14 days     │ 3 days     │ 30:00:00     │ 01:30:00       │ 00:00:01.5      │ 00:00:00.0015        │ 00:00:00.000007    │ NULL          │
└─────────────┴────────────┴──────────────┴────────────────┴─────────────────┴──────────────────────┴────────────────────┴───────────────┘
```

### an interval by a column

```x
(sql "SELECT DATE '2024-01-31' + to_months(range) AS d FROM range(3)")
```
---
```output
┌─────────────────────┐
│          d          │
│      timestamp      │
├─────────────────────┤
│ 2024-01-31 00:00:00 │
│ 2024-02-29 00:00:00 │
│ 2024-03-31 00:00:00 │
└─────────────────────┘
```

### more years than an interval holds

```x
(sql "SELECT to_years(2000000000)")
```
---
```output
Out of Range Error: Interval value 2000000000 years out of range
```

### more days

```x
(sql "SELECT to_days(3000000000)")
```
---
```output
Invalid Input Error: Type INT64 with value 3000000000 can't be cast because the value is out of range for the destination type INT32
```

### more seconds

```x
(sql "SELECT to_seconds(9300000000000)")
```
---
```output
Out of Range Error: Interval value 9300000000000.000000 seconds out of range
```

### half a day

```x
(sql "SELECT to_days(1.5)")
```
---
```output
Binder Error: No function matches the given name and argument types 'to_days(DECIMAL(2,1))'.
```

## whole units

### the week, the decade and the longer ones

```x
(sql "SELECT date_trunc('week', DATE '2024-01-07') AS w, date_trunc('week', DATE '1969-12-28') AS w2, date_trunc('decade', t) AS d, date_trunc('century', t) AS c, date_trunc('millennium', t) AS m, date_trunc('ms', t) AS ms FROM (SELECT TIMESTAMP '2024-05-07 03:04:05.678901' AS t)")
```
---
```output
┌─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────┬─────────────────────────┐
│          w          │         w2          │          d          │          c          │          m          │           ms            │
│      timestamp      │      timestamp      │      timestamp      │      timestamp      │      timestamp      │        timestamp        │
├─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────┼─────────────────────────┤
│ 2024-01-01 00:00:00 │ 1969-12-22 00:00:00 │ 2020-01-01 00:00:00 │ 2000-01-01 00:00:00 │ 2000-01-01 00:00:00 │ 2024-05-07 03:04:05.678 │
└─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────┴─────────────────────────┘
```

### how many lie between: weeks are sevens of days

```x
(sql "SELECT date_diff('week', DATE '2024-01-07', DATE '2024-01-08') AS a, date_diff('weeks', DATE '2024-01-01', DATE '2024-01-15') AS b, date_diff('week', DATE '2024-01-15', DATE '2024-01-02') AS c, date_diff('decade', DATE '1969-12-28', DATE '2024-05-08') AS d, date_diff('century', DATE '1999-12-31', DATE '2000-01-01') AS e, date_diff('ms', TIMESTAMP '2024-01-01 00:00:00', TIMESTAMP '2024-01-01 00:00:01.5') AS f")
```
---
```output
┌───────┬───────┬───────┬───────┬───────┬───────┐
│   a   │   b   │   c   │   d   │   e   │   f   │
│ int64 │ int64 │ int64 │ int64 │ int64 │ int64 │
├───────┼───────┼───────┼───────┼───────┼───────┤
│     0 │     2 │    -1 │     6 │     1 │  1500 │
└───────┴───────┴───────┴───────┴───────┴───────┘
```
