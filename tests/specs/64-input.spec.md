# A source on the reader's input

Statements are run from the reader's input stack (`sql-run-input`, the
lang's `%repl-eval-input`): a statement's tokens are taken off the
descriptor as they are read, it runs when its semicolon is read, and no more
of the source is held than the statement being read. The answer is the last
result, the result itself; `sql-shown` shows it as `sql-run` shows a text's.
`sql-in` writes its text to a file and runs it that way.

## statements

### a statement is read and run, and its result is the answer

```x
(str=? (sql-shown (sql-in "SELECT 1 + 2;\n")) (sql-run "SELECT 1 + 2"))
```
---
    #t

### statements run in order, and the last result is the answer

```x
(let ((r (sql-in "CREATE TABLE inp64 (a INTEGER);\nINSERT INTO inp64 VALUES (1), (2);\n/* both */ SELECT a FROM inp64 ORDER BY a;\n")))
  (let ((same (str=? (sql-shown r) (sql-run "SELECT a FROM inp64 ORDER BY a"))))
    (sql-run "DROP TABLE inp64")
    same))
```
---
    #t

### the end of the source closes a statement with no semicolon

```x
(list (str=? (sql-shown (sql-in "SELECT 5")) (sql-run "SELECT 5"))
      (str=? (sql-shown (sql-in "SELECT 6;\nSELECT 7 -- seven")) (sql-run "SELECT 7")))
```
---
    (#t #t)

### a comment after the last statement, with no line end, is no statement

```x
(str=? (sql-shown (sql-in "SELECT 8; -- eight")) (sql-run "SELECT 8"))
```
---
    #t

### a semicolon in a literal or a comment ends nothing

```x
(str=? (sql-shown (sql-in "SELECT 'a;b' -- not; here\n  || ';';\n")) (sql-run "SELECT 'a;b' || ';'"))
```
---
    #t

### a source with no statement answers nothing

```x
(list (null? (sql-in "")) (null? (sql-in "  -- nothing\n;;\n")))
```
---
    (#t #t)

## errors

### a statement in error ends the run where it stands: those before it ran, those after did not

```x
(let ((raised (guard (e #t)
                (do (sql-in "CREATE TABLE inp64b (a INTEGER);\nSELEC 2;\nCREATE TABLE inp64c (a INTEGER);\n") #f))))
  (let ((before (guard (e #f) (do (sql-run "SELECT a FROM inp64b") #t)))
        (after (guard (e #f) (do (sql-run "SELECT a FROM inp64c") #t))))
    (sql-run "DROP TABLE inp64b")
    (list raised before after)))
```
---
    (#t #t #f)

## a block of a larger source

### blocks under a closing fence share one session, and the reader goes on past each

```x
(do
  (def %si-last ())
  (def %si-doc
    (fn (self acc)
      (let ((l (Reader line)))
        (if (Reader eof? l) (List reverse acc)
          (if (str=? l "~~~sql")
            (do (set! %si-last (Reader with-fence "~~~" (fn (_) (Lang run-input "sql"))))
                (Reader line)
                (self (pair (lit block) acc)))
            (self (pair l acc)))))))
  (let ((lines (sql-source "Title\n~~~sql\nCREATE TABLE inp64d (a INTEGER);\nINSERT INTO inp64d VALUES (20);\n~~~\nBetween.\n~~~sql\nSELECT a + 1 FROM inp64d\n~~~\nEnd.\n"
                 (fn (_) (%si-doc ())))))
    (let ((same (str=? (sql-shown %si-last) (sql-run "SELECT a + 1 FROM inp64d"))))
      (sql-run "DROP TABLE inp64d")
      (list lines same))))
```
---
    (("Title" 'block "Between." 'block "End.") #t)

## the printer

`sql-repl-print`, the lang's `%repl-print`, shows the answer of a source as
the prompt shows a statement's.

### a result is shown as its box

```x
((Assoc get (lit %repl-print) (Lang get "sql")) (sql-in "SELECT 1 + 2 AS three;\n"))
```
---
```output
┌───────┐
│ three │
│ int32 │
├───────┤
│     3 │
└───────┘
```

### a server's answer is text, and is shown as it is

```x
(sql-repl-print "INSERT 0 1\n")
```
---
```output
INSERT 0 1
```

### no result shows nothing

```x
(do (sql-repl-print (sql-in "-- nothing\n")) (display "after"))
```
---
```output
after
```
