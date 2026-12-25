; # x-sql -- SQL on x-lang
;
; ## lib/sql/sqlite-write.x -- rows written to a SQLite database file
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A statement that changes a SQLite file, an INSERT, a DELETE, an
; UPDATE, a DROP or a CREATE TABLE, is answered by writing the file again whole.
; Every table's and index's cells are read in their order (sql/sqlite), the table's and its indexes' changed, and
; each tree packed into fresh pages from its leaves up, the schema last,
; on page 1, with the pages its rows now start on.  The pages are written
; to a file beside the database and renamed over it, so the database is
; either as it was or as it is after the statement, and no page is left
; free.  A write costs as much as the file is long.
;
; A value is cast to the DuckDB type the reader gives its column, as
; DuckDB does on a file it attached, and stored as SQLite stores it: a
; whole number, a double, a text or the bytes of a BLOB, a DATE or a
; TIMESTAMP as its text.  Then the column's affinity is applied, as
; SQLite applies it: a column whose declared type has INT in it, or no
; type SQLite names, keeps a double with no fraction as a whole number,
; a TEXT column keeps a number as its text and a REAL column a whole
; number as a double.
;
; A table's indexes are kept: those CREATE INDEX made, and those SQLite
; made for a PRIMARY KEY that is not the rowid and for each UNIQUE.  An
; index's entries are in the order SQLite keeps them: NULL first, then
; numbers, texts by the column's collation (BINARY, NOCASE or RTRIM) and
; BLOBs by their bytes, a column made DESC the other way, and the rowid
; last.  A second row with the key of a UNIQUE one, a NULL in a column
; made NOT NULL and a rowid that is there already are refused in
; SQLite's words, and the file is not written.
;
; A DELETE takes the rows out of the table and, out of each of its
; indexes, the entries that end in their rowids, which is every entry of
; theirs whatever the index is on.  An UPDATE makes each row it changes
; again, in the rows' order as SQLite does, and puts the row's entries
; where they now go: a rowid or a UNIQUE key a row still holds is
; refused, and a NULL for the rowid's own column.  A DROP takes the
; table's row and its indexes' out of the schema, and their trees with
; them.  A CREATE TABLE puts a row last in the schema, its
; statement in DuckDB's words and its columns in the types DuckDB gives a
; SQLite table, and its rows in the table's tree.
;
; A table made WITHOUT ROWID keeps its rows in an index's tree, in the
; order of its PRIMARY KEY: an INSERT puts each row's record where its
; key goes, a DELETE takes records out, and an UPDATE changes one row at a
; time in the key's order and moves its record where its key now goes.
;
; What this does not write is refused by name: a write to a table made
; WITHOUT ROWID that has an index, a
; table a trigger is on, a file in WAL mode or one that vacuums itself,
; and a file another program has a journal open on; of an INSERT, a
; DROP and a CREATE TABLE that replaces one a table with AUTOINCREMENT,
; and of an UPDATE a new rowid in one;
; and of an INSERT and an UPDATE a CHECK, a generated column and an index
; with a WHERE or on an expression.

(module sql/sqlite-write)

(import x/type/list)
(import x/type/str)
(import x/type/dict)
(import x/num/tower)
(import x/num/float)
(import x/sys/file)
(import x/codec/bytes)
(import x/core/doors char->int int& int+ int- int< int= str-byte-ref str-byte-len)
(import x/core/logic equal?)
(import sql/words sql-lower)
(import sql/number sql-double-to-bytes sql-double-finite?)
(import sql/eval sql-cast sql-value-text sql-key-name)
(import sql/sqlite sql-sqlite-contents sql-sqlite-record sql-sqlite-definition
  sql-sqlite-index-definition)

; --- numbers as bytes --------------------------------------------------------

; Two to the power K
(def %sw-two-to (fn (self k) (if (= k 0) 1 (* 2 (self (- k 1))))))
(def %sw-2^56 (%sw-two-to 56))
(def %sw-2^63 (%sw-two-to 63))
(def %sw-2^64 (%sw-two-to 64))

; N, a whole number not below zero, as its K bytes, the highest first
(def %sw-uint-bytes
  (fn (_ n k)
    ((fn (self left n acc)
       (if (= left 0) acc
         (self (- left 1) (Num quotient n 256) (pair (Num remainder n 256) acc))))
     k n ())))

; N as K bytes of two's complement
(def %sw-int-bytes
  (fn (_ n k)
    (%sw-uint-bytes (if (< n 0) (+ n (%sw-two-to (* 8 k))) n) k)))

; N as a varint: seven bits a byte, the highest first, every byte but the
; last with its top bit set; past 56 bits, nine bytes, the ninth whole.  A
; number below zero is its sixty-four bits of two's complement.
(def %sw-varint
  (fn (_ n)
    (let ((u (if (< n 0) (+ n %sw-2^64) n)))
      (if (< u %sw-2^56)
        (let ((groups ((fn (self u acc)
                         (if (< u 128) (pair u acc)
                           (self (Num quotient u 128) (pair (Num remainder u 128) acc))))
                       u ())))
          (List append (List map (fn (_ g) (+ g 128)) (List take (- (List length groups) 1) groups))
                       (list (List last groups))))
        (let ((high (Num quotient u 256)))
          (List append
            (List map (fn (_ i) (+ 128 (Num remainder (Num quotient high (%sw-two-to (* 7 i))) 128)))
                      (list 7 6 5 4 3 2 1 0))
            (list (Num remainder u 256))))))))

