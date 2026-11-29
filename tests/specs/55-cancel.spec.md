# A statement cancelled with ctrl-c
# @weight 2

With a server connected, ctrl-c while a statement runs asks the server to
stop it, on a connection of its own, and the statement ends with the
server's error; the session goes on (`lib/sql/link.x`, `lib/sql/base.x`).
Postgres is sent a CancelRequest with the key it gave at the start, and
MySQL and MariaDB a `KILL QUERY` naming the session's thread.  There is no
server here: `kicked` is `canned-link` that signals ctrl-c to this process
during the read it is told, as a key pressed while the server works would.
The bytes were worked out apart from this bundle, by a Python script with
`struct`.

## cancel postgres

### ctrl-c during a statement sends the key on a new link, and the server's error ends it

```x
(import x/sys/posix)
(def kicked
  (fn (_ hex at)
    (let ((inner (canned-link hex)) (reads (Dict make)))
      (reads set! (lit n) 0)
      (new SqlLink send (inner send) upgrade (inner upgrade)
        recv (fn (_)
               (reads set! (lit n) (+ (reads get (lit n)) 1))
               (when (= (reads get (lit n)) at) (Sys kill (Sys getpid) (Sys sigint)))
               ((inner recv)))))))
(%seq (sql-session! "postgres" (kicked "52000000080000000053000000187365727665725f76657273696f6e0031372e35004b0000000c00000001000000025a0000000549/4500/000043534552524f5200564552524f5200433537303134004d63616e63656c696e672073746174656d656e742064756520746f2075736572207265717565737400005a0000000549" 2) (list "u" () "db.example" 5432 "db" "postgres" "disable") (fn (_) (canned-link "")) (fn (_ at) ()))
      (guard (e (%seq (display e) (newline))) (sql-run "SELECT pg_sleep(60)"))
      (sql-disconnect!))
```
---
```output
sent 000000310003000075736572007500646174616261736500646200636c69656e745f656e636f64696e6700555446380000
sent 510000001853454c4543542070675f736c6565702836302900
sent 0000001004d2162e0000000100000002
ERROR:  canceling statement due to user request
sent 5800000004
```

### without a new link to send it on, the link has no interrupt

```x
(let ((link (canned-link "52000000080000000053000000187365727665725f76657273696f6e0031372e35004b0000000c00000001000000025a0000000549")))
  (%seq (sql-session! "postgres" link (list "u" () "db.example" 5432 "db" "postgres" "disable"))
        (write (null? (link interrupt)))
        (newline)
        (sql-disconnect!)))
```
---
```output
sent 000000310003000075736572007500646174616261736500646200636c69656e745f656e636f64696e6700555446380000
#t
sent 5800000004
```

## cancel mysql

### ctrl-c during a statement signs in on a new link and kills the query

```x
(%seq (sql-session! "mysql" (kicked "520000000a31312e342e322d4d6172696144420007000000010203040506070800fff72d0200ff811500000000000000000000090a0b0c0d0e0f1011121314006d7973716c5f6e61746976655f70617373776f7264000700000200000002000000/2800/0001ff2505233730313030517565727920657865637574696f6e2077617320696e746572727570746564" 2) (list "me" "secret" "shop.example" 3306 "shop" "mysql" "disable") (fn (_) (canned-link "520000000a31312e342e322d4d6172696144420007000000010203040506070800fff72d0200ff811500000000000000000000090a0b0c0d0e0f1011121314006d7973716c5f6e61746976655f70617373776f7264000700000200000002000000/0700000100000002000000")) (fn (_ at) ()))
      (guard (e (%seq (display e) (newline))) (sql-run "SELECT SLEEP(60)"))
      (sql-disconnect!))
```
---
```output
sent 530000010da20b00000000012d00000000000000000000000000000000000000000000006d650014b32bb3a583e1340c0a1108d58b1be49781ad8c2f73686f70006d7973716c5f6e61746976655f70617373776f726400
sent 110000000353454c45435420534c45455028363029
sent 530000010da20b00000000012d00000000000000000000000000000000000000000000006d650014b32bb3a583e1340c0a1108d58b1be49781ad8c2f73686f70006d7973716c5f6e61746976655f70617373776f726400
sent 0d000000034b494c4c2051554552592037
sent 0100000001
ERROR 1317 (70100): Query execution was interrupted
sent 0100000001
```
