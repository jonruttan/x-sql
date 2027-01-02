; # x-sql -- SQL on x-lang
;
; ## lib/sql/parse.x -- tokens to statements
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; Recursive descent over sql/lex's tokens.  Every reader takes the tokens
; left and answers (tree . tokens-left).  Lowest to highest, the levels of
; an expression are OR, AND, NOT, comparison and IS, ||, + and -, * / // and
; %, and a sign.
;
; A statement, its head the name sql/exec's SqlStatement knows it by:
;   (select ITEMS FROM WHERE ORDER LIMIT OFFSET GROUP HAVING DISTINCT QUALIFY)
;       ITEMS   a list of (EXPR ALIAS), ALIAS nil or text; EXPR may be
;               (unnest ARGS [NAME]), a row for each element of a list, or,
;               with a NAME, range or generate_series, for each value it gives
;               (named NAME EXPR), an argument written name := value
;               (star QUALIFIER [LISTS]), every column, or every column of
;               one table; LISTS, when the star has any, is (EXCLUDES
;               REPLACES RENAMES): EXCLUDES of (QUALIFIER NAME), REPLACES
;               of (EXPR NAME), RENAMES of (QUALIFIER NAME NEW)
;       FROM    nil, or a list: (TABLE ALIAS) first, then a
;               (KIND TABLE ALIAS ON USING) for each table joined to what
;               is before it, KIND inner, left, right, full or cross, ON
;               nil or an expression, and USING nil, the columns of a
;               USING, or the name natural
;       WHERE, HAVING   nil or an expression
;       ORDER   a list of (EXPR DESCENDING NULLS), NULLS nil, first or last
;       LIMIT, OFFSET   nil or an expression
;       GROUP   nil, the name all, or a list of expressions
;       DISTINCT   whether rows that repeat are dropped
;   (create TABLE COLUMNS REPLACE IF-NOT-EXISTS)   COLUMNS a list of
;       (NAME TYPE), or a select statement, whose result the table is
;   (insert TABLE NAMES ROWS)   NAMES nil or the columns named; ROWS a list
;                               of lists of expressions, or a select
;                               statement
;   (update TABLE SETS WHERE)   SETS a list of (COLUMN EXPR)
;   (delete TABLE WHERE)
;   (with TABLES SELECT RECURSIVE)
;                               TABLES a list of (NAME SELECT COLUMNS):
;                               each a table for the ones after it and
;                               for SELECT, COLUMNS the names it gives
;                               its first columns; RECURSIVE whether a
;                               table may read itself
;   (setting NAME VALUE)        a setting of the session given a value,
;                               or its first one again when VALUE is nil
;   (set OP ALL LEFT RIGHT)     OP union, intersect or except, of two select
;                               statements; ALL whether rows that repeat
;                               are kept.  An ORDER BY, LIMIT or OFFSET
;                               after the last statement is the whole's:
;                               the set is then the one table of a SELECT *
;                               that has them.
;   (drop TABLE IF-EXISTS)
;   (attach PATH NAME IF-NOT-EXISTS)     a SQLite file's tables under NAME,
;                                        the file's own name when NAME is nil
;   (detach NAME IF-EXISTS)
;
; A table of a FROM is a name, a select statement in parentheses, or a
; file, (file PATH FORMAT [OPTIONS]): a string, or a call of a function that reads
; one, FORMAT then the format it reads, nil for a string; or a table of a
; SQLite database file, (sqlite PATH TABLE); or a table of an attached
; database, (attached DATABASE TABLE SCHEMA).
;
;   (copy-to SOURCE PATH FORMAT HEADER)   SOURCE a table's name or a select
;                                         statement; FORMAT a name or nil;
;                                         HEADER #t, #f, or unsaid when the
;                                         statement does not say
;   (copy-from TABLE PATH FORMAT)
;
; An expression, its head the name sql/eval's classes know it by:
;   (int N)  (str TEXT)  (bool B)  (null)
;   (col NAME QUALIFIER LOW-NAME LOW-QUALIFIER)   the names as written and
;                                   in lower case; QUALIFIER nil or a table
;   (dec SCALED WIDTH SCALE TEXT)   a number with a point: SCALED its digits
;                                   as an integer, TEXT as it was written
;   (dbl TEXT)                      a number with an exponent, as written
;   (cast E TYPE SHOWN)             SHOWN the type as a heading spells it;
;                                   a type before a string, DATE '2026-11-17',
;                                   is a cast of the string
;   (to-interval E UNIT)            INTERVAL E UNIT: E of the unit, an interval
;   (case WHENS ELSE)               WHENS a list of (CONDITION RESULT), ELSE
;                                   nil or an expression; CASE x WHEN v is
;                                   read as CASE WHEN x = v
;   (in E LIST)  (between E LOW HIGH)
;   (like E PATTERN NEGATED ANY-CASE)
;   NOT IN and NOT BETWEEN are a (not ...) around these
;   (over CALL PARTITION ORDER FRAME BASE)
;                                   a call OVER a window: PARTITION a
;                                   list of expressions, ORDER a list of
;                                   terms as a SELECT's, FRAME nil or
;                                   (MODE LOW HIGH EXCLUDE): MODE rows,
;                                   range or groups; an end unbounded,
;                                   current, or (WAY EXPR), WAY -1 for
;                                   PRECEDING and 1 for FOLLOWING;
;                                   EXCLUDE nil or (GROUP SELF TEXT).
;                                   BASE names a window of the WINDOW
;                                   clause while a statement is read
;                                   and is nil once it is
;   (subquery SELECT)               a select statement in parentheses, for
;                                   its one value
;   (in-query E SELECT)             E IN (select statement)
;   (exists SELECT)
;   (call NAME ARGS DISTINCT [FORM])
;                               ARGS expressions, or one (star ()) in count(*).
;                               FORM, a list starting with a name, marks a
;                               call made from a form of its own, which a
;                               heading spells back: (subscript) value[i],
;                               (slice OPEN-LOW OPEN-HIGH) value[low:high],
;                               (field) (value).name, (struct) a struct in
;                               braces or struct_pack(name := value),
;                               (filter TEST) an aggregate's FILTER
;   (lambda NAMES BODY)     lambda x: body, read only by the function it
;                               is an argument of.  A list comprehension
;                               is the calls DuckDB reads it as.
;   (neg E)  (not E)  (is-null E NEGATED)
;   (and A B)  (or A B)
;   (bin OP A B)            OP a name from sql/words' sql-binary-ops

(module sql/parse)
(import x/type/list)
(import x/type/str)
(import sql/words
  sql-upper sql-lower sql-same-name? sql-binary-ops sql-type-words
  sql-types-unbuilt sql-file-functions)
(import sql/types sql-enum-values-text sql-enum-of sql-type-uses sql-types-resolved)
(import sql/lex sql-tokenize)
(import sql/number sql-decimal-read)

(def %sql-near
  (fn (_ ts)
    (error
      (match
        ((null? ts) "Parser Error: syntax error at end of input")
        ((and (eq? (first (first ts)) (lit op)) (str=? (List second (first ts)) "->"))
          "Binder Error: Deprecated lambda arrow (->) detected. Please transition to the new lambda syntax, i.e.., lambda x, i: x + i, before DuckDB's next release.")
        (#t
          (Str8 str "Parser Error: syntax error at or near \""
                    (List second (first ts)) "\""))))))