; The bytes a BLOB's digits say, two a byte
(def %sw-hex-digit
  (fn (_ c)
    (let ((n (char->int c)))
      (match ((< n 58) (- n 48)) ((< n 71) (- n 55)) (#t (- n 87))))))
(def %sw-blob-bytes
  (fn (_ hex)
    (List map
      (fn (_ i) (+ (* 16 (%sw-hex-digit (str-byte-ref hex (* 2 i))))
                   (%sw-hex-digit (str-byte-ref hex (+ (* 2 i) 1)))))
      (List range 0 (Num quotient (str-byte-len hex) 2)))))

; --- parts -------------------------------------------------------------------
;
; The bytes of a record, a cell or an overflow page are a list of parts,
; each a list of byte values or a region (BUF START LEN) of a string, so
; a text, and a cell read from the file, is copied whole when it is
; written and never taken apart a byte at a time.

; Whether the part P is a region
(def %sw-region? (fn (_ p) (and (pair? p) (str? (first p)))))

; How many bytes the part P has
(def %sw-part-length
  (fn (_ p) (if (%sw-region? p) (List third p) (List length p))))

; How many bytes PARTS have
(def %sw-length
  (fn (_ parts) (List fold (fn (_ acc p) (+ acc (%sw-part-length p))) 0 parts)))

; The first N bytes of the part P, and the part after them
(def %sw-part-take
  (fn (_ p n) (if (%sw-region? p) (list (first p) (List second p) n) (List take n p))))
(def %sw-part-drop
  (fn (_ p n)
    (if (%sw-region? p) (list (first p) (+ (List second p) n) (- (List third p) n)) (List drop n p))))

; PARTS parted after their first N bytes, as (FIRST . REST)
(def %sw-split
  (fn (_ parts n)
    ((fn (self left n before)
       (if (or (= n 0) (null? left)) (pair (List reverse before) left)
         (let ((p (first left)))
           (let ((k (%sw-part-length p)))
             (if (<= k n) (self (rest left) (- n k) (pair p before))
               (pair (List reverse (pair (%sw-part-take p n) before))
                     (pair (%sw-part-drop p n) (rest left))))))))
     parts n ())))

; PARTS put into the writer W
(def %sw-put!
  (fn (_ w parts)
    (List for-each
      (fn (_ p)
        (if (%sw-region? p) (Bytes put w p) (List for-each (fn (_ b) (Bytes put-u8 w b)) p)))
      parts)))

; --- a value as SQLite keeps it --------------------------------------------
;
; A record's value is nil, (int . N), (real . X), (text . TEXT) or (blob
; . BYTES), as sql/sqlite reads it.

; What SQLite makes of a column of the declared type DECLARED, its words
; in lower case run together: integer, text, blob, real or numeric
(def %sw-affinity
  (fn (_ declared)
    (let ((has (fn (_ parts) (List any? (fn (_ p) (Str8 includes? p declared)) parts))))
      (match
        ((has (list "int")) (lit integer))
        ((has (list "char" "clob" "text")) (lit text))
        ((or (= (Str8 length declared) 0) (has (list "blob"))) (lit blob))
        ((has (list "real" "floa" "doub")) (lit real))
        (#t (lit numeric))))))

; The value V of sql/eval's, cast already to its column's type, as a
; record's value
(def %sw-stored
  (fn (_ v)
    (let ((t (if (null? v) () (first v))) (x (if (null? v) () (rest v))))
      (match
        ((null? x) ())
        ((eq? t (lit bigint)) (pair (lit int) x))
        ((eq? t (lit double))
          (do (unless (sql-double-finite? x)
                (error "Invalid Error: a SQLite REAL cannot be infinite or not a number"))
              (pair (lit real) x)))
        ((eq? t (lit varchar)) (pair (lit text) x))
        ((eq? t (lit blob)) (pair (lit blob) (%sw-blob-bytes x)))
        (#t (pair (lit text) (sql-value-text v)))))))

; The least and greatest whole numbers a record holds
(def %sw-least (- 0 %sw-2^63))
(def %sw-most (- %sw-2^63 1))

; V with the affinity A applied
(def %sw-affined
  (fn (_ v a)
    (match
      ((null? v) v)
      ((and (List includes? a (list (lit integer) (lit numeric))) (eq? (first v) (lit real))
            (= (Float floor (rest v)) (rest v))
            (>= (rest v) (Float from %sw-least)) (< (rest v) (Float from %sw-2^63)))
        (pair (lit int) (Float ->int (rest v))))
      ((and (eq? a (lit text)) (eq? (first v) (lit int)))
        (pair (lit text) (sql-value-text (pair (lit bigint) (rest v)))))
      ((and (eq? a (lit text)) (eq? (first v) (lit real)))
        (pair (lit text) (sql-value-text (pair (lit double) (rest v)))))
      ((and (eq? a (lit real)) (eq? (first v) (lit int)))
        (pair (lit real) (Float from (rest v))))
      (#t v))))

; --- a record ----------------------------------------------------------------

; The kind a record's header gives V and V's bytes, as (KIND . PART).
; With SMALL a 0 and a 1 take no bytes, kinds 8 and 9, which a file of
; schema format 4 has.
(def %sw-kind
  (fn (_ v small)
    (match
      ((null? v) (pair 0 ()))
      ((eq? (first v) (lit int))
        (let ((n (rest v)))
          (match
            ((and small (= n 0)) (pair 8 ()))
            ((and small (= n 1)) (pair 9 ()))
            ((and (>= n -128) (< n 128)) (pair 1 (%sw-int-bytes n 1)))
            ((and (>= n -32768) (< n 32768)) (pair 2 (%sw-int-bytes n 2)))
            ((and (>= n -8388608) (< n 8388608)) (pair 3 (%sw-int-bytes n 3)))
            ((and (>= n -2147483648) (< n 2147483648)) (pair 4 (%sw-int-bytes n 4)))
            ((and (>= n -140737488355328) (< n 140737488355328)) (pair 5 (%sw-int-bytes n 6)))
            (#t (pair 6 (%sw-int-bytes n 8))))))
      ((eq? (first v) (lit real)) (pair 7 (sql-double-to-bytes (rest v))))
      ((eq? (first v) (lit text))
        (let ((n (str-byte-len (rest v))))
          (pair (+ 13 (* 2 n)) (list (rest v) 0 n))))
      (#t (pair (+ 12 (* 2 (List length (rest v)))) (rest v))))))

; The record of VALUES, as parts: a header, its own length first and then
; each value's kind, and the values' bytes after it
(def %sw-record
  (fn (_ values small)
    (let ((kinds (List map (fn (_ v) (%sw-kind v small)) values)))
      (let ((head (List flat-map (fn (_ k) (%sw-varint (first k))) kinds)))
        (let ((size ((fn (self n)
                       (let ((m (+ (List length head) (List length (%sw-varint n)))))
                         (if (= m n) n (self m))))
                     (+ (List length head) 1))))
          (pair (List append (%sw-varint size) head) (List map rest kinds)))))))

; --- the order of an index ---------------------------------------------------

; Which of SQLite's classes V is in, in their order
(def %sw-class
  (fn (_ v)
    (match
      ((null? v) 0)
      ((List includes? (first v) (list (lit int) (lit real))) 1)
      ((eq? (first v) (lit text)) 2)
      (#t 3))))

; The text S as COLLATE compares it
(def %sw-collated
  (fn (_ s collate)
    (match
      ((null? collate) s)
      ((str=? collate "nocase") (sql-lower s))
      ((str=? collate "rtrim") (Str8 trim-right s))
      (#t s))))

; The order of the byte lists A and B: below zero, zero or above
(def %sw-bytes-order
  (fn (self a b)
    (match
      ((and (null? a) (null? b)) 0)
      ((null? a) -1)
      ((null? b) 1)
      ((< (first a) (first b)) -1)
      ((> (first a) (first b)) 1)
      (#t (self (rest a) (rest b))))))

; The order of the record's values A and B under COLLATE
(def %sw-value-order
  (fn (_ a b collate)
    (let ((ca (%sw-class a)) (cb (%sw-class b)))
      (match
        ((< ca cb) -1)
        ((> ca cb) 1)
        ((= ca 0) 0)
        ((= ca 1) (match ((< (rest a) (rest b)) -1) ((> (rest a) (rest b)) 1) (#t 0)))
        ((= ca 2)
          (let ((x (%sw-collated (rest a) collate)) (y (%sw-collated (rest b) collate)))
            (if (Str8 <? x y) -1 (if (Str8 =? x y) 0 1))))
        (#t (%sw-bytes-order (rest a) (rest b)))))))

; The order of two entries of the index whose columns are KEYS, each
; (NAME COLLATE DESC): their key's values first, then the rowids after
(def %sw-entry-order
  (fn (_ keys a b)
    ((fn (self keys a b)
       (match
         ((null? keys)
           (if (or (null? a) (null? b)) 0 (%sw-value-order (first a) (first b) ())))
         (#t
           (let ((o (%sw-value-order (first a) (first b) (List second (first keys)))))
             (match
               ((= o 0) (self (rest keys) (rest a) (rest b)))
               ((List third (first keys)) (- 0 o))
               (#t o))))))
     keys a b)))

; Whether two entries have the same key and no NULL in it, for a UNIQUE
; index whose columns are KEYS
(def %sw-same-key?
  (fn (_ keys a b)
    ((fn (self keys a b)
       (match
         ((null? keys) #t)
         ((or (null? (first a)) (null? (first b))) #f)
         ((= (%sw-value-order (first a) (first b) (List second (first keys))) 0)
           (self (rest keys) (rest a) (rest b)))
         (#t #f)))
     keys a b)))

; --- pages -------------------------------------------------------------------

; The kinds of page, as sql/sqlite reads them
(def %sw-table-interior 5)
(def %sw-table-leaf 13)
(def %sw-index-interior 2)
(def %sw-index-leaf 10)

; How long a page's own header is, a leaf's and an interior page's, and
; the file's own header before page 1's
(def %sw-leaf-header 8)
(def %sw-interior-header 12)
(def %sw-file-header 100)

; What a cell's place in its page's list takes, and a page's number
(def %sw-cell-place 2)
(def %sw-page-number 4)

; The most a varint and a page number take in a table's interior cell
(def %sw-interior-cell-most (+ %sw-page-number 9 %sw-cell-place))

; How much of a record of TOTAL bytes stays on its page, by SQLite's
; rule, as sql/sqlite reads it: INDEX for a page of an index
(def %sw-local
  (fn (_ usable total index)
    (let ((most (if index (- (Num quotient (* (- usable 12) 64) 255) 23) (- usable 35)))
          (least (- (Num quotient (* (- usable 12) 32) 255) 23)))
      (if (<= total most) total
        (let ((kept (+ least (Num remainder (- total least) (- usable %sw-page-number)))))
          (if (<= kept most) kept least))))))

; A file being made: its pages by number, the next number free, its page
; size, how much of a page is usable, and a page of zeros to fill with
(def %sw-file
  (fn (_ size usable)
    (let ((f (Dict make)))
      (f set! (lit pages) (Dict make))
      (f set! (lit next) 2)
      (f set! (lit size) size)
      (f set! (lit usable) usable)
      (f set! (lit zeros) (first (Bytes zeros size)))
      f)))

; The next page number of F, taken
(def %sw-take!
  (fn (_ f)
    (let ((n (f get (lit next)))) (f set! (lit next) (+ n 1)) n)))

; PAYLOAD's parts as a cell keeps them: those that stay on the page, then,
; when there are more, the number of the first of the overflow pages
; they go on through, each the next one's number and as much as fits
(def %sw-payload!
  (fn (_ f payload index)
    (let ((usable (f get (lit usable))) (total (%sw-length payload)))
      (let ((local (%sw-local usable total index)))
        (if (= local total) payload
          (let ((room (- usable %sw-page-number)) (cut (%sw-split payload local)))
            (let ((numbers (List map (fn (_ i) (%sw-take! f))
                                     (List range 0 (Num quotient (+ (- total local) room -1) room)))))
              ((fn (self left numbers)
                 (unless (null? numbers)
                   (let ((page (%sw-split left room)))
                     ((f get (lit pages)) set! (first numbers)
                       (list (lit overflow)
                             (if (null? (rest numbers)) 0 (List second numbers))
                             (first page)))
                     (self (rest page) (rest numbers)))))
               (rest cut) numbers)
              (List append (first cut)
                           (list (%sw-uint-bytes (first numbers) %sw-page-number))))))))))

; A table's leaf cell: its record's length, its rowid, and the record
(def %sw-table-cell!
  (fn (_ f rowid payload)
    (List append (list (%sw-varint (%sw-length payload)) (%sw-varint rowid))
                 (%sw-payload! f payload #f))))

; An index's cell: its record's length and the record
(def %sw-index-cell!
  (fn (_ f payload)
    (pair (%sw-varint (%sw-length payload)) (%sw-payload! f payload #t))))

; How many bytes a page keeps for cells, ON-ONE when it is page 1
(def %sw-room
  (fn (_ f header on-one)
    (- (f get (lit usable)) header (if on-one %sw-file-header 0))))

; CELLS, each (KEY . BYTES), parted into pages in their order: as many on
; each as its ROOM holds, with what a cell's place takes
(def %sw-fill
  (fn (_ cells room)
    ((fn (self left page used pages)
       (if (null? left)
         (List reverse (if (null? page) pages (pair (List reverse page) pages)))
         (let ((cost (+ (%sw-length (rest (first left))) %sw-cell-place)))
           (if (and (not (null? page)) (> (+ used cost) room))
             (self left () 0 (pair (List reverse page) pages))
             (self (rest left) (pair (first left) page) (+ used cost) pages)))))
     cells () 0 ())))

; A page put in F at N: KIND, its cells' bytes and, of an interior page,
; the page after its cells
(def %sw-page!
  (fn (_ f n kind cells right)
    ((f get (lit pages)) set! n (list kind cells right))
    n))

; The tree of a table whose cells are ROWS, each (ROWID . BYTES of a
; leaf cell), in F; ROOT the page its top must be, or nil for any.  It
; answers the top's number.
(def %sw-table-tree!
  (fn (_ f rows root)
    (let ((on-one (and (not (null? root)) (= root 1))))
      (let ((leaves (%sw-fill rows (%sw-room f %sw-leaf-header #f))))
        (let ((leaves (if (and on-one (= (List length leaves) 1)
                               (> (+ (List fold (fn (_ acc c) (+ acc (%sw-length (rest c)) %sw-cell-place))
                                                0 (first leaves)))
                                  (%sw-room f %sw-leaf-header #t)))
                        (%sw-fill rows (%sw-room f %sw-leaf-header #t))
                        leaves)))
          (if (<= (List length leaves) 1)
            (%sw-page! f (if (null? root) (%sw-take! f) root) %sw-table-leaf
                       (List map rest (if (null? leaves) () (first leaves))) ())
            (%sw-table-up! f
              (List map
                (fn (_ leaf)
                  (pair (%sw-page! f (%sw-take! f) %sw-table-leaf (List map rest leaf) ())
                        (first (List last leaf))))
                leaves)
              root)))))))

; The interior pages over CHILDREN, each (PAGE . the greatest rowid under
; it), up to one top, the last of each page's children its right page
(def %sw-table-up!
  (fn (self f children root)
    (let ((per (+ 1 (Num quotient (%sw-room f %sw-interior-header (and (not (null? root)) (= root 1)))
                                  %sw-interior-cell-most))))
      (let ((count (Num quotient (+ (List length children) per -1) per)))
        (let ((groups (%sw-groups children count)))
          (let ((made (List map
                        (fn (_ group)
                          (let ((n (if (and (= count 1) (not (null? root))) root (%sw-take! f))))
                            (%sw-page! f n %sw-table-interior
                              (List map (fn (_ c) (list (List append (%sw-uint-bytes (first c) %sw-page-number)
                                                                     (%sw-varint (rest c)))))
                                        (List take (- (List length group) 1) group))
                              (first (List last group)))
                            (pair n (rest (List last group)))))
                        groups)))
            (if (= count 1) (first (first made)) (self f made root))))))))

; ITEMS in COUNT groups of nearly one size, in their order, each of two
; or more when there are as many items
(def %sw-groups
  (fn (_ items count)
    (let ((size (Num quotient (List length items) count))
          (extra (Num remainder (List length items) count)))
      ((fn (self left i acc)
         (if (= i count) (List reverse acc)
           (let ((k (+ size (if (< i extra) 1 0))))
             (self (List drop k left) (+ i 1) (pair (List take k left) acc)))))
       items 0 ()))))

; The tree of an index whose cells are ENTRIES, each the bytes of a leaf
; cell, in F; ROOT the page its top must be, or nil.  An entry between two
; pages goes up to the page over them, so each is in the tree once.  It
; answers the top's number.
(def %sw-index-tree!
  (fn (self f entries root)
    (let ((on-one (and (not (null? root)) (= root 1))))
      (let ((level (%sw-index-level f entries (%sw-room f %sw-leaf-header on-one))))
        (if (null? (rest level))
          (%sw-page! f (if (null? root) (%sw-take! f) root) %sw-index-leaf (first level) ())
          (%sw-index-up! f
            (List map (fn (_ part) (pair (%sw-page! f (%sw-take! f) %sw-index-leaf (first part) ())
                                         (rest part)))
                      (rest level))
            (%sw-page! f (%sw-take! f) %sw-index-leaf (first level) ())
            root))))))

; ENTRIES parted into pages, as (LAST PART ...): each PART (CELLS . the
; entry that goes up after it), and LAST the cells of the last page.  A
; page is filled; the entry that does not fit goes up, unless it is the
; last, when the one before it goes up instead.
(def %sw-index-level
  (fn (_ f entries room)
    ((fn (self left page used parts)
       (match
         ((null? left)
           (pair (List reverse page) (List reverse parts)))
         ((and (not (null? page))
               (> (+ used (%sw-length (first left)) %sw-cell-place) room))
           (if (null? (rest left))
             (self left () 0 (pair (pair (List reverse (rest page)) (first page)) parts))
             (self (rest left) () 0 (pair (pair (List reverse page) (first left)) parts))))
         (#t (self (rest left) (pair (first left) page)
                   (+ used (%sw-length (first left)) %sw-cell-place) parts))))
     entries () 0 ())))

; The interior pages over CHILDREN, each (PAGE . the entry after it), and
; LAST, the page after them all, up to one top
(def %sw-index-up!
  (fn (self f children last root)
    (let ((cells (List map (fn (_ c) (pair (%sw-uint-bytes (first c) %sw-page-number) (rest c)))
                           children))
          (on-one (and (not (null? root)) (= root 1))))
      (let ((level (%sw-index-level f cells (%sw-room f %sw-interior-header on-one))))
        (if (null? (rest level))
          (%sw-page! f (if (null? root) (%sw-take! f) root) %sw-index-interior (first level) last)
          (let ((parts (rest level)))
            (self f
              (List map
                (fn (_ part)
                  (pair (%sw-page! f (%sw-take! f) %sw-index-interior (first part)
                          (%sw-header-uint (first (rest part)) 0))
                        (rest (rest part))))
                parts)
              (%sw-page! f (%sw-take! f) %sw-index-interior (first level) last)
              root)))))))

; --- the file written ---------------------------------------------------------

; Where in the header are the change counter, the page count, the
; freelist's first page and its count, the schema cookie, the schema
; format, the page that vacuums itself, the version the counter is valid
; for, and the formats a reader and a writer need
(def %sw-counter-at 24)
(def %sw-count-at 28)
(def %sw-free-at 32)
(def %sw-free-count-at 36)
(def %sw-cookie-at 40)
(def %sw-format-at 44)
(def %sw-vacuum-at 52)
(def %sw-valid-at 92)
(def %sw-write-format-at 18)
(def %sw-wal 2)

; The four bytes of HEADER at AT as one number
(def %sw-header-uint
  (fn (_ header at)
    (List fold (fn (_ acc b) (+ (* acc 256) b)) 0 (List take 4 (List drop at header)))))

; HEADER with the four bytes at AT made N
(def %sw-header-set
  (fn (_ header at n)
    (List append (List take at header) (%sw-uint-bytes n 4) (List drop (+ at 4) header))))

; Page N of F put into the writer W: the file's HEADER first on page 1
(def %sw-put-page!
  (fn (_ f w n header)
    (let ((page ((f get (lit pages)) get n))
          (size (f get (lit size)))
          (usable (f get (lit usable)))
          (zeros (fn (_ k) (when (> k 0) (Bytes put w (list (f get (lit zeros)) 0 k))))))
      (when (= n 1) (%sw-put! w (list header)))
      (if (eq? (first page) (lit overflow))
        (do (Bytes put-u32 w (List second page))
            (%sw-put! w (List third page))
            (zeros (- size %sw-page-number (%sw-length (List third page)))))
        (let ((kind (first page)) (cells (List second page)) (right (List third page)))
          (let ((header-size (if (List includes? kind (list %sw-table-interior %sw-index-interior))
                               %sw-interior-header %sw-leaf-header))
                (start (- usable (List fold (fn (_ acc c) (+ acc (%sw-length c))) 0 cells)))
                (head (if (= n 1) %sw-file-header 0)))
            (Bytes put-u8 w kind)
            (Bytes put-u16 w 0)
            (Bytes put-u16 w (List length cells))
            (Bytes put-u16 w (if (= start 65536) 0 start))
            (Bytes put-u8 w 0)
            (unless (= header-size %sw-leaf-header)
              (Bytes put-u32 w right))
            ((fn (self cells at)
               (unless (null? cells)
                 (Bytes put-u16 w at)
                 (self (rest cells) (+ at (%sw-length (first cells))))))
             cells start)
            (zeros (- start head header-size (* %sw-cell-place (List length cells))))
            (List for-each (fn (_ c) (%sw-put! w c)) cells)
            (zeros (- size usable))))))))

; The bits of a file's mode that are its permissions
(def %sw-mode-bits 4096)

; The pages of F written to PATH in their order, HEADER changed for them:
; through a file beside it, renamed over it, its mode kept
(def %sw-write!
  (fn (_ f path header)
    (let ((count (- (f get (lit next)) 1))
          (counter (+ (%sw-header-uint header %sw-counter-at) 1)))
      (let ((header (%sw-header-set
                      (%sw-header-set
                        (%sw-header-set
                          (%sw-header-set
                            (%sw-header-set
                              (%sw-header-set header %sw-counter-at counter)
                              %sw-count-at count)
                            %sw-free-at 0)
                          %sw-free-count-at 0)
                        %sw-cookie-at (+ (%sw-header-uint header %sw-cookie-at) 1))
                      %sw-valid-at counter))
            (w (Bytes writer))
            (beside (Str8 append path "-x-sql-write")))
        ((fn (self n)
           (when (<= n count)
             (%sw-put-page! f w n header)
             (when (= (Num remainder n 64) 0) (Heap collect))
             (self (+ n 1))))
         1)
        (let ((region (Bytes written w))
              (fd (File open beside (list (lit wronly) (lit creat) (lit trunc)))))
          (when (< fd 0)
            (error (Str8 append "IO Error: Cannot open file \"" beside "\" to write")))
          (File write fd (first region) (List third region))
          (File close fd)
          (File chmod beside (Num remainder (Assoc get (lit mode) (File stat path)) %sw-mode-bits))
          (File rename beside path))))))

; --- the statement -------------------------------------------------------------

; The file at PATH refused for what this does not write
(def %sw-writable!
  (fn (_ path header)
    (when (or (File exists? (Str8 append path "-journal")) (File exists? (Str8 append path "-wal")))
      (error "Invalid Error: database is locked"))
    (when (>= (List ref %sw-write-format-at header) %sw-wal)
      (error "Not implemented Error: writing to a SQLite file in WAL mode"))
    (unless (= (%sw-header-uint header %sw-vacuum-at) 0)
      (error "Not implemented Error: writing to a SQLite file that vacuums itself"))))

; A record's value of the schema's row, as plain text or number
(def %sw-plain (fn (_ v) (if (null? v) () (rest v))))

; The table NAME among OBJECTS, the schema's row of it
(def %sw-table
  (fn (_ objects name)
    (List find
      (fn (_ o) (and (str=? (%sw-plain (first (first o))) "table")
                     (str=? (sql-lower (%sw-plain (List second (first o)))) (sql-lower name))))
      objects)))

; The table NAME refused when a trigger among OBJECTS is on it
(def %sw-untriggered!
  (fn (_ objects name)
    (when (List any? (fn (_ o) (and (str=? (%sw-plain (first (first o))) "trigger")
                                    (str=? (sql-lower (%sw-plain (List third (first o)))) (sql-lower name))))
                     objects)
      (error "Not implemented Error: writing to a SQLite table a trigger is on"))))

; The indexes of the table NAME among OBJECTS, in the schema's order: each
; (OBJECT UNIQUE KEYS), KEYS each (NAME COLLATE DESC), and the schema's
; KEYS of the table's own made, which the indexes SQLite named
; sqlite_autoindex_ are, in their order, but for the rowid's own column,
; which has none
(def %sw-indexes
  (fn (_ objects name columns keys)
    (let ((collate (fn (_ k)
                     (if (null? (List second k))
                       (let ((c (List find (fn (_ c) (str=? (sql-lower (c get (lit name))) (sql-lower (first k))))
                                           columns)))
                         (list (first k) (if (null? c) () (c get-or () (lit collate))) (List third k)))
                       k)))
          (own (%sw-distinct-keys
                 (List reject
                   (fn (_ k)
                     (and (= (List length (List second k)) 1)
                          (List any? (fn (_ c) (and (c get-or #f (lit rowid))
                                                    (str=? (sql-lower (c get (lit name)))
                                                           (sql-lower (first (first (List second k)))))))
                                     columns)))
                   keys))))
      (List map
        (fn (_ o)
          (let ((values (first o)))
            (if (null? (List ref 4 values))
              (let ((n (%sw-autoindex-number (%sw-plain (List second values)))))
                (when (or (null? n) (> n (List length own)))
                  (error "Not implemented Error: a SQLite index this cannot place"))
                (list o #t (List map collate (List second (List ref (- n 1) own)))))
              (let ((made (sql-sqlite-index-definition (%sw-plain (List ref 4 values)))))
                (when (List third made)
                  (error "Not implemented Error: writing to a SQLite table with a partial index"))
                (when (List any? null? (List second made))
                  (error "Not implemented Error: writing to a SQLite table with an index on an expression"))
                (list o (first made) (List map collate (List second made)))))))
        (List filter
          (fn (_ o)
            (let ((values (first o)))
              (and (str=? (%sw-plain (first values)) "index")
                   (str=? (sql-lower (%sw-plain (List third values))) (sql-lower name)))))
          objects)))))

; KEYS without one whose columns another before it has: SQLite makes one
; index for both
(def %sw-distinct-keys
  (fn (_ keys)
    ((fn (self left kept)
       (if (null? left) (List reverse kept)
         (self (rest left)
               (if (List any? (fn (_ k) (equal? (List map first (List second k))
                                                (List map first (List second (first left)))))
                              kept)
                 kept (pair (first left) kept)))))
     keys ())))

; The N of sqlite_autoindex_TABLE_N, or nil
(def %sw-autoindex-number
  (fn (_ name)
    (let ((at (Str8 last-index-of "_" name)))
      (if (null? at) ()
        (sql-cast (pair (lit varchar) (Str8 sub (+ at 1) (- (Str8 length name) at 1) name))
                  (lit bigint))))))

; The values of an index entry for a row: its key's columns of VALUES,
; the row's values in COLUMNS' order, then the rowid
(def %sw-entry
  (fn (_ keys columns values rowid)
    (List append
      (List map
        (fn (_ k)
          (let ((i (List find-index (fn (_ c) (str=? (sql-lower (c get (lit name))) (sql-lower (first k))))
                                    columns)))
            (if ((List ref i columns) get (lit rowid)) (pair (lit int) rowid) (List ref i values))))
        keys)
      (list (pair (lit int) rowid)))))

; ROWS put into the table NAME of the SQLite file at PATH and its
; indexes, and the file written again.  A row is a value to a column,
; each (TYPE . VALUE) of sql/eval's cast to the column's type or nil;
; GIVEN are the places of the columns the statement named, and a column
; it did not name takes its DEFAULT.
(def sql-sqlite-insert
  (fn (_ path name given rows)
    (let ((contents (sql-sqlite-contents path)))
      (let ((header (first contents)) (objects (List ref 3 contents)))
        (%sw-writable! path header)
        (let ((small (>= (%sw-header-uint header %sw-format-at) 4))
              (table (%sw-table objects name)))
          (%sw-untriggered! objects name)
          (let ((made (sql-sqlite-definition (%sw-plain (List ref 4 (first table))))))
            (let ((columns (first made)) (name (%sw-plain (List second (first table)))))
              (when (or (List ref 3 made) (List any? (fn (_ c) (c get-or #f (lit check))) columns))
                (error "Not implemented Error: writing to a SQLite table with a CHECK"))
              (when (List any? (fn (_ c) (c get-or #f (lit autoincrement))) columns)
                (error "Not implemented Error: writing to a SQLite table with AUTOINCREMENT"))
              (when (List any? (fn (_ c) (c get-or #f (lit generated))) columns)
                (error "Not implemented Error: writing to a SQLite table with a generated column"))
              (if (List third made)
                (%sw-keyed-insert! path contents objects table columns (List second made)
                                   small name given rows)
                (let ((indexes (%sw-indexes objects name columns (List second made)))
                      (alias (List find-index (fn (_ c) (c get (lit rowid))) columns)))
                  (%sw-insert! path contents table columns indexes alias small name given rows))))))))))

; A row's values as the record keeps them: each given value stored with its
; column's affinity, a DEFAULT where none was given, the rowid's own
; column NULL; a NULL in a NOT NULL column refused
(def %sw-row-values
  (fn (_ columns alias given values name)
    (List map
      (fn (_ c v i)
        (let ((stored (if (List includes? i given)
                        (%sw-affined (%sw-stored v) (%sw-affinity (c get (lit declared))))
                        (let ((d (c get-or () (lit default))))
                          (match
                            ((null? d) ())
                            ((eq? (first d) (lit expression))
                              (error (Str8 append "Not implemented Error: the DEFAULT of the SQLite column "
                                                  (c get (lit name)) ", which is not a literal")))
                            (#t (%sw-affined (first d) (%sw-affinity (c get (lit declared))))))))))
          (when (and (null? stored) (c get-or #f (lit not-null))
                     (not (and (not (null? alias)) (= i alias))))
            (error (Str8 append "Invalid Error: NOT NULL constraint failed: " name "." (c get (lit name)))))
          (if (and (not (null? alias)) (= i alias)) () stored)))
      columns values (List range 0 (List length columns)))))

; The insertion itself: the table's cells and its indexes' with ROWS put
; in, every tree packed again and the file written
(def %sw-insert!
  (fn (_ path contents table columns indexes alias small name given rows)
    (let ((cells (List second table))
          (entries (List map (fn (_ ix) (List map (fn (_ c) (pair (sql-sqlite-record (first (rest c))) (rest c)))
                                                  (List second (first ix))))
                             indexes)))
      (let ((most (if (null? cells) 0 (first (List last cells)))))
        (let ((placed
                ((fn (self rows most new)
                   (if (null? rows) (List reverse new)
                     (let ((values (first rows)))
                       (let ((rowid (if (null? alias) ()
                                      (let ((v (List ref alias values)))
                                        (if (or (null? v) (null? (rest v))) ()
                                          (sql-cast v (lit bigint)))))))
                         (let ((rowid (if (null? rowid)
                                        (if (>= most %sw-most)
                                          (error "Not implemented Error: a SQLite table whose rowids are all taken")
                                          (+ most 1))
                                        rowid)))
                           (when (or (List any? (fn (_ c) (= (first c) rowid)) cells)
                                     (List any? (fn (_ r) (= (first r) rowid)) new))
                             (error (Str8 append "Invalid Error: UNIQUE constraint failed: " name "."
                                                 (if (null? alias) "rowid"
                                                   ((List ref alias columns) get (lit name))))))
                           (when (= (Num remainder (List length new) 200) 199) (Heap collect))
                           (self (rest rows) (if (> rowid most) rowid most)
                                 (pair (list rowid (%sw-row-values columns alias given values name)) new)))))))
                 rows most ())))
          (let ((entries (List map
                           (fn (_ ix existing)
                             (List fold
                               (fn (_ acc row)
                                 (let ((values (%sw-entry (List third ix) columns (List second row) (first row))))
                                   (%sw-entry-in name ix acc (pair values (%sw-record values small)))))
                               existing placed))
                           indexes entries)))
            (%sw-rewrite! path contents table indexes
              (%sw-rows-in cells
                (List map (fn (_ row) (pair (first row) (%sw-record (List second row) small))) placed))
              entries)))))))

; The index's tree a table made WITHOUT ROWID keeps its rows in, keyed by
; its PRIMARY KEY (from KEYS, as sql/sqlite reads them), as (IX ORDER):
; IX as %sw-indexes gives one, the key's columns with their COLLATE, and
; ORDER the places of COLUMNS a record holds, the key's first in the
; key's order and then the rest in the table's.  An index on such a table
; is refused by name, as the entries of one end in the key and not in a
; rowid.
(def %sw-keyed
  (fn (_ objects table columns keys name)
    (when (List any? (fn (_ o) (and (str=? (%sw-plain (first (first o))) "index")
                                    (str=? (sql-lower (%sw-plain (List third (first o)))) (sql-lower name))))
                     objects)
      (error "Not implemented Error: writing to a SQLite table made WITHOUT ROWID that has an index"))
    (let ((named (fn (_ k) (List find-index (fn (_ c) (str=? (sql-lower (c get (lit name))) (sql-lower (first k))))
                                            columns)))
          (primary (List second (List find (fn (_ k) (eq? (first k) (lit primary))) keys))))
      (let ((places (List map named primary)))
        (list (list table #t
                (List map
                  (fn (_ k i)
                    (if (null? (List second k))
                      (list (first k) ((List ref i columns) get-or () (lit collate)) (List third k))
                      k))
                  primary places))
              (List append places
                (List reject (fn (_ i) (List includes? i places)) (List range 0 (List length columns)))))))))

; RECORD, a row's values in a keyed table's ORDER, refused when one of
; its key's KEYS-many first values is NULL, as SQLite holds a key's
; column of such a table NOT NULL
(def %sw-keyed-not-null!
  (fn (_ record order keys columns name)
    (List for-each
      (fn (_ v i)
        (when (null? v)
          (error (Str8 append "Invalid Error: NOT NULL constraint failed: " name "."
                              ((List ref i columns) get (lit name))))))
      (List take keys record) (List take keys order))))

; The entries of TABLE, a keyed table's, as %sw-entry-in takes them
(def %sw-keyed-entries
  (fn (_ table)
    (List map (fn (_ c) (pair (sql-sqlite-record (first (rest c))) (rest c))) (List second table))))

; An insertion into a table made WITHOUT ROWID: each row's record in the
; table's ORDER, as %sw-keyed gives it, put where its key puts it, and a
; second row with a key there refused.
(def %sw-keyed-insert!
  (fn (_ path contents objects table columns keys small name given rows)
    (let ((keyed (%sw-keyed objects table columns keys name)))
      (let ((ix (first keyed)) (order (List second keyed)))
        (%sw-rewrite! path contents () (list ix) ()
          (list
            ((fn (self rows entries n)
               (if (null? rows) entries
                 (let ((stored (%sw-row-values columns () given (first rows) name)))
                   (let ((record (List map (fn (_ i) (List ref i stored)) order)))
                     (%sw-keyed-not-null! record order (List length (List third ix)) columns name)
                     (when (= (Num remainder n 200) 199) (Heap collect))
                     (self (rest rows)
                           (%sw-entry-in name ix entries (pair record (%sw-record record small)))
                           (+ n 1))))))
             rows (%sw-keyed-entries table) 0)))))))

; ENTRY put into ENTRIES, an index's in their order, where it goes: a
; second one with the key of an entry of a UNIQUE index refused
(def %sw-entry-in
  (fn (_ name ix entries entry)
    (let ((keys (List third ix)))
      (when (and (List second ix) (List any? (fn (_ e) (%sw-same-key? keys (first e) (first entry))) entries))
        (error (Str8 append "Invalid Error: UNIQUE constraint failed: "
                            (Str8 join ", " (List map (fn (_ k) (Str8 append name "." (first k))) keys)))))
      ((fn (self left before)
         (if (or (null? left) (> (%sw-entry-order keys (first (first left)) (first entry)) 0))
           (List append (List reverse before) (pair entry left))
           (self (rest left) (pair (first left) before))))
       entries ()))))

; CELLS, a table's (ROWID . BYTES) in rowid order, with NEW put in
(def %sw-rows-in
  (fn (_ cells new)
    (List sort (fn (_ a b) (< (first a) (first b))) (List append cells new))))

; Every object's tree packed again in a new file, the table's CELLS and its
; indexes' ENTRIES as they now are, the others' as they were, and the
; schema last on page 1 with the pages they start on; the file written
(def %sw-rewrite!
  (fn (_ path contents table indexes cells entries)
    (let ((header (first contents)) (objects (List ref 3 contents))
          (f (%sw-file (List second contents) (List third contents))))
      (let ((index-of (fn (_ o) (List find-index (fn (_ ix) (eq? (first ix) o)) indexes)))
            (raw-index (fn (_ cells) (%sw-index-tree! f (List map (fn (_ c) (%sw-index-cell! f (rest c))) cells) ())))
            (raw-table (fn (_ cells)
                         (%sw-table-tree! f (List map (fn (_ c) (pair (first c) (%sw-table-cell! f (first c) (rest c))))
                                                      cells)
                                          ()))))
        (let ((roots
                (List map
                  (fn (_ o)
                    (let ((values (first o)))
                      (let ((page (%sw-plain (List ref 3 values))) (i (index-of o)))
                        (Heap collect)
                        (match
                          ((eq? o table) (raw-table cells))
                          ((not (null? i))
                            (%sw-index-tree! f
                              (List map (fn (_ e) (%sw-index-cell! f (rest e))) (List ref i entries)) ()))
                          ((or (null? page) (= page 0)) page)
                          ((List third o) (raw-index (List second o)))
                          (#t (raw-table (List second o)))))))
                  objects)))
          (%sw-table-tree! f
            (List map
              (fn (_ o root i)
                (let ((values (first o)))
                  (pair (+ i 1)
                        (%sw-table-cell! f (+ i 1)
                          (%sw-record (List append (List take 3 values)
                                                   (list (if (null? root) () (pair (lit int) root)))
                                                   (List drop 4 values))
                                      (>= (%sw-header-uint header %sw-format-at) 4))))))
              objects roots (List range 0 (List length objects)))
            1)
          (%sw-write! f path header))))))

; --- rows taken out ----------------------------------------------------------

; The rowid an index's entry ends in, as a Dict's key
(def %sw-rowid-key (fn (_ rowid) (Str8 str rowid)))

; The rows of the table NAME of the SQLite file at PATH that GONE says
; are taken out of it and of its indexes, and the file written again.
; GONE has, for each of the table's rows in the file's order, whether it
; goes.  Nothing is written when none does.
(def sql-sqlite-delete
  (fn (_ path name gone)
    (let ((contents (sql-sqlite-contents path)))
      (let ((header (first contents)) (objects (List ref 3 contents)))
        (%sw-writable! path header)
        (let ((table (%sw-table objects name)))
          (%sw-untriggered! objects name)
          (let ((made (sql-sqlite-definition (%sw-plain (List ref 4 (first table))))))
          (match
            ((not (List any? (fn (_ g) g) gone)) ())
            ((List third made)
              (%sw-keyed-delete! path contents objects table (first made) (List second made)
                                 (%sw-plain (List second (first table))) gone))
            (#t
            (let ((lost (Dict make)) (cells (List second table))
                  (name (%sw-plain (List second (first table)))))
              (List map (fn (_ c g) (when g (lost set! (%sw-rowid-key (first c)) #t))) cells gone)
              (let ((indexes
                      (List map (fn (_ o) (list o))
                        (List filter
                          (fn (_ o) (and (str=? (%sw-plain (first (first o))) "index")
                                         (str=? (sql-lower (%sw-plain (List third (first o))))
                                                (sql-lower name))))
                          objects))))
                (%sw-rewrite! path contents table indexes
                  (List reject (fn (_ c) (lost has? (%sw-rowid-key (first c)))) cells)
                  (List map
                    (fn (_ ix)
                      ; a sweep at each index, as x sweeps only when asked
                      (Heap collect)
                      (List reject
                        (fn (_ e) (lost has? (%sw-rowid-key (rest (List last (first e))))))
                        (List map (fn (_ c) (pair (sql-sqlite-record (first (rest c))) (rest c)))
                                  (List second (first ix)))))
                    indexes))))))))))))

; A deletion from a table made WITHOUT ROWID: its entries without the
; ones GONE says go, in the order they were
(def %sw-keyed-delete!
  (fn (_ path contents objects table columns keys name gone)
    (%sw-rewrite! path contents () (list (first (%sw-keyed objects table columns keys name))) ()
      (list
        ((fn (self es gs kept)
           (if (null? es) (List reverse kept)
             (self (rest es) (rest gs) (if (first gs) kept (pair (first es) kept)))))
         (%sw-keyed-entries table) gone ())))))

; --- rows changed ------------------------------------------------------------

; The values of CELL, a table's (ROWID REGION), one to each of COLUMNS:
; a record shorter than the table, written before a column was added to
; it, has the added columns' DEFAULT
(def %sw-cell-values
  (fn (_ cell columns)
    (let ((values (sql-sqlite-record (first (rest cell)))))
      (List append values
        (List map
          (fn (_ c)
            (let ((d (c get-or () (lit default))))
              (if (or (null? d) (eq? (first d) (lit expression))) ()
                (%sw-affined (first d) (%sw-affinity (c get (lit declared)))))))
          (List drop (List length values) columns))))))

; A row's values OLD with SET's put in, each (PLACE . VALUE) of sql/eval's
; cast to its column's type or nil, stored with the column's affinity; the
; rowid's own column NULL; a NULL in a NOT NULL column refused
(def %sw-changed
  (fn (_ old columns alias set name)
    (List map
      (fn (_ c v i)
        (let ((given (List find (fn (_ s) (= (first s) i)) set)))
          (let ((stored (if (null? given) v
                          (%sw-affined (%sw-stored (rest given)) (%sw-affinity (c get (lit declared)))))))
            (if (and (not (null? alias)) (= i alias)) ()
              (do (when (and (null? stored) (c get-or #f (lit not-null)))
                    (error (Str8 append "Invalid Error: NOT NULL constraint failed: " name "."
                                        (c get (lit name)))))
                  stored)))))
      columns old (List range 0 (List length columns)))))

; The rowid of a row whose rowid is OLD once SET is put in: the value SET
; gives the rowid's own column, which SQLite does not let be NULL
(def %sw-new-rowid
  (fn (_ old alias set)
    (let ((given (if (null? alias) () (List find (fn (_ s) (= (first s) alias)) set))))
      (match
        ((null? given) old)
        ((or (null? (rest given)) (null? (rest (rest given))))
          (error "Invalid Error: datatype mismatch"))
        (#t (sql-cast (rest given) (lit bigint)))))))

; The rows of the table NAME of the SQLite file at PATH that CHANGES says
; are changed, in the table and in its indexes, and the file written
; again.  CHANGES has, for each of the table's rows in the file's order,
; nil when it is kept, or what is put in it, each (PLACE . VALUE) of
; sql/eval's cast to its column's type or nil.  The rows are changed one
; at a time in their order, as SQLite changes them, so a rowid or a
; UNIQUE key is refused when a row not yet changed holds it.  Nothing is
; written when no row is changed.
(def sql-sqlite-update
  (fn (_ path name changes)
    (let ((contents (sql-sqlite-contents path)))
      (let ((header (first contents)) (objects (List ref 3 contents)))
        (%sw-writable! path header)
        (let ((small (>= (%sw-header-uint header %sw-format-at) 4))
              (table (%sw-table objects name)))
          (%sw-untriggered! objects name)
          (let ((made (sql-sqlite-definition (%sw-plain (List ref 4 (first table))))))
            (let ((columns (first made)) (name (%sw-plain (List second (first table))))
                  (alias (List find-index (fn (_ c) (c get (lit rowid))) (first made))))
              (when (or (List ref 3 made) (List any? (fn (_ c) (c get-or #f (lit check))) columns))
                (error "Not implemented Error: writing to a SQLite table with a CHECK"))
              (when (List any? (fn (_ c) (c get-or #f (lit generated))) columns)
                (error "Not implemented Error: writing to a SQLite table with a generated column"))
              (when (and (not (null? alias))
                         ((List ref alias columns) get-or #f (lit autoincrement))
                         (List any? (fn (_ set) (List any? (fn (_ s) (= (first s) alias)) set)) changes))
                (error "Not implemented Error: changing the rowid of a SQLite table with AUTOINCREMENT"))
              (match
                ((List all? null? changes) ())
                ((List third made)
                  (%sw-keyed-update! path contents objects table columns (List second made)
                                     small name changes))
                (#t
                  (%sw-update! path contents table columns
                    (%sw-indexes objects name columns (List second made))
                    alias small name changes))))))))))

; The update itself: each changed row's record made again and its
; entries in each index put where they now go, every tree packed again
; and the file written
(def %sw-update!
  (fn (_ path contents table columns indexes alias small name changes)
    (let ((taken (Dict make))
          (entries (List map (fn (_ ix) (List map (fn (_ c) (pair (sql-sqlite-record (first (rest c))) (rest c)))
                                                  (List second (first ix))))
                             indexes))
          (key-name (if (null? alias) "rowid" ((List ref alias columns) get (lit name)))))
      (List map (fn (_ c) (taken set! (%sw-rowid-key (first c)) #t)) (List second table))
      (let ((done
              ((fn (self cells changes kept entries n)
                 (if (null? cells) (list (List reverse kept) entries)
                   (let ((c (first cells)) (set (first changes)))
                     (if (null? set) (self (rest cells) (rest changes) (pair c kept) entries n)
                       (let ((old (first c))
                             (values (%sw-changed (%sw-cell-values c columns) columns alias set name)))
                         (let ((rowid (%sw-new-rowid old alias set)))
                           (unless (= rowid old)
                             (when (taken has? (%sw-rowid-key rowid))
                               (error (Str8 append "Invalid Error: UNIQUE constraint failed: " name "." key-name)))
                             (taken del! (%sw-rowid-key old))
                             (taken set! (%sw-rowid-key rowid) #t))
                           (when (= (Num remainder n 200) 199) (Heap collect))
                           (self (rest cells) (rest changes)
                                 (pair (pair rowid (%sw-record values small)) kept)
                                 (List map
                                   (fn (_ ix es)
                                     (let ((v (%sw-entry (List third ix) columns values rowid)))
                                       (%sw-entry-in name ix
                                         (List reject (fn (_ e) (= (rest (List last (first e))) old)) es)
                                         (pair v (%sw-record v small)))))
                                   indexes entries)
                                 (+ n 1))))))))
               (List second table) changes () entries 0)))
        (%sw-rewrite! path contents table indexes (%sw-rows-in (first done) ()) (List second done))))))

; An update of a table made WITHOUT ROWID: each changed row's record made
; again, in the table's ORDER as %sw-keyed gives it, and put where its
; key now goes, one row at a time in the key's order, as SQLite changes
; them, so a key is refused when a row not yet changed holds it
(def %sw-keyed-update!
  (fn (_ path contents objects table columns keys small name changes)
    (let ((keyed (%sw-keyed objects table columns keys name)))
      (let ((ix (first keyed)) (order (List second keyed)))
        (let ((stored (List map (fn (_ i) (List ref i columns)) order))
              (key-count (List length (List third ix)))
              (cells (%sw-keyed-entries table)))
          (%sw-rewrite! path contents () (list ix) ()
            (list
              ((fn (self left changes entries n)
                 (if (null? left) entries
                   (let ((e (first left)) (set (first changes)))
                     (if (null? set) (self (rest left) (rest changes) entries n)
                       (let ((record (%sw-changed
                                       (%sw-cell-values (pair () (rest e)) stored) stored ()
                                       (List map (fn (_ s) (pair (List index-of (first s) order) (rest s))) set)
                                       name)))
                         (%sw-keyed-not-null! record order key-count columns name)
                         (when (= (Num remainder n 200) 199) (Heap collect))
                         (self (rest left) (rest changes)
                               (%sw-entry-in name ix (List reject (fn (_ x) (eq? x e)) entries)
                                             (pair record (%sw-record record small)))
                               (+ n 1)))))))
               cells changes cells 0))))))))

; --- a table dropped ---------------------------------------------------------

; OBJECTS without TABLE, the table NAME's, and its indexes.  A table a
; trigger is on or with AUTOINCREMENT is refused, DOING it, as SQLite
; takes rows out of the schema with such a table that this does not.
(def %sw-without
  (fn (_ objects table name doing)
    (%sw-untriggered! objects name)
    (when (List any? (fn (_ c) (c get-or #f (lit autoincrement)))
            (first (sql-sqlite-definition (%sw-plain (List ref 4 (first table))))))
      (error (Str8 append "Not implemented Error: " doing " a SQLite table with AUTOINCREMENT")))
    (List reject
      (fn (_ o) (or (eq? o table)
                    (and (str=? (%sw-plain (first (first o))) "index")
                         (str=? (sql-lower (%sw-plain (List third (first o)))) (sql-lower name)))))
      objects)))

; The table NAME of the SQLite file at PATH dropped: its row in the
; schema, its indexes' rows and their trees gone, and every other tree
; packed again in a file written whole, so no page is left free.  A table
; made WITHOUT ROWID is dropped as any other.
(def sql-sqlite-drop
  (fn (_ path name)
    (let ((contents (sql-sqlite-contents path)))
      (let ((header (first contents)) (objects (List ref 3 contents)))
        (%sw-writable! path header)
        (%sw-rewrite! path
          (list header (List second contents) (List third contents)
            (%sw-without objects (%sw-table objects name) name "dropping"))
          () () () ())))))

; --- a table made --------------------------------------------------------------

; The type of sql/eval's that the file keeps a column of the type T in, as
; DuckDB makes a SQLite table: a whole number of up to 64 bits signed or 32
; unsigned and a BOOLEAN in a BIGINT, a FLOAT or a DOUBLE in a DOUBLE, a
; BLOB in a BLOB, and any other in a VARCHAR, as its text
(def sql-sqlite-type
  (fn (_ t)
    (match
      ((List includes? t (list (lit tinyint) (lit smallint) (lit integer) (lit bigint) (lit boolean)
                               (lit utinyint) (lit usmallint) (lit uinteger)))
        (lit bigint))
      ((List includes? t (list (lit real) (lit double))) (lit double))
      ((eq? t (lit blob)) (lit blob))
      (#t (lit varchar)))))

; The word a statement declares the type T of sql-sqlite-type's with
(def %sw-type-word
  (fn (_ t)
    (match
      ((eq? t (lit bigint)) "BIGINT")
      ((eq? t (lit double)) "DOUBLE")
      ((eq? t (lit blob)) "BLOB")
      (#t "VARCHAR"))))

; The table NAME made in the SQLite file at PATH, as DuckDB makes one: its
; statement written in DuckDB's words, each of COLUMNS, (NAME TYPE), in the
; type sql-sqlite-type gives it, and ROWS put in it, each a value to a
; column, (TYPE . VALUE) of sql/eval's or nil, cast to the column's type in
; the file.  A table of the name the file has already is replaced, its
; indexes going with it, and the new table's row goes last in the schema.
; The file is written whole.
(def sql-sqlite-create
  (fn (_ path name columns rows)
    (let ((contents (sql-sqlite-contents path)))
      (let ((header (first contents)) (objects (List ref 3 contents)))
        (%sw-writable! path header)
        (let ((old (%sw-table objects name))
              (small (>= (%sw-header-uint header %sw-format-at) 4))
              (types (List map (fn (_ c) (sql-sqlite-type (List second c))) columns)))
          (let ((kept (if (null? old) objects (%sw-without objects old name "replacing")))
                (affinities (List map (fn (_ t) (%sw-affinity (sql-lower (%sw-type-word t)))) types))
                (sql (Str8 append "CREATE TABLE " name "("
                       (Str8 join ", "
                         (List map (fn (_ c t) (Str8 append (sql-key-name (first c)) " " (%sw-type-word t)))
                                   columns types))
                       ")")))
            (%sw-rewrite! path
              (list header (List second contents) (List third contents)
                (List append kept
                  (list
                    (list (list (pair (lit text) "table") (pair (lit text) name) (pair (lit text) name)
                                ; a page a tree is packed for, as the schema's row is written
                                (pair (lit int) 1)
                                (pair (lit text) sql))
                          ((fn (self rows rowid cells)
                             (if (null? rows) (List reverse cells)
                               (let ((values
                                       (List map
                                         (fn (_ v t a)
                                           (if (or (null? v) (null? (rest v))) ()
                                             (%sw-affined (%sw-stored (pair t (sql-cast v t))) a)))
                                         (first rows) types affinities)))
                                 (when (= (Num remainder rowid 200) 0) (Heap collect))
                                 (self (rest rows) (+ rowid 1)
                                       (pair (pair rowid (%sw-record values small)) cells)))))
                           rows 1 ())
                          #f))))
              () () () ())))))))

(provide sql/sqlite-write sql-sqlite-insert sql-sqlite-delete sql-sqlite-update sql-sqlite-drop
  sql-sqlite-create sql-sqlite-type)