; The first token of TS has TAG and TEXT
(def %sql-at?
  (fn (_ ts tag text)
    (if (null? ts) #f
      (if (eq? (first (first ts)) tag)
        (str=? (List second (first ts)) text)
        #f))))
(def %sql-op? (fn (_ ts text) (%sql-at? ts (lit op) text)))
(def %sql-kw? (fn (_ ts text) (%sql-at? ts (lit kw) text)))

; The first token of TS is WORD, reserved or not, in any case
(def %sql-word?
  (fn (_ ts word)
    (if (null? ts) #f
      (if (or (eq? (first (first ts)) (lit kw)) (eq? (first (first ts)) (lit id)))
        (str=? (sql-upper (List second (first ts))) word)
        #f))))

; TS after the words WORDS, or nil when it does not start with them
(def %sql-after
  (fn (self ts words)
    (match
      ((null? words) (pair ts ()))
      ((%sql-word? ts (first words)) (self (rest ts) (rest words)))
      (#t ()))))

; The first token of TS is an operator among OPS
(def %sql-op-in?
  (fn (_ ts ops)
    (if (null? ts) #f
      (if (eq? (first (first ts)) (lit op))
        (List includes? (List second (first ts)) ops)
        #f))))

(def %sql-name?
  (fn (_ ts)
    (if (null? ts) #f
      (or (eq? (first (first ts)) (lit id))
          (eq? (first (first ts)) (lit qid))))))

; The evaluator's name for a binary operator as written
(def %sql-op-name
  (fn (_ text)
    (List second (List find (fn (_ row) (str=? (first row) text)) sql-binary-ops))))

; The digits of TEXT as an integer
(def %sql-digits
  (fn (_ text) (first (sql-decimal-read text))))

; A col node: sql/eval's sql-column-node, made here so that this module
; reads nothing of the evaluator's
(def %sql-col
  (fn (_ name qualifier)
    (list (lit col) name qualifier (sql-lower name)
          (if (null? qualifier) () (sql-lower qualifier)))))

; The functions written with no parentheses
(def %sql-bare-calls (list "current_date" "current_timestamp"))

(def %sql-type-word?
  (fn (_ text)
    (List any? (fn (_ r) (str=? (first r) (sql-upper text))) sql-type-words)))

; The most digits a DECIMAL holds; a constant of more is a DOUBLE
(def %sql-decimal-width 38)

; A number as written, of the kind the lexer says: 1 an integer, 2 one
; with a point or an exponent, 3 hexadecimal
(def %sql-number
  (fn (_ text kind)
    (match
      ((= kind 1) (list (lit int) (%sql-digits text)))
      ((= kind 2)
        (if (or (Str8 includes? "e" text) (Str8 includes? "E" text))
          (list (lit dbl) text)
          (let ((read (sql-decimal-read text)))
            (if (> (List second read) %sql-decimal-width) (list (lit dbl) text)
              (list (lit dec) (first read) (List second read) (List third read) text)))))
      (#t (error (Str8 str "Not implemented Error: the number " text))))))

; One WHEN of a CASE, TS after the word: (CONDITION RESULT), the condition
; a comparison with OPERAND when the CASE has one
(def %sql-when
  (fn (_ operand ts)
    (let ((condition (%sql-expr ts)))
      (if (%sql-kw? (rest condition) "THEN")
        (let ((result (%sql-expr (rest (rest condition)))))
          (pair (list (if (null? operand) (first condition)
                        (list (lit bin) (lit eq) operand (first condition)))
                      (first result))
                (rest result)))
        (%sql-near (rest condition))))))

; The WHENs of a CASE, then its ELSE and its END: ((WHENS ELSE) . tokens)
(def %sql-whens
  (fn (self operand ts)
    (match
      ((%sql-kw? ts "WHEN")
        (let ((one (%sql-when operand (rest ts))))
          (let ((more (self operand (rest one))))
            (pair (list (pair (first one) (first (first more))) (List second (first more)))
                  (rest more)))))
      ((%sql-kw? ts "ELSE")
        (let ((e (%sql-expr (rest ts))))
          (if (%sql-kw? (rest e) "END") (pair (list () (first e)) (rest (rest e)))
            (%sql-near (rest e)))))
      ((%sql-kw? ts "END") (pair (list () ()) (rest ts)))
      (#t (%sql-near ts)))))

; A CASE, TS after the word: an operand unless a WHEN comes first
(def %sql-case
  (fn (_ ts)
    (let ((operand (if (%sql-kw? ts "WHEN") (pair () ts) (%sql-expr ts))))
      (unless (%sql-kw? (rest operand) "WHEN") (%sql-near (rest operand)))
      (let ((whens (%sql-whens (first operand) (rest operand))))
        (pair (pair (lit case) (first whens)) (rest whens))))))

; A whole number in parentheses or two, as a list; nil and TS as it was
; when there is no parenthesis
(def %sql-type-arguments
  (fn (_ ts)
    (if (%sql-op? ts "(")
      (let ((l (%sql-list
                 (fn (_ ts)
                   (if (and (not (null? ts)) (eq? (first (first ts)) (lit num))
                            (= (List third (first ts)) 1))
                     (pair (%sql-digits (List second (first ts)))
                           (rest ts))
                     (%sql-near ts)))
                 (rest ts))))
        (if (%sql-op? (rest l) ")") (pair (first l) (rest (rest l)))
          (%sql-near (rest l))))
      (pair () ts))))

; DuckDB's DECIMAL with no width and scale
(def %sql-decimal-default (list 18 3))

; A type: ((TYPE SHOWN) . tokens-left).  A DECIMAL is (decimal WIDTH SCALE),
; the scale 0 when only a width is written.  A VARCHAR's length says
; nothing.  SHOWN is the name and what was in parentheses after it.
; A type by its name, and WITH TIME ZONE or WITHOUT TIME ZONE after a
; TIMESTAMP
(def %sql-type-plain
  (fn (_ ts)
    (let ((type (%sql-type-named ts)))
      (let ((with (%sql-after (rest type) (list "WITH" "TIME" "ZONE")))
            (without (%sql-after (rest type) (list "WITHOUT" "TIME" "ZONE"))))
        (match
          ((not (eq? (first (first type)) (lit timestamp))) type)
          ((not (null? with))
            (pair (list (lit timestamptz) "TIMESTAMP WITH TIME ZONE") (first with)))
          ((not (null? without)) (pair (first type) (first without)))
          (#t type))))))

; A type of a name that is none of DuckDB's own: one CREATE TYPE may have
; made, which is looked up when the statement runs
(def %sql-type-reference
  (fn (_ ts)
    (let ((name (%sql-name ts)))
      (when (List includes? (sql-upper name) sql-types-unbuilt)
        (error (Str8 append "Not implemented Error: the type " name)))
      (pair (list (list (lit named-type) name) name) (rest ts)))))

(def %sql-type-named
  (fn (_ ts)
    (when (null? ts) (%sql-near ts))
    (let ((row (List find
                 (fn (_ r) (str=? (first r) (sql-upper (List second (first ts)))))
                 sql-type-words))
          (args (%sql-type-arguments (rest ts))))
      (if (null? row) (%sql-type-reference ts)
       (let ((given (first args))
            (shown (Str8 append
                     (if (null? (List third row)) (List second (first ts)) (List third row))
                     (if (null? (first args)) ""
                       (Str8 append "("
                         (Str8 join ", " (List map (fn (_ n) (Str8 str n)) (first args)))
                         ")")))))
        (pair (list (if (eq? (List second row) (lit decimal))
                      (pair (lit decimal)
                        (match ((null? given) %sql-decimal-default)
                               ((null? (rest given)) (list (first given) 0))
                               (#t given)))
                      (List second row))
                    shown)
              (rest args)))))))

; TS after an opening parenthesis: an expression and the parenthesis that
; closes it
(def %sql-closed-expr
  (fn (_ ts)
    (let ((e (%sql-expr ts)))
      (if (%sql-op? (rest e) ")") (pair (first e) (rest (rest e)))
        (%sql-near (rest e))))))

; TS after an opening parenthesis that opens a value: an expression in
; parentheses, or several with commas between, which is the call row of
; them
(def %sql-closed-exprs
  (fn (_ ts)
    (let ((es (%sql-list %sql-expr ts)))
      (match
        ((not (%sql-op? (rest es) ")")) (%sql-near (rest es)))
        ((null? (rest (first es))) (pair (first (first es)) (rest (rest es))))
        (#t (pair (list (lit call) "row" (first es) #f) (rest (rest es))))))))

; A type before a string, DATE '2026-11-17': a cast of the string
(def %sql-typed-string
  (fn (_ ts)
    (let ((type (%sql-type (list (first ts)))))
      (pair (pair (lit cast) (pair (list (lit str) (List second (List second ts)))
                                   (first type)))
            (rest (rest ts))))))

; TIMESTAMP WITH TIME ZONE and a string after it: the type, of several
; words, read first
(def %sql-zoned-string
  (fn (_ ts)
    (let ((type (%sql-type ts)))
      (if (and (not (null? (rest type))) (eq? (first (first (rest type))) (lit str)))
        (pair (pair (lit cast) (pair (list (lit str) (List second (first (rest type))))
                                     (first type)))
              (rest (rest type)))
        (%sql-near (rest type))))))

; INTERVAL and a count, TS after the word: the unit follows
(def %sql-interval
  (fn (_ ts)
    (let ((e (%sql-postfix ts)))
      (if (%sql-name? (rest e))
        (pair (list (lit to-interval) (first e) (List second (first (rest e))))
              (rest (rest e)))
        (%sql-near (rest e))))))

; EXTRACT(part FROM value), TS at the part: date_part of the part's name
; in upper case, as DuckDB heads it
(def %sql-extract
  (fn (_ ts)
    (let ((e (%sql-closed-expr (rest (rest ts)))))
      (pair (list (lit call) "date_part"
                  (list (list (lit str) (sql-upper (List second (first ts)))) (first e))
                  #f)
            (rest e)))))

; CAST(value AS type), TS after the parenthesis
; One field of a STRUCT type: a name and a type
(def %sql-struct-field
  (fn (_ ts)
    (let ((name (%sql-name ts)))
      (let ((type (%sql-type (rest ts))))
        (pair (list name (first type)) (rest type))))))

; A STRUCT's fields, TS after its opening parenthesis: a name and a type
; each
(def %sql-struct-type
  (fn (_ ts)
    (let ((fields (%sql-list %sql-struct-field ts)))
      (if (%sql-op? (rest fields) ")")
        (pair (list (pair (lit struct)
                      (List map (fn (_ f) (list (first f) (first (List second f))))
                                (first fields)))
                    (Str8 append "STRUCT("
                      (Str8 join ", "
                        (List map (fn (_ f) (Str8 append (first f) " " (List second (List second f))))
                                  (first fields)))
                      ")"))
              (rest (rest fields)))
        (%sql-near (rest fields))))))

; One value of an ENUM type, a string
(def %sql-enum-value
  (fn (_ ts)
    (if (and (not (null? ts)) (eq? (first (first ts)) (lit str)))
      (pair (List second (first ts)) (rest ts))
      (%sql-near ts))))

; An ENUM's values, TS at the word.  A heading shows the word as it was
; written.
(def %sql-enum-type
  (fn (_ ts)
    (let ((values (if (%sql-op? (rest (rest ts)) ")") (pair () (List drop 3 ts))
                    (%sql-parenthesized %sql-enum-value (rest ts)))))
      (pair (list (sql-enum-of (first values))
                  (Str8 append (List second (first ts)) (sql-enum-values-text (first values))))
            (rest values)))))

; A type: a STRUCT of fields, an ENUM of values or a type by its name, and [] after it, once
; for each list it is a list of
(def %sql-type
  (fn (_ ts)
    (let ((base (match
                  ((not (%sql-op? (if (null? ts) () (rest ts)) "(")) (%sql-type-plain ts))
                  ((%sql-word? ts "STRUCT") (%sql-struct-type (rest (rest ts))))
                  ((%sql-word? ts "ENUM") (%sql-enum-type ts))
                  (#t (%sql-type-plain ts)))))
      ((fn (self type after)
         (if (and (%sql-op? after "[") (%sql-op? (rest after) "]"))
           (self (list (list (lit list) (first type)) (Str8 append (List second type) "[]"))
                 (rest (rest after)))
           (pair type after)))
       (first base) (rest base)))))

(def %sql-cast
  (fn (_ ts)
    (let ((e (%sql-expr ts)))
      (if (%sql-kw? (rest e) "AS")
        (let ((type (%sql-type (rest (rest e)))))
          (if (%sql-op? (rest type) ")")
            (pair (pair (lit cast) (pair (first e) (first type))) (rest (rest type)))
            (%sql-near (rest type))))
        (%sql-near (rest e))))))

; A select statement in parentheses, TS after the parenthesis, under HEAD:
; subquery or exists
(def %sql-subquery
  (fn (_ head ts)
    (let ((q (%sql-closed-query ts)))
      (pair (list head (first q)) (rest q)))))

; A name: a column, with its table before a point when it has one
(def %sql-column-name
  (fn (_ ts)
    (if (and (%sql-op? (rest ts) ".") (%sql-name? (rest (rest ts))))
      (pair (%sql-col (List second (List third ts)) (List second (first ts)))
            (rest (rest (rest ts))))
      (pair (%sql-col (List second (first ts)) ()) (rest ts)))))

; A form a word opens, when TS starts with one; nil when it does not
(def %sql-word-form
  (fn (_ ts)
    (let ((after (rest ts)) (text (List second (first ts))))
      (match
        ((%sql-kw? ts "CASE") (%sql-case after))
        ((not (eq? (first (first ts)) (lit id))) ())
        ((and (not (null? after)) (eq? (first (first after)) (lit str)))
          (%sql-typed-string ts))
        ((and (%sql-word? ts "TIMESTAMP") (not (null? (%sql-after after (list "WITH" "TIME" "ZONE")))))
          (%sql-zoned-string ts))
        ((and (%sql-word? ts "INTERVAL") (not (null? after))) (%sql-interval after))
        ((and (%sql-word? ts "EXTRACT") (%sql-op? after "(")
              (%sql-name? (rest after)) (%sql-kw? (List drop 3 ts) "FROM"))
          (%sql-extract (rest after)))
        ((and (%sql-word? ts "CAST") (%sql-op? after "(")) (%sql-cast (rest after)))
        ((and (%sql-word? ts "LAMBDA") (%sql-name? after)
              (or (%sql-op? (rest after) ":") (%sql-op? (rest after) ",")))
          (%sql-lambda after))
        ((and (%sql-word? ts "EXISTS") (%sql-op? after "(") (%sql-query? (rest after)))
          (%sql-subquery (lit exists) (rest after)))
        ((and (not (%sql-op? after "(")) (List includes? (sql-lower text) %sql-bare-calls))
          (pair (list (lit call) (sql-lower text) () #f) after))
        (#t ())))))

; A constant, when TS starts with one; nil when it does not
(def %sql-constant
  (fn (_ ts)
    (let ((tok (first ts)))
      (match
        ((eq? (first tok) (lit num))
          (pair (%sql-number (List second tok) (List third tok)) (rest ts)))
        ((eq? (first tok) (lit str)) (pair (list (lit str) (List second tok)) (rest ts)))
        ((%sql-kw? ts "NULL") (pair (list (lit null)) (rest ts)))
        ((%sql-kw? ts "TRUE") (pair (list (lit bool) #t) (rest ts)))
        ((%sql-kw? ts "FALSE") (pair (list (lit bool) #f) (rest ts)))
        (#t ())))))

; A lambda's BODY with a parameter's field, written parameter.field, read
; as the field of the parameter and not as a table's column
(def %sql-param-fields
  (fn (self names e)
    (match
      ((not (pair? e)) e)
      ((and (eq? (first e) (lit col)) (not (null? (List third e)))
            (List any? (fn (_ n) (sql-same-name? n (List third e))) names))
        (list (lit call) "struct_extract"
              (list (%sql-col (List third e) ()) (list (lit str) (List second e)))
              #f (list (lit dotted))))
      (#t (pair (self names (first e)) (self names (rest e)))))))

(def %sql-lambda-node
  (fn (_ names body) (list (lit lambda) names (%sql-param-fields names body))))

; Names with commas between, as (NAMES . tokens-left)
(def %sql-names
  (fn (_ ts) (%sql-list (fn (_ at) (pair (%sql-name at) (rest at))) ts)))

; lambda x: body, or lambda x, i: body, TS after the word
(def %sql-lambda
  (fn (_ ts)
    (let ((names (%sql-names ts)))
      (if (%sql-op? (rest names) ":")
        (let ((body (%sql-expr (rest (rest names)))))
          (pair (%sql-lambda-node (first names) (first body)) (rest body)))
        (%sql-near (rest names))))))

; [E for NAMES in SOURCE if TEST] as DuckDB reads it: list_apply of the
; lambda over the source, and with a test, of the result of each element
; the test is true of, the two held together in a struct until then
(def %sql-comprehended
  (fn (_ e names source test)
    (let ((applied (fn (_ l by) (list (lit call) "list_apply" (list l by) #f)))
          (field (fn (_ name)
                   (list (lit lambda) (list "elem")
                     (list (lit call) "struct_extract"
                           (list (%sql-col "elem" ()) (list (lit str) name)) #f)))))
      (if (null? test) (applied source (%sql-lambda-node names e))
        (applied
          (list (lit call) "list_filter"
                (list (applied source
                        (%sql-lambda-node names
                          (list (lit call) "struct_pack"
                                (list (list (lit str) "filter") test (list (lit str) "result") e)
                                #f (list (lit struct)))))
                      (field "filter"))
                #f)
          (field "result"))))))

; A list comprehension, E read and TS after its FOR
(def %sql-comprehension
  (fn (_ e ts)
    (let ((names (%sql-names ts)))
      (unless (%sql-kw? (rest names) "IN") (%sql-near (rest names)))
      (let ((source (%sql-concat (rest (rest names)))))
        (let ((test (if (%sql-word? (rest source) "IF") (%sql-expr (rest (rest source))) ())))
          (let ((after (if (null? test) (rest source) (rest test))))
            (unless (%sql-op? after "]") (%sql-near after))
            (pair (%sql-comprehended e (first names) (first source)
                                     (if (null? test) () (first test)))
                  (rest after))))))))

; A list written in brackets, TS after the opening one: the call
; list_value of its elements, or a comprehension
(def %sql-list-literal
  (fn (_ ts)
    (if (%sql-op? ts "]") (pair (list (lit call) "list_value" () #f) (rest ts))
      (let ((items (%sql-list %sql-expr ts)))
        (match
          ((%sql-op? (rest items) "]")
            (pair (list (lit call) "list_value" (first items) #f) (rest (rest items))))
          ((and (%sql-word? (rest items) "FOR") (null? (rest (first items))))
            (%sql-comprehension (first (first items)) (rest (rest items))))
          (#t (%sql-near (rest items))))))))

; One field of a struct in braces, 'name': value, as (NAME-NODE EXPR)
(def %sql-struct-entry
  (fn (_ ts)
    (if (and (not (null? ts))
             (or (eq? (first (first ts)) (lit str)) (%sql-name? ts))
             (%sql-op? (rest ts) ":"))
      (let ((e (%sql-expr (rest (rest ts)))))
        (pair (list (list (lit str) (List second (first ts))) (first e)) (rest e)))
      (%sql-near ts))))

; One argument of struct_pack, name := value, as (NAME-NODE EXPR)
(def %sql-struct-named
  (fn (_ ts)
    (if (and (%sql-name? ts) (%sql-op? (rest ts) ":") (%sql-op? (List drop 2 ts) "="))
      (let ((e (%sql-expr (List drop 3 ts))))
        (pair (list (list (lit str) (List second (first ts))) (first e)) (rest e)))
      (%sql-near ts))))

; A struct, TS after what opens it: the call struct_pack of each field's
; name and value in turn, marked as the form it is spelled back in
(def %sql-struct-node
  (fn (_ read ts close)
    (let ((entries (%sql-list read ts)))
      (if (%sql-op? (rest entries) close)
        (pair (list (lit call) "struct_pack" (List flat-map (fn (_ e) e) (first entries))
                    #f (list (lit struct)))
              (rest (rest entries)))
        (%sql-near (rest entries))))))

; What is in brackets after a value, TS after the opening one: a place,
; value[i], or a run, value[low:high] or value[low:high:step], either end
; of which may be left out.  A place is the call array_extract and a run
; list_slice, each marked as its form; an end left out is a NULL the mark
; tells from one that was written.
(def %sql-subscript
  (fn (_ left ts)
    (let ((low (if (%sql-op? ts ":") (pair () ts) (%sql-expr ts))))
      (match
        ((and (%sql-op? (rest low) "]") (not (null? (first low))))
          (pair (list (lit call) "array_extract" (list left (first low)) #f
                      (list (lit subscript)))
                (rest (rest low))))
        ((%sql-op? (rest low) ":")
          (let ((after (rest (rest low))))
            (let ((high (if (or (%sql-op? after "]") (%sql-op? after ":")) (pair () after)
                          (%sql-expr after))))
              (let ((step (if (%sql-op? (rest high) ":") (%sql-expr (rest (rest high)))
                            (pair () (rest high)))))
                (if (%sql-op? (rest step) "]")
                  (pair (list (lit call) "list_slice"
                              (List append
                                (list left
                                      (if (null? (first low)) (list (lit null)) (first low))
                                      (if (null? (first high)) (list (lit null)) (first high)))
                                (if (null? (first step)) () (list (first step))))
                              #f
                              (list (lit slice) (null? (first low)) (null? (first high))))
                        (rest (rest step)))
                  (%sql-near (rest step)))))))
        (#t (%sql-near (rest low)))))))

; What an expression is made of: a constant, a form a word opens, a list
; in brackets, a struct in braces, what is in parentheses, a call, or a
; column
(def %sql-primary
  (fn (_ ts)
    (when (null? ts) (%sql-near ts))
    (let ((constant (%sql-constant ts)))
      (if (not (null? constant)) constant
        (let ((form (%sql-word-form ts)))
          (match
            ((not (null? form)) form)
            ((and (%sql-op? ts "(") (%sql-query? (rest ts)))
              (%sql-subquery (lit subquery) (rest ts)))
            ((%sql-op? ts "(") (%sql-closed-exprs (rest ts)))
            ((%sql-op? ts "[") (%sql-list-literal (rest ts)))
            ((%sql-op? ts "{") (%sql-struct-node %sql-struct-entry (rest ts) "}"))
            ((and (%sql-word? ts "STRUCT_PACK") (%sql-op? (rest ts) "(")
                  (not (%sql-op? (List drop 2 ts) ")")))
              (%sql-struct-node %sql-struct-named (List drop 2 ts) ")"))
            ((and (or (eq? (first (first ts)) (lit id)) (%sql-kw? ts "LEFT") (%sql-kw? ts "RIGHT")
                      (%sql-kw? ts "ROW"))
                  (%sql-op? (rest ts) "("))
              (%sql-windowed
                (%sql-filtered
                  (%sql-unnest-call (%sql-call (List second (first ts)) (rest (rest ts)))))))
            ((%sql-name? ts) (%sql-column-name ts))
            (#t (%sql-near ts))))))))

; One end of a frame: UNBOUNDED PRECEDING or FOLLOWING, CURRENT ROW, or an
; expression and PRECEDING or FOLLOWING, as (END . tokens-left)
(def %sql-frame-end
  (fn (_ ts)
    (match
      ((not (null? (%sql-after ts (list "UNBOUNDED" "PRECEDING"))))
        (pair (lit unbounded) (rest (rest ts))))
      ((not (null? (%sql-after ts (list "UNBOUNDED" "FOLLOWING"))))
        (pair (lit unbounded) (rest (rest ts))))
      ((not (null? (%sql-after ts (list "CURRENT" "ROW"))))
        (pair (lit current) (rest (rest ts))))
      (#t
        (let ((e (%sql-expr ts)))
          (match
            ((%sql-word? (rest e) "PRECEDING") (pair (list -1 (first e)) (rest (rest e))))
            ((%sql-word? (rest e) "FOLLOWING") (pair (list 1 (first e)) (rest (rest e))))
            (#t (%sql-near (rest e)))))))))

; What a frame leaves out, by the words after EXCLUDE: (GROUP SELF TEXT),
; GROUP whether the row's peers go, SELF whether the row stays, TEXT the
; words for a heading
(def %sql-excludes
  (list (list (list "CURRENT" "ROW") (list #f #f "CURRENT ROW"))
        (list (list "GROUP") (list #t #f "GROUP"))
        (list (list "TIES") (list #t #t "TIES"))
        (list (list "NO" "OTHERS") ())))

; EXCLUDE's words at TS, as (EXCLUDE . tokens-left)
(def %sql-exclude
  (fn (_ ts)
    (let ((row (List find (fn (_ r) (not (null? (%sql-after ts (first r))))) %sql-excludes)))
      (if (null? row) (%sql-near ts)
        (pair (List second row) (first (%sql-after ts (first row))))))))

; A window's frame of the kind MODE, TS after its word: BETWEEN two ends,
; or one end, the other then the current row; then EXCLUDE
(def %sql-frame
  (fn (_ mode ts)
    (let ((ends (if (%sql-kw? ts "BETWEEN")
                  (let ((low (%sql-frame-end (rest ts))))
                    (if (%sql-kw? (rest low) "AND")
                      (let ((high (%sql-frame-end (rest (rest low)))))
                        (pair (list (first low) (first high)) (rest high)))
                      (%sql-near (rest low))))
                  (let ((low (%sql-frame-end ts)))
                    (pair (list (first low) (lit current)) (rest low))))))
      (let ((exclude (%sql-clause (list "EXCLUDE") %sql-exclude (rest ends))))
        (pair (%sql-frame-node mode (first ends) (first exclude)) (rest exclude))))))

; (MODE LOW HIGH EXCLUDE), or nil for the frame a window has when none is
; written
(def %sql-frame-node
  (fn (_ mode ends exclude)
    (if (and (eq? mode (lit range)) (eq? (first ends) (lit unbounded))
             (eq? (List second ends) (lit current)) (null? exclude))
      ()
      (list mode (first ends) (List second ends) exclude))))

(def %sql-frame-words
  (list (pair "ROWS" (lit rows)) (pair "RANGE" (lit range)) (pair "GROUPS" (lit groups))))

; The frame at TS, nil when none is written, as (FRAME . tokens-left)
(def %sql-framed
  (fn (_ ts)
    (let ((word (List find (fn (_ w) (%sql-word? ts (first w))) %sql-frame-words)))
      (if (null? word) (pair () ts) (%sql-frame (rest word) (rest ts))))))

; The name of the window a definition starts from, at TS, or nil
(def %sql-window-base
  (fn (_ ts)
    (if (and (%sql-name? ts) (not (%sql-word? ts "PARTITION"))
             (null? (List find (fn (_ w) (%sql-word? ts (first w))) %sql-frame-words)))
      (List second (first ts))
      ())))

; A window, TS after its opening parenthesis: the name of another, PARTITION
; BY, ORDER BY and a frame, each or none, as
; ((PARTITION ORDER FRAME BASE) . tokens-left)
(def %sql-window
  (fn (_ ts)
    (let ((base (%sql-window-base ts)))
      (let ((partition (%sql-clause (list "PARTITION" "BY")
                         (fn (_ ts) (%sql-list %sql-expr ts))
                         (if (null? base) ts (rest ts)))))
        (let ((order (%sql-clause (list "ORDER" "BY") %sql-order (rest partition))))
          (let ((frame (%sql-framed (rest order))))
            (if (%sql-op? (rest frame) ")")
              (pair (list (first partition) (first order) (first frame) base)
                    (rest (rest frame)))
              (%sql-near (rest frame)))))))))

; A call just read, as it is, or with the FILTER that follows it, whose
; WHERE may be left out
(def %sql-filtered
  (fn (_ call)
    (let ((ts (rest call)))
      (if (not (and (%sql-word? ts "FILTER") (%sql-op? (rest ts) "("))) call
        (do (when (eq? (first (first call)) (lit unnest))
              (error "Invalid Input Error: \"DISTINCT\", \"FILTER\", and \"ORDER BY\" are not applicable to \"UNNEST\""))
            (let ((after (rest (rest ts))))
              (let ((test (%sql-expr (if (%sql-kw? after "WHERE") (rest after) after))))
                (if (%sql-op? (rest test) ")")
                  (pair (List append (first call) (list (list (lit filter) (first test))))
                        (rest (rest test)))
                  (%sql-near (rest test))))))))))

; A call just read, as it is, or OVER the window that follows it: one
; written out, or one a WINDOW clause names
(def %sql-windowed
  (fn (_ call)
    (match
      ((not (%sql-word? (rest call) "OVER")) call)
      ((%sql-op? (rest (rest call)) "(")
        (let ((window (%sql-window (rest (rest (rest call))))))
          (pair (pair (lit over) (pair (first call) (first window))) (rest window))))
      ((%sql-name? (rest (rest call)))
        (pair (list (lit over) (first call) () () () (List second (first (rest (rest call)))))
              (rest (rest (rest call)))))
      (#t call))))

; One definition of a WINDOW clause, name AS ( window ), as
; ((NAME PARTITION ORDER FRAME BASE) . tokens-left)
(def %sql-window-def
  (fn (_ ts)
    (if (and (%sql-name? ts) (%sql-kw? (rest ts) "AS") (%sql-op? (rest (rest ts)) "("))
      (let ((window (%sql-window (rest (rest (rest ts))))))
        (pair (pair (List second (first ts)) (first window)) (rest window)))
      (%sql-near ts))))

; The definition NAME has among DEFS, or the error of none
(def %sql-window-named
  (fn (_ name defs)
    (let ((found (List find (fn (_ d) (sql-same-name? (first d) name)) defs)))
      (if (null? found) (error (Str8 str "Parser Error: window \"" name "\" does not exist"))
        (rest found)))))

; (PARTITION ORDER FRAME BASE) with its base window among DEFS read in: the
; base's partition, its order or this one's when it has none, and this
; one's frame or the base's
(def %sql-window-merged
  (fn (_ window defs)
    (if (null? (List ref 3 window)) window
      (let ((base (%sql-window-named (List ref 3 window) defs)))
        (list (first base)
              (if (null? (List second base)) (List second window) (List second base))
              (if (null? (List third window)) (List third base) (List third window))
              ())))))

; A WINDOW clause's definitions, each with the ones before it read in
(def %sql-window-defs
  (fn (_ ts)
    (let ((read (%sql-list %sql-window-def ts)))
      (pair
        (List reverse
          (List fold
            (fn (_ defs d)
              (when (not (null? (List find (fn (_ o) (sql-same-name? (first o) (first d))) defs)))
                (error (Str8 str "Parser Error: window \"" (first d) "\" is already defined")))
              (pair (pair (first d) (%sql-window-merged (rest d) defs)) defs))
            () (first read)))
        (rest read)))))

; TREE with every over node that names a window given that window's
; clauses, from DEFS
(def %sql-windows-named
  (fn (self tree defs)
    (match
      ((not (pair? tree)) tree)
      ((and (eq? (first tree) (lit over)) (not (null? (List ref 5 tree))))
        (pair (lit over)
          (pair (self (List second tree) defs)
                (%sql-window-merged (rest (rest tree)) defs))))
      (#t (pair (self (first tree) defs) (self (rest tree) defs))))))

; One argument of a call: an expression, or name := value, which is
; (named NAME EXPR), as ((NODE) . tokens-left)
(def %sql-argument
  (fn (_ ts)
    (if (and (%sql-name? ts) (%sql-op? (rest ts) ":") (%sql-op? (List drop 2 ts) "="))
      (let ((e (%sql-expr (List drop 3 ts))))
        (pair (list (lit named) (List second (first ts)) (first e)) (rest e)))
      (%sql-expr ts))))

; A call's arguments, TS after its opening parenthesis: none, a star, or
; expressions, after DISTINCT or not and before an ORDER BY or not, whose
; terms are the form (order TERMS) after them
(def %sql-call
  (fn (_ name ts)
    (match
      ((%sql-op? ts ")") (pair (list (lit call) name () #f) (rest ts)))
      ((and (%sql-op? ts "*") (%sql-op? (rest ts) ")"))
        (pair (list (lit call) name (list (list (lit star) ())) #f)
              (rest (rest ts))))
      (#t
        (let ((distinct (%sql-kw? ts "DISTINCT")))
          (let ((args (%sql-list %sql-argument (if distinct (rest ts) ts))))
            (let ((order (%sql-clause (list "ORDER" "BY") %sql-order (rest args))))
              (if (%sql-op? (rest order) ")")
                (pair (pair (lit call)
                        (pair name
                          (pair (first args)
                            (pair distinct
                              (if (null? (first order)) ()
                                (list (list (lit order) (first order))))))))
                      (rest (rest order)))
                (%sql-near (rest order))))))))))

; A call read at PARSED, made the unnest node when it is one of unnest
(def %sql-unnest-call
  (fn (_ parsed)
    (let ((call (first parsed)))
      (if (and (sql-same-name? (List second call) "unnest") (not (List ref 3 call)))
        (pair (list (lit unnest) (List third call)) (rest parsed))
        parsed))))

; A primary and what is written after it: a cast with ::, a place or a
; run in brackets, a field after a point, and AT TIME ZONE, which is the
; function timezone of the zone and the value
(def %sql-postfix
  (fn (_ ts)
    (let ((e (%sql-primary ts)))
      ((fn (self left ts)
         (let ((zoned (%sql-after ts (list "AT" "TIME" "ZONE"))))
           (match
             ((%sql-op? ts "::")
               (let ((type (%sql-type (rest ts))))
                 (self (pair (lit cast) (pair left (first type))) (rest type))))
             ((%sql-op? ts "[")
               (let ((sub (%sql-subscript left (rest ts))))
                 (self (first sub) (rest sub))))
             ((and (%sql-op? ts ".") (%sql-name? (rest ts)))
               (self (list (lit call) "struct_extract"
                           (list left (list (lit str) (List second (List second ts))))
                           #f (list (lit field)))
                     (List drop 2 ts)))
             ((not (null? zoned))
               (let ((zone (%sql-primary (first zoned))))
                 (self (list (lit call) "timezone" (list (first zone) left) #f) (rest zone))))
             (#t (pair left ts)))))
       (first e) (rest e)))))

; A constant with a minus before it: the constant, so the least INTEGER is
; one and -1.5 is headed as written
(def %sql-negated
  (fn (_ e)
    (match
      ((eq? (first e) (lit int)) (list (lit int) (- 0 (List second e))))
      ((eq? (first e) (lit dec))
        (list (lit dec) (- 0 (List second e)) (List third e) (List ref 3 e)
              (Str8 append "-" (List ref 4 e))))
      ((eq? (first e) (lit dbl)) (list (lit dbl) (Str8 append "-" (List second e))))
      (#t (list (lit neg) e)))))

; A sign
(def %sql-unary
  (fn (self ts)
    (match
      ((%sql-op? ts "-")
        (let ((r (self (rest ts))))
          (pair (%sql-negated (first r)) (rest r))))
      ((%sql-op? ts "+") (self (rest ts)))
      (#t (%sql-postfix ts)))))

; Operands NEXT reads, joined left to right by the operators OPS
(def %sql-binary
  (fn (_ next ops ts)
    (let ((l (next ts)))
      ((fn (self left ts)
         (if (%sql-op-in? ts ops)
           (let ((r (next (rest ts))))
             (self (list (lit bin) (%sql-op-name (List second (first ts)))
                         left (first r))
                   (rest r)))
           (pair left ts)))
       (first l) (rest l)))))

(def %sql-mul (fn (_ ts) (%sql-binary %sql-unary (list "*" "/" "//" "%") ts)))
(def %sql-add (fn (_ ts) (%sql-binary %sql-mul (list "+" "-") ts)))
(def %sql-concat (fn (_ ts) (%sql-binary %sql-add (list "||" "&&" "@>" "<@") ts)))

(def %sql-compare-ops (list "=" "==" "<>" "!=" "<" "<=" ">" ">="))

; The words that test a value against others, each of which NOT may come
; before
(def %sql-membership-words (list "IN" "BETWEEN" "LIKE" "ILIKE"))

(def %sql-membership?
  (fn (_ ts)
    (let ((at (if (%sql-kw? ts "NOT") (rest ts) ts)))
      (List any? (fn (_ word) (%sql-kw? at word)) %sql-membership-words))))

; LEFT [NOT] IN (list), [NOT] BETWEEN low AND high, or [NOT] LIKE pattern,
; TS at the NOT or the word
(def %sql-membership
  (fn (_ left ts)
    (let ((negated (%sql-kw? ts "NOT")))
      (let ((at (if negated (rest ts) ts)))
        (let ((wrap (fn (_ node) (if negated (list (lit not) node) node))))
          (match
            ((and (%sql-kw? at "IN") (%sql-op? (rest at) "(")
                  (%sql-query? (rest (rest at))))
              (let ((q (%sql-closed-query (rest (rest at)))))
                (pair (wrap (list (lit in-query) left (first q))) (rest q))))
            ((%sql-kw? at "IN")
              (let ((l (%sql-parenthesized %sql-expr (rest at))))
                (pair (wrap (list (lit in) left (first l))) (rest l))))
            ((%sql-kw? at "BETWEEN")
              (let ((low (%sql-concat (rest at))))
                (if (%sql-kw? (rest low) "AND")
                  (let ((high (%sql-concat (rest (rest low)))))
                    (pair (wrap (list (lit between) left (first low) (first high)))
                          (rest high)))
                  (%sql-near (rest low)))))
            (#t
              (let ((pattern (%sql-concat (rest at))))
                (pair (list (lit like) left (first pattern) negated (%sql-kw? at "ILIKE"))
                      (rest pattern))))))))))

(def %sql-compare
  (fn (_ ts)
    (let ((l (%sql-concat ts)))
      ((fn (self left ts)
         (match
           ((%sql-op-in? ts %sql-compare-ops)
             (let ((r (%sql-concat (rest ts))))
               (self (list (lit bin) (%sql-op-name (List second (first ts)))
                           left (first r))
                     (rest r))))
           ((%sql-membership? ts)
             (let ((r (%sql-membership left ts)))
               (self (first r) (rest r))))
           ((%sql-kw? ts "IS")
             (let ((negated (%sql-kw? (rest ts) "NOT")))
               (let ((after (if negated (rest (rest ts)) (rest ts))))
                 (if (%sql-kw? after "NULL")
                   (self (list (lit is-null) left negated) (rest after))
                   (%sql-near after)))))
           (#t (pair left ts))))
       (first l) (rest l)))))

(def %sql-not
  (fn (self ts)
    (if (%sql-kw? ts "NOT")
      (let ((r (self (rest ts))))
        (pair (list (lit not) (first r)) (rest r)))
      (%sql-compare ts))))

; Operands NEXT reads, joined left to right by the keyword WORD into HEAD
; nodes
(def %sql-logical
  (fn (_ next word head ts)
    (let ((l (next ts)))
      ((fn (self left ts)
         (if (%sql-kw? ts word)
           (let ((r (next (rest ts))))
             (self (list head left (first r)) (rest r)))
           (pair left ts)))
       (first l) (rest l)))))

(def %sql-and (fn (_ ts) (%sql-logical %sql-not "AND" (lit and) ts)))
(def %sql-expr (fn (_ ts) (%sql-logical %sql-and "OR" (lit or) ts)))

; A column's name in a star's list: (QUALIFIER NAME), QUALIFIER nil when
; none is written
(def %sql-star-name
  (fn (_ ts)
    (let ((name (%sql-name ts)))
      (if (and (%sql-op? (rest ts) ".") (%sql-name? (rest (rest ts))))
        (pair (list name (%sql-name (rest (rest ts)))) (rest (rest (rest ts))))
        (pair (list () name) (rest ts))))))

; One entry of a star's REPLACE: expression AS column, as (EXPR NAME)
(def %sql-star-replace
  (fn (_ ts)
    (let ((e (%sql-expr ts)))
      (if (%sql-kw? (rest e) "AS")
        (pair (list (first e) (%sql-name (rest (rest e))))
              (rest (rest (rest e))))
        (%sql-near (rest e))))))

; One entry of a star's RENAME: column AS name, as (QUALIFIER NAME NEW)
(def %sql-star-rename
  (fn (_ ts)
    (let ((from (%sql-star-name ts)))
      (if (%sql-kw? (rest from) "AS")
        (pair (list (first (first from)) (List second (first from))
                    (%sql-name (rest (rest from))))
              (rest (rest (rest from))))
        (%sql-near (rest from))))))

; What READ reads at TS: a parenthesised list of them, or one alone
(def %sql-star-list
  (fn (_ read ts)
    (if (%sql-op? ts "(")
      (let ((l (%sql-list read (rest ts))))
        (if (%sql-op? (rest l) ")") (pair (first l) (rest (rest l)))
          (%sql-near (rest l))))
      (let ((one (read ts))) (pair (list (first one)) (rest one))))))

; A list of a star names no column twice
(def %sql-star-distinct
  (fn (self names seen word)
    (unless (null? names)
      (if (List any? (fn (_ s) (sql-same-name? s (first names))) seen)
        (error (Str8 str "Parser Error: Duplicate entry \"" (first names)
                         "\" in " word " list"))
        (self (rest names) (pair (first names) seen) word)))))

; No column is in two lists of a star.  MARK is what stands around the
; name in the message, which DuckDB writes twice for one pair of lists.
(def %sql-star-apart
  (fn (_ a b words mark)
    (let ((both (List find
                  (fn (_ n) (List any? (fn (_ m) (sql-same-name? m n)) b)) a)))
      (unless (null? both)
        (error (Str8 str "Parser Error: Column " mark both mark
                         " cannot occur in both " words " list"))))))

; The names a star's list gives with no qualifier
(def %sql-star-plain
  (fn (_ entries)
    (List map (fn (_ e) (List second e))
              (List filter (fn (_ e) (null? (first e))) entries))))

; TS starts a star's EXCLUDE: the word, or EXCEPT before a column's name
(def %sql-star-exclude?
  (fn (_ ts)
    (or (%sql-word? ts "EXCLUDE")
        (and (%sql-word? ts "EXCEPT")
             (or (%sql-name? (rest ts))
                 (and (%sql-op? (rest ts) "(") (%sql-name? (rest (rest ts)))))))))

; What follows a star: EXCLUDE, REPLACE and RENAME, in that order, each
; optional.  Nil when there is none of them, else a list holding
; (EXCLUDES REPLACES RENAMES).
(def %sql-star-lists
  (fn (_ ts)
    (let ((ex (if (%sql-star-exclude? ts)
                (%sql-star-list %sql-star-name (rest ts))
                (pair () ts))))
      (let ((rp (if (%sql-word? (rest ex) "REPLACE")
                  (%sql-star-list %sql-star-replace (rest (rest ex)))
                  (pair () (rest ex)))))
        (let ((rn (if (%sql-word? (rest rp) "RENAME")
                    (%sql-star-list %sql-star-rename (rest (rest rp)))
                    (pair () (rest rp)))))
          (let ((excluded (%sql-star-plain (first ex)))
                (replaced (List map (fn (_ r) (List second r)) (first rp)))
                (renamed (%sql-star-plain (first rn))))
            (%sql-star-distinct excluded () "EXCLUDE")
            (%sql-star-distinct replaced () "REPLACE")
            (%sql-star-apart excluded replaced "EXCLUDE and REPLACE" "\"\"")
            (%sql-star-apart excluded renamed "EXCLUDE and RENAME" "\"")
            (%sql-star-apart replaced renamed "REPLACE and RENAME" "\"")
            (pair (if (and (null? (first ex)) (null? (first rp)) (null? (first rn))) ()
                    (list (list (first ex) (first rp) (first rn))))
                  (rest rn))))))))

; A star's item, TS after the star, QUALIFIER the table it is of or nil
(def %sql-star-item
  (fn (_ qualifier ts)
    (let ((lists (%sql-star-lists ts)))
      (pair (list (pair (lit star) (pair qualifier (first lists))) ())
            (rest lists)))))

; An expression and its alias: after AS, or a bare name
(def %sql-item
  (fn (_ ts)
    (match
      ((%sql-op? ts "*") (%sql-star-item () (rest ts)))
      ((and (%sql-name? ts) (%sql-op? (rest ts) ".")
            (%sql-op? (rest (rest ts)) "*"))
        (%sql-star-item (List second (first ts)) (rest (rest (rest ts)))))
      (#t (%sql-aliased ts)))))

(def %sql-aliased
  (fn (_ ts)
    (let ((e (%sql-expr ts)))
      (match
        ((%sql-kw? (rest e) "AS")
          (let ((after (rest (rest e))))
            (if (%sql-name? after)
              (pair (list (first e) (List second (first after))) (rest after))
              (%sql-near after))))
        ((%sql-name? (rest e))
          (pair (list (first e) (List second (first (rest e))))
                (rest (rest e))))
        (#t (pair (list (first e) ()) (rest e)))))))

; The clauses a SELECT takes that are not read yet
(def %sql-unread ())

(def %sql-refuse-unread
  (fn (_ ts)
    (when (if (null? ts) #f
            (if (eq? (first (first ts)) (lit kw))
              (List includes? (List second (first ts)) %sql-unread)
              #f))
      (error (Str8 str "Not implemented Error: " (List second (first ts)))))))

(def %sql-name
  (fn (_ ts)
    (if (%sql-name? ts) (List second (first ts)) (%sql-near ts))))

; TS starts a select statement
(def %sql-query?
  (fn (_ ts) (or (%sql-kw? ts "SELECT") (%sql-kw? ts "FROM") (%sql-kw? ts "WITH")
                 (%sql-word? ts "VALUES"))))

; A select statement and the parenthesis that closes it, TS after the one
; that opened it
(def %sql-closed-query
  (fn (_ ts)
    (let ((q (%sql-query ts)))
      (if (%sql-op? (rest q) ")") (pair (first q) (rest (rest q)))
        (%sql-near (rest q))))))

; The functions that are a table of the numbers or the moments they give
(def %sql-range-functions (list "range" "generate_series"))

; A call of one of %sql-range-functions, TS at its name, as
; ((unnest ARGS NAME) . tokens-left)
(def %sql-range-table
  (fn (_ ts)
    (let ((name (sql-lower (List second (first ts)))))
      (let ((call (%sql-call name (rest (rest ts)))))
        (pair (list (lit unnest) (List third (first call)) name) (rest call))))))

; What a FROM names: a table, a select statement in parentheses, or rows
; after VALUES, as (TABLE . tokens-left)
(def %sql-table
  (fn (_ ts)
    (match
      ((and (%sql-op? ts "(") (%sql-query? (rest ts))) (%sql-closed-query (rest ts)))
      ((and (not (null? ts)) (eq? (first (first ts)) (lit str)))
        (pair (list (lit file) (List second (first ts)) ()) (rest ts)))
      ((%sql-file-call? ts) (%sql-file-call ts))
      ((%sql-sqlite-call? ts)
        (pair (list (lit sqlite) (List second (List third ts)) (List second (List ref 4 ts)))
              (List drop 6 ts)))
      ((%sql-word? ts "VALUES") (%sql-values (rest ts)))
      ((and (%sql-word? ts "UNNEST") (%sql-op? (rest ts) "("))
        (%sql-unnest-call (%sql-call "unnest" (rest (rest ts)))))
      ((and (%sql-op? (rest ts) "(")
            (List any? (fn (_ name) (%sql-word? ts (sql-upper name))) %sql-range-functions))
        (%sql-range-table ts))
      ((and (%sql-name? ts) (%sql-op? (rest ts) ".") (%sql-name? (List drop 2 ts)))
        (%sql-attached-table ts))
      (#t (pair (%sql-name ts) (rest ts))))))

; A table of an attached database, TS at the database's name: database.table
; or database.schema.table, as ((attached DATABASE TABLE SCHEMA) .
; tokens-left), SCHEMA nil when none is written
(def %sql-attached-table
  (fn (_ ts)
    (let ((after (List drop 3 ts)))
      (if (and (%sql-op? after ".") (%sql-name? (rest after)))
        (pair (list (lit attached) (List second (first ts)) (List second (List second after))
                    (List second (List third ts)))
              (List drop 2 after))
        (pair (list (lit attached) (List second (first ts)) (List second (List third ts)) ())
              after)))))

(def %sql-file-function
  (fn (_ name)
    (List find (fn (_ row) (str=? (first row) (sql-lower name))) sql-file-functions)))

; TS starts with sqlite_scan('file', 'table')
(def %sql-sqlite-call?
  (fn (_ ts)
    (and (>= (List length ts) 6) (eq? (first (first ts)) (lit id))
         (sql-same-name? (List second (first ts)) "sqlite_scan")
         (%sql-op? (rest ts) "(") (eq? (first (List third ts)) (lit str))
         (%sql-op? (List drop 3 ts) ",") (eq? (first (List ref 4 ts)) (lit str))
         (%sql-op? (List drop 5 ts) ")"))))

; TS starts with a function that reads a file, a string first in its
; parentheses
(def %sql-file-call?
  (fn (_ ts)
    (and (>= (List length ts) 4) (eq? (first (first ts)) (lit id))
         (not (null? (%sql-file-function (List second (first ts)))))
         (%sql-op? (rest ts) "(") (eq? (first (List third ts)) (lit str))
         (or (%sql-op? (List drop 3 ts) ")") (%sql-op? (List drop 3 ts) ",")))))

; TS after the mark that gives an option its value, = or :=; nil when TS
; does not start with one
(def %sql-after-gives
  (fn (_ ts)
    (match
      ((%sql-op? ts "=") (rest ts))
      ((and (%sql-op? ts ":") (%sql-op? (rest ts) "=")) (rest (rest ts)))
      (#t ()))))

; One option of a function that reads a file, name = value or name :=
; value, as ((NAME EXPR) . tokens-left), the name in lower case
(def %sql-file-option
  (fn (_ ts)
    (let ((after (if (or (null? ts)
                         (not (List includes? (first (first ts)) (list (lit id) (lit kw)))))
                   ()
                   (%sql-after-gives (rest ts)))))
      (if (null? after) (%sql-near ts)
        (let ((e (%sql-expr after)))
          (pair (list (sql-lower (List second (first ts))) (first e)) (rest e)))))))

; A call of a function that reads a file, TS at its name, as the file
; node with its options
(def %sql-file-call
  (fn (_ ts)
    (let ((options (if (%sql-op? (List drop 3 ts) ",")
                     (%sql-list %sql-file-option (List drop 4 ts))
                     (pair () (List drop 3 ts)))))
      (if (%sql-op? (rest options) ")")
        (pair (list (lit file) (List second (List third ts))
                    (List second (%sql-file-function (List second (first ts))))
                    (first options))
              (rest (rest options)))
        (%sql-near (rest options))))))

; A table and its alias, after AS or bare
(def %sql-source
  (fn (_ ts)
    (let ((named (%sql-table ts)))
      (%sql-aliased-source (first named) (rest named)))))

(def %sql-aliased-source
  (fn (_ table after)
    (match
      ((%sql-kw? after "AS")
        (%sql-source-columns table (%sql-name (rest after)) (rest (rest after))))
      ((%sql-name? after)
        (%sql-source-columns table (List second (first after)) (rest after)))
      (#t (pair (list table ()) after)))))

; A table under its ALIAS, and the names the alias gives its columns when
; they follow in parentheses: the table is then (renamed TABLE NAMES)
(def %sql-source-columns
  (fn (_ table alias after)
    (if (%sql-op? after "(")
      (let ((names (%sql-list (fn (_ ts) (pair (%sql-name ts) (rest ts))) (rest after))))
        (if (%sql-op? (rest names) ")")
          (pair (list (list (lit renamed) table (first names)) alias) (rest (rest names)))
          (%sql-near (rest names))))
      (pair (list table alias) after))))

; The kind of join TS starts with and the tokens after its JOIN, or nil:
; JOIN alone is an inner one, and OUTER after LEFT, RIGHT or FULL says
; nothing more
(def %sql-join-kind
  (fn (_ ts)
    (let ((row (List find (fn (_ r) (%sql-kw? ts (first r)))
                 (list (list "INNER" (lit inner)) (list "LEFT" (lit left))
                       (list "RIGHT" (lit right)) (list "FULL" (lit full))
                       (list "CROSS" (lit cross))))))
      (let ((after (if (null? row) ts
                     (if (%sql-kw? (rest ts) "OUTER") (rest (rest ts)) (rest ts)))))
        (match
          ((%sql-kw? after "JOIN")
            (pair (if (null? row) (lit inner) (List second row)) (rest after)))
          ((null? row) ())
          (#t (%sql-near after)))))))

; What says which rows of a join are kept, TS after the table joined: ON
; and a condition, or USING and columns in parentheses, as
; ((ON USING) . tokens-left); both nil when TS starts with neither
(def %sql-join-test
  (fn (_ ts)
    (match
      ((%sql-kw? ts "ON")
        (let ((on (%sql-expr (rest ts))))
          (pair (list (first on) ()) (rest on))))
      ((%sql-kw? ts "USING")
        (let ((names (%sql-parenthesized %sql-name-read (rest ts))))
          (pair (list () (first names)) (rest names))))
      (#t (pair (list () ()) ts)))))

; The tables joined to the first, TS after it: each after a comma or a
; JOIN.  NATURAL before a JOIN joins on the columns the two sides share,
; and takes no ON or USING; a CROSS JOIN takes none either; any other
; takes one.
(def %sql-joins
  (fn (self ts)
    (if (%sql-op? ts ",")
      (let ((source (%sql-source (rest ts))))
        (let ((more (self (rest source))))
          (pair (pair (pair (lit cross) (List append (first source) (list () ())))
                      (first more))
                (rest more))))
      (let ((natural (%sql-kw? ts "NATURAL")))
        (let ((kind (%sql-join-kind (if natural (rest ts) ts))))
          (match
            ((and (null? kind) natural) (%sql-near (rest ts)))
            ((null? kind) (pair () ts))
            (#t
              (let ((source (%sql-source (rest kind))))
                (let ((test (if natural (pair (list () (lit natural)) (rest source))
                              (%sql-join-test (rest source)))))
                  (when (and (null? (first (first test))) (null? (List second (first test)))
                             (not (eq? (first kind) (lit cross))))
                    (%sql-near (rest test)))
                  (let ((more (self (rest test))))
                    (pair (pair (pair (first kind) (List append (first source) (first test)))
                                (first more))
                          (rest more))))))))))))

; What follows FROM: the first table, then the tables joined to it
(def %sql-from
  (fn (_ ts)
    (let ((source (%sql-source ts)))
      (let ((joins (%sql-joins (rest source))))
        (pair (pair (first source) (first joins)) (rest joins))))))

; One ORDER BY term: an expression, ASC or DESC, NULLS FIRST or LAST
(def %sql-order-term
  (fn (_ ts)
    (let ((e (%sql-expr ts)))
      (let ((descending (%sql-word? (rest e) "DESC")))
        (let ((after (if (or descending (%sql-word? (rest e) "ASC"))
                       (rest (rest e)) (rest e))))
          (match
            ((not (null? (%sql-after after (list "NULLS" "FIRST"))))
              (pair (list (first e) descending (lit first)) (rest (rest after))))
            ((not (null? (%sql-after after (list "NULLS" "LAST"))))
              (pair (list (first e) descending (lit last)) (rest (rest after))))
            (#t (pair (list (first e) descending ()) after))))))))

; READ's results from TS, one after each comma
(def %sql-list
  (fn (self read ts)
    (let ((i (read ts)))
      (if (%sql-op? (rest i) ",")
        (let ((more (self read (rest (rest i)))))
          (pair (pair (first i) (first more)) (rest more)))
        (pair (list (first i)) (rest i))))))

; One optional clause: (VALUE . tokens-left), VALUE nil when TS does not
; start with WORDS, else what READ reads after them
(def %sql-clause
  (fn (_ words read ts)
    (let ((after (%sql-after ts words)))
      (if (null? after) (pair () ts) (read (first after))))))

(def %sql-group
  (fn (_ ts)
    (if (%sql-kw? ts "ALL") (pair (lit all) (rest ts))
      (%sql-list %sql-expr ts))))

(def %sql-order (fn (_ ts) (%sql-list %sql-order-term ts)))

; The clauses after the tables, each nil when absent, as
; (WHERE ORDER LIMIT OFFSET GROUP HAVING QUALIFY WINDOWS), WINDOWS the
; definitions of a WINDOW clause
(def %sql-tail
  (fn (_ ts)
    (let ((where (%sql-clause (list "WHERE") %sql-expr ts)))
      (let ((group (%sql-clause (list "GROUP" "BY") %sql-group (rest where))))
        (let ((having (%sql-clause (list "HAVING") %sql-expr (rest group))))
          (let ((windows (%sql-clause (list "WINDOW") %sql-window-defs (rest having))))
            (let ((qualify (%sql-clause (list "QUALIFY") %sql-expr (rest windows))))
              (let ((order (%sql-ordered (first where) (rest qualify))))
                (pair (List append (first order)
                        (list (first group) (first having) (first qualify) (first windows)))
                      (rest order))))))))))

; ORDER BY, LIMIT and OFFSET, each nil when absent:
; ((WHERE ORDER LIMIT OFFSET) . tokens-left), WHERE the one given
(def %sql-ordered
  (fn (_ where ts)
    (let ((order (%sql-clause (list "ORDER" "BY") %sql-order ts)))
      (let ((limit (%sql-clause (list "LIMIT") %sql-expr (rest order))))
        (let ((offset (%sql-clause (list "OFFSET") %sql-expr (rest limit))))
          (%sql-refuse-unread (rest offset))
          (pair (list where (first order) (first limit) (first offset))
                (rest offset)))))))

; The items after SELECT and whether DISTINCT came first:
; ((ITEMS . DISTINCT) . tokens-left)
(def %sql-items
  (fn (_ ts)
    (let ((distinct (%sql-kw? ts "DISTINCT")))
      (let ((is (%sql-list %sql-item (if distinct (rest ts) ts))))
        (pair (pair (first is) distinct) (rest is))))))

; ITEMS is %sql-items' (ITEMS . DISTINCT), TAIL %sql-tail's list
(def %sql-select-node
  (fn (_ items from tail)
    (%sql-windows-named
      (pair (lit select)
        (pair (first items)
          (pair from
            (List append (List take 6 tail) (list (rest items) (List ref 6 tail))))))
      (List ref 7 tail))))

; SELECT items [FROM tables] and the clauses after
(def %sql-select
  (fn (_ ts)
    (when (or (null? ts) (%sql-op? ts ";"))
      (error "Parser Error: SELECT clause without selection list"))
    (%sql-refuse-unread ts)
    (let ((is (%sql-items ts)))
      (let ((from (if (%sql-kw? (rest is) "FROM") (%sql-from (rest (rest is)))
                    (pair () (rest is)))))
        (let ((tail (%sql-tail (rest from))))
          (pair (%sql-select-node (first is) (first from) (first tail))
                (rest tail)))))))

; FROM tables [SELECT items] and the clauses after: DuckDB's order
(def %sql-from-first
  (fn (_ ts)
    (let ((from (%sql-from ts)))
      (let ((is (if (%sql-kw? (rest from) "SELECT")
                  (%sql-items (rest (rest from)))
                  (pair (pair (list (list (list (lit star) ()) ())) #f)
                        (rest from)))))
        (let ((tail (%sql-tail (rest is))))
          (pair (%sql-select-node (first is) (first from) (first tail))
                (rest tail)))))))

; A column of CREATE TABLE: its name, its type, and the names of the types
; it was written with
(def %sql-column
  (fn (_ ts)
    (let ((name (%sql-name ts)) (type (%sql-type (rest ts))))
      (unless (or (%sql-op? (rest type) ",") (%sql-op? (rest type) ")"))
        (if (null? (rest type)) (%sql-near (rest type))
          (error (Str8 str "Not implemented Error: "
                           (List second (first (rest type)))
                           " in a column definition"))))
      (pair (list name (first (first type)) (sql-type-uses (first (first type))))
            (rest type)))))

; A list READ reads, in parentheses
(def %sql-parenthesized
  (fn (_ read ts)
    (if (%sql-op? ts "(")
      (let ((l (%sql-list read (rest ts))))
        (if (%sql-op? (rest l) ")") (pair (first l) (rest (rest l)))
          (%sql-near (rest l))))
      (%sql-near ts))))

; What CREATE TYPE makes of TS after AS: a type, or an ENUM of the values
; of a select statement, as (enum-query QUERY)
(def %sql-type-definition
  (fn (_ ts)
    (if (and (%sql-word? ts "ENUM") (%sql-op? (rest ts) "(") (%sql-query? (rest (rest ts))))
      (let ((query (%sql-closed-query (rest (rest ts)))))
        (pair (list (lit enum-query) (first query)) (rest query)))
      (let ((type (%sql-type ts)))
        (pair (first (first type)) (rest type))))))

; CREATE [OR REPLACE] TYPE [IF NOT EXISTS] name AS type, TS after TYPE, as
; (create-type NAME DEFINITION REPLACE GUARDED USES)
(def %sql-create-type
  (fn (_ ts replace)
    (let ((guarded (%sql-after ts (list "IF" "NOT" "EXISTS"))))
      (let ((at (if (null? guarded) ts (first guarded))))
        (let ((name (%sql-name at)))
          (when (and replace (not (null? guarded)))
            (error "Parser Error: Cannot specify both OR REPLACE and IF NOT EXISTS within single create statement"))
          (when (%sql-type-word? name)
            (error (Str8 append "Catalog Error: Type with name \"" name "\" already exists!")))
          (unless (%sql-kw? (rest at) "AS") (%sql-near (rest at)))
          (let ((made (%sql-type-definition (rest (rest at)))))
            (pair (list (lit create-type) name (first made) replace (not (null? guarded))
                        (sql-type-uses (first made)))
                  (rest made))))))))

; CREATE TYPE, or CREATE [OR REPLACE] TABLE [IF NOT EXISTS] name (columns)
(def %sql-create
  (fn (_ ts)
    (let ((replace (%sql-after ts (list "OR" "REPLACE"))))
      (let ((after (if (null? replace) ts (first replace))))
       (if (%sql-word? after "TYPE") (%sql-create-type (rest after) (not (null? replace)))
        (if (%sql-kw? after "TABLE")
          (let ((guarded (%sql-after (rest after) (list "IF" "NOT" "EXISTS"))))
            (let ((at (if (null? guarded) (rest after) (first guarded))))
              (let ((columns (if (and (%sql-kw? (rest at) "AS") (%sql-query? (rest (rest at))))
                               (%sql-query (rest (rest at)))
                               (%sql-parenthesized %sql-column (rest at)))))
                (pair (list (lit create) (%sql-name at) (first columns)
                            (not (null? replace)) (not (null? guarded)))
                      (rest columns)))))
          (%sql-near after)))))))

(def %sql-name-read
  (fn (_ ts) (pair (%sql-name ts) (rest ts))))

; INSERT INTO name [(columns)] VALUES (expressions), ...
(def %sql-insert
  (fn (_ ts)
    (if (%sql-kw? ts "INTO")
      (let ((table (%sql-name (rest ts))) (after (rest (rest ts))))
        (let ((names (if (%sql-op? after "(")
                       (%sql-parenthesized %sql-name-read after)
                       (pair () after))))
          (if (%sql-word? (rest names) "VALUES")
            (let ((rows (%sql-list
                          (fn (_ ts) (%sql-parenthesized %sql-expr ts))
                          (rest (rest names)))))
              (pair (list (lit insert) table (first names) (first rows))
                    (rest rows)))
            (if (%sql-query? (rest names))
              (let ((q (%sql-query (rest names))))
                (pair (list (lit insert) table (first names) (first q)) (rest q)))
              (%sql-near (rest names))))))
      (%sql-near ts))))

; DROP TABLE [IF EXISTS] name, or DROP TYPE
(def %sql-drop
  (fn (_ ts)
    (if (or (%sql-kw? ts "TABLE") (%sql-word? ts "TYPE"))
      (let ((guarded (%sql-after (rest ts) (list "IF" "EXISTS"))))
        (let ((at (if (null? guarded) (rest ts) (first guarded))))
          (pair (list (if (%sql-kw? ts "TABLE") (lit drop) (lit drop-type))
                      (%sql-name at) (not (null? guarded)))
                (rest at))))
      (%sql-near ts))))

; One option of an ATTACH, TS at its name: TYPE sqlite, or READ_ONLY and
; maybe true.  Any other is not built.
(def %sql-attach-option
  (fn (_ ts)
    (match
      ((and (%sql-word? ts "TYPE") (%sql-word? (rest ts) "SQLITE"))
        (pair (lit sqlite) (rest (rest ts))))
      ((%sql-word? ts "READ_ONLY")
        (pair (lit read-only) (if (%sql-kw? (rest ts) "TRUE") (rest (rest ts)) (rest ts))))
      ((null? ts) (%sql-near ts))
      (#t (error (Str8 str "Not implemented Error: the ATTACH option " (List second (first ts))))))))

; ATTACH [DATABASE] [IF NOT EXISTS] 'file' [AS name] [(option, ...)], as
; (attach PATH NAME IF-NOT-EXISTS), NAME nil when none is written
(def %sql-attach
  (fn (_ ts)
    (let ((at (if (%sql-word? ts "DATABASE") (rest ts) ts)))
      (let ((guarded (%sql-after at (list "IF" "NOT" "EXISTS"))))
        (let ((file (if (null? guarded) at (first guarded))))
          (unless (and (not (null? file)) (eq? (first (first file)) (lit str)))
            (%sql-near file))
          (let ((named (if (%sql-kw? (rest file) "AS")
                         (pair (%sql-name (rest (rest file))) (List drop 3 file))
                         (pair () (rest file)))))
            (let ((options (if (%sql-op? (rest named) "(")
                             (%sql-parenthesized %sql-attach-option (rest named))
                             (pair () (rest named)))))
              (pair (list (lit attach) (List second (first file)) (first named)
                          (not (null? guarded)))
                    (rest options)))))))))

; DETACH [DATABASE] [IF EXISTS] name, as (detach NAME IF-EXISTS)
(def %sql-detach
  (fn (_ ts)
    (let ((at (if (%sql-word? ts "DATABASE") (rest ts) ts)))
      (let ((guarded (%sql-after at (list "IF" "EXISTS"))))
        (let ((named (if (null? guarded) at (first guarded))))
          (pair (list (lit detach) (%sql-name named) (not (null? guarded)))
                (rest named)))))))

; Rows after VALUES, TS after it: each its expressions in parentheses, as
; ((values ROWS) . tokens-left).  Every row has as many as the first, as
; DuckDB holds them.
(def %sql-values
  (fn (_ ts)
    (let ((rows (%sql-list (fn (_ ts) (%sql-parenthesized %sql-expr ts)) ts)))
      (let ((n (List length (first (first rows)))))
        (List for-each
          (fn (_ row)
            (let ((m (List length row)))
              (unless (= m n)
                (error (Str8 str "Parser Error: VALUES lists must all be the same length, expected "
                                 n (if (= n 1) " entry" " entries") " but found a list with "
                                 m (if (= m 1) " entry" " entries"))))))
          (first rows))
        (pair (list (lit values) (first rows)) (rest rows))))))

; One select statement in either order, a WITH before one, or rows after
; VALUES
(def %sql-simple-query
  (fn (_ ts)
    (match
      ((%sql-kw? ts "SELECT") (%sql-select (rest ts)))
      ((%sql-word? ts "VALUES") (%sql-values (rest ts)))
      ((%sql-kw? ts "FROM") (%sql-from-first (rest ts)))
      ((%sql-kw? ts "WITH") (%sql-with (rest ts)))
      ((and (%sql-op? ts "(") (or (%sql-query? (rest ts)) (%sql-op? (rest ts) "(")))
        (let ((q (%sql-closed-query (rest ts))))
          (pair (%sql-enclosed (first q)) (rest q))))
      (#t (%sql-near ts)))))

; A select statement that was written in parentheses, as the one table of
; a SELECT *: what it ends with, its ORDER BY and LIMIT, stays its own
; under a set operation
(def %sql-enclosed
  (fn (_ stmt)
    (list (lit select) (list (list (list (lit star) ()) ()))
          (list (list stmt ()))
          () () () () () () #f ())))

; A select statement without its ORDER BY, LIMIT and OFFSET, and those:
; (STATEMENT ORDER LIMIT OFFSET).  Only a SELECT has them to give.
(def %sql-without-tail
  (fn (_ stmt)
    (if (eq? (first stmt) (lit select))
      (list (list (lit select) (List second stmt) (List third stmt) (List ref 3 stmt)
                  () () () (List ref 7 stmt) (List ref 8 stmt) (List ref 9 stmt)
                  (List ref 10 stmt))
            (List ref 4 stmt) (List ref 5 stmt) (List ref 6 stmt))
      (list stmt () () ()))))

; LEFT and RIGHT under a set operation.  What ORDER BY, LIMIT and OFFSET
; RIGHT ends with are the whole's: the set is then the one table of a
; SELECT * that has them.
(def %sql-set-node
  (fn (_ op all left right)
    (let ((tail (%sql-without-tail right)))
      (let ((node (list (lit set) op all left (first tail))))
        (if (and (null? (List second tail)) (null? (List third tail)) (null? (List ref 3 tail)))
          node
          (list (lit select) (list (list (list (lit star) ()) ()))
                (list (list node ()))
                () (List second tail) (List third tail) (List ref 3 tail) () () #f ()))))))

; Whether ALL follows a set operation's word, and the tokens after it or
; after DISTINCT: (ALL . tokens-left)
(def %sql-set-all
  (fn (_ ts)
    (match
      ((%sql-kw? ts "ALL") (pair #t (rest ts)))
      ((%sql-kw? ts "DISTINCT") (pair #f (rest ts)))
      (#t (pair #f ts)))))

; Statements NEXT reads, joined left to right by the set operations WORDS
; name, each (WORD NAME)
(def %sql-set-chain
  (fn (_ next words ts)
    (let ((l (next ts)))
      ((fn (self left ts)
         (let ((word (List find (fn (_ w) (%sql-kw? ts (first w))) words)))
           (if (null? word) (pair left ts)
             (let ((all (%sql-set-all (rest ts))))
               (let ((r (next (rest all))))
                 (self (%sql-set-node (List second word) (first all) left (first r))
                       (rest r)))))))
       (first l) (rest l)))))

; INTERSECT joins tighter than UNION and EXCEPT
(def %sql-intersections
  (fn (_ ts)
    (%sql-set-chain %sql-simple-query (list (list "INTERSECT" (lit intersect))) ts)))

; A select statement, or several under set operations.  An ORDER BY, LIMIT
; or OFFSET still unread is after a statement in parentheses, and is the
; whole's.
(def %sql-query
  (fn (_ ts)
    (let ((q (%sql-set-chain %sql-intersections
               (list (list "UNION" (lit union)) (list "EXCEPT" (lit except)))
               ts)))
      (let ((tail (%sql-ordered () (rest q))))
        (if (same? (rest tail) (rest q)) q
          (pair (list (lit select) (list (list (list (lit star) ()) ()))
                      (list (list (first q) ()))
                      () (List second (first tail)) (List third (first tail))
                      (List ref 3 (first tail)) () () #f ())
                (rest tail)))))))

; The names in parentheses at TS, or none: (NAMES . tokens-left)
(def %sql-with-columns
  (fn (_ ts)
    (if (%sql-op? ts "(")
      (let ((names (%sql-list (fn (_ ts) (pair (%sql-name ts) (rest ts))) (rest ts))))
        (if (%sql-op? (rest names) ")") (pair (first names) (rest (rest names)))
          (%sql-near (rest names))))
      (pair () ts))))

; One table of a WITH: name [(column, ...)] AS (select statement), as
; ((NAME STATEMENT COLUMNS) . tokens-left)
(def %sql-with-table
  (fn (_ ts)
    (let ((name (%sql-name ts)))
      (let ((columns (%sql-with-columns (rest ts))))
        (if (and (%sql-kw? (rest columns) "AS") (%sql-op? (rest (rest columns)) "("))
          (let ((q (%sql-closed-query (rest (rest (rest columns))))))
            (pair (list name (first q) (first columns)) (rest q)))
          (%sql-near (rest columns)))))))

; (with TABLES STATEMENT RECURSIVE), TS after WITH
(def %sql-with
  (fn (_ ts)
    (let ((recursive (and (%sql-word? ts "RECURSIVE") (%sql-name? (rest ts)))))
      (let ((tables (%sql-list %sql-with-table (if recursive (rest ts) ts))))
        (let ((q (%sql-query (rest tables))))
          (pair (list (lit with) (first tables) (first q) recursive) (rest q)))))))

; One SET of an UPDATE: column = expression
(def %sql-set
  (fn (_ ts)
    (let ((name (%sql-name ts)))
      (if (%sql-op? (rest ts) "=")
        (let ((e (%sql-expr (rest (rest ts)))))
          (pair (list name (first e)) (rest e)))
        (%sql-near (rest ts))))))

; UPDATE table SET column = expression, ... [WHERE condition]
(def %sql-update
  (fn (_ ts)
    (let ((table (%sql-name ts)))
      (if (%sql-word? (rest ts) "SET")
        (let ((sets (%sql-list %sql-set (rest (rest ts)))))
          (let ((where (%sql-clause (list "WHERE") %sql-expr (rest sets))))
            (pair (list (lit update) table (first sets) (first where)) (rest where))))
        (%sql-near (rest ts))))))

; DELETE FROM table [WHERE condition]
(def %sql-delete
  (fn (_ ts)
    (if (%sql-kw? ts "FROM")
      (let ((table (%sql-name (rest ts))))
        (let ((where (%sql-clause (list "WHERE") %sql-expr (rest (rest ts)))))
          (pair (list (lit delete) table (first where)) (rest where))))
      (%sql-near ts))))

; The options of a COPY that are a text, by their words, and the name a
; function that reads a file has each under
(def %sql-copy-text-options
  (list (pair (list "DELIMITER" "DELIM" "SEP") "sep") (pair (list "NULLSTR") "nullstr")
        (pair (list "QUOTE") "quote") (pair (list "ESCAPE") "escape") (pair (list "COMMENT") "comment")))

; One option of a COPY, TS at its name: FORMAT and a name, HEADER and
; maybe true or false, COMPRESSION or CODEC and a name or a text, or one
; of %sql-copy-text-options and a text, as ((NAME VALUE) . tokens-left)
(def %sql-copy-option
  (fn (_ ts)
    (match
      ((and (%sql-word? ts "FORMAT") (%sql-name? (rest ts)))
        (pair (list (lit format) (List second (List second ts))) (rest (rest ts))))
      ((%sql-word? ts "HEADER")
        (match
          ((%sql-kw? (rest ts) "TRUE") (pair (list (lit header) #t) (rest (rest ts))))
          ((%sql-kw? (rest ts) "FALSE") (pair (list (lit header) #f) (rest (rest ts))))
          (#t (pair (list (lit header) #t) (rest ts)))))
      ((and (or (%sql-word? ts "COMPRESSION") (%sql-word? ts "CODEC")) (not (null? (rest ts)))
            (or (eq? (first (List second ts)) (lit str)) (%sql-name? (rest ts))))
        (pair (list "compression" (list (lit str) (List second (List second ts))))
              (rest (rest ts))))
      ((and (not (null? (rest ts))) (eq? (first (List second ts)) (lit str))
            (List any? (fn (_ o) (List any? (fn (_ word) (%sql-word? ts word)) (first o)))
                       %sql-copy-text-options))
        (pair (list (rest (List find (fn (_ o) (List any? (fn (_ word) (%sql-word? ts word)) (first o)))
                                     %sql-copy-text-options))
                    (list (lit str) (List second (List second ts))))
              (rest (rest ts))))
      ((null? ts) (%sql-near ts))
      (#t (error (Str8 str "Not implemented Error: the COPY option " (List second (first ts))))))))

; The options of a COPY that are a file's: those named by a text, each
; (NAME EXPR) as a function that reads a file has them
(def %sql-copy-file-options
  (fn (_ options) (List filter (fn (_ o) (str? (first o))) options)))

; The options after a COPY's file, in parentheses or not there, as an
; alist of (NAME VALUE)
(def %sql-copy-options
  (fn (_ ts)
    (if (%sql-op? ts "(") (%sql-parenthesized %sql-copy-option ts) (pair () ts))))

(def %sql-option
  (fn (_ options name otherwise)
    (let ((found (List find (fn (_ o) (eq? (first o) name)) options)))
      (if (null? found) otherwise (List second found)))))

; COPY table or (select statement) TO 'file', and COPY table FROM 'file',
; each with options after
(def %sql-copy
  (fn (_ ts)
    (let ((source (if (and (%sql-op? ts "(") (%sql-query? (rest ts)))
                    (%sql-closed-query (rest ts))
                    (pair (%sql-name ts) (rest ts)))))
      (let ((after (rest source)))
        (unless (and (or (%sql-word? after "TO") (%sql-kw? after "FROM"))
                     (not (null? (rest after))) (eq? (first (List second after)) (lit str)))
          (%sql-near (if (null? after) after (rest after))))
        (let ((path (List second (List second after)))
              (options (%sql-copy-options (rest (rest after)))))
          (pair (if (%sql-word? after "TO")
                  (list (lit copy-to) (first source) path
                        (%sql-option (first options) (lit format) ())
                        (%sql-option (first options) (lit header) (lit unsaid))
                        (%sql-copy-file-options (first options)))
                  (list (lit copy-from) (first source) path
                        (%sql-option (first options) (lit format) ())
                        (%sql-copy-file-options (first options))))
                (rest options)))))))

; SET name = value, SET name TO value, and SET TIME ZONE value, the value
; a string or a word: ((setting NAME VALUE) . tokens-left)
(def %sql-setting
  (fn (_ ts)
    (let ((zone (%sql-after ts (list "TIME" "ZONE"))))
      (let ((name (if (null? zone) (%sql-name ts) "TimeZone"))
            (after (if (null? zone)
                     (if (or (%sql-op? (rest ts) "=") (%sql-word? (rest ts) "TO")) (rest (rest ts))
                       (%sql-near (rest ts)))
                     (first zone))))
        (if (and (not (null? after))
                 (or (eq? (first (first after)) (lit str)) (%sql-name? after)))
          (pair (list (lit setting) name (List second (first after))) (rest after))
          (%sql-near after))))))

(def %sql-statement
  (fn (_ ts)
    (match
      ((%sql-word? ts "COPY") (%sql-copy (rest ts)))
      ((%sql-query? ts) (%sql-query ts))
      ((and (%sql-op? ts "(") (or (%sql-query? (rest ts)) (%sql-op? (rest ts) "(")))
        (%sql-query ts))
      ((%sql-kw? ts "CREATE") (%sql-create (rest ts)))
      ((%sql-word? ts "INSERT") (%sql-insert (rest ts)))
      ((%sql-word? ts "UPDATE") (%sql-update (rest ts)))
      ((%sql-word? ts "DELETE") (%sql-delete (rest ts)))
      ((%sql-word? ts "DROP") (%sql-drop (rest ts)))
      ((%sql-word? ts "ATTACH") (%sql-attach (rest ts)))
      ((%sql-word? ts "DETACH") (%sql-detach (rest ts)))
      ((%sql-word? ts "SET") (%sql-setting (rest ts)))
      ((and (%sql-word? ts "RESET") (%sql-name? (rest ts)))
        (pair (list (lit setting) (List second (first (rest ts))) ()) (rest (rest ts))))
      (#t (%sql-near ts)))))

(def %sql-statements
  (fn (self ts)
    (match
      ((null? ts) ())
      ((%sql-op? ts ";") (self (rest ts)))
      (#t
        (let ((s (%sql-statement ts)))
          (if (or (null? (rest s)) (%sql-op? (rest s) ";"))
            (pair (first s) (self (rest s)))
            (%sql-near (rest s))))))))

(def sql-parse (fn (_ text) (%sql-statements (sql-tokenize text))))

; The statements the parser's tokens TS spell, as sql-parse answers a
; text's: one statement's tokens, read off the reader's input, give one
(def sql-parse-tokens (fn (_ ts) (%sql-statements ts)))

; The type TEXT names, as a cast reads it.  The reader of a type looks at
; the token after it, so the text is read with a parenthesis after it, as
; it stands in a cast.
(def sql-type-read
  (fn (_ text)
    (let ((read (%sql-type (sql-tokenize (Str8 append text ")")))))
      (if (and (%sql-op? (rest read) ")") (null? (rest (rest read))))
        (sql-types-resolved (first (first read)))
        (%sql-near (rest read))))))

(provide sql/parse sql-parse sql-parse-tokens sql-type-read)
