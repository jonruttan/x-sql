; # x-sql -- SQL on x-lang
;
; ## lib/sql/parquet.x -- a Parquet file as a table, and a table as one
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A Parquet file is its columns' values in pages, row group by row group,
; and after them a footer that says where each is and what it holds.  The
; footer and each page's header are Thrift structs in the compact
; protocol.
;
; A page's values are plain, each as its type writes it; numbers of a
; dictionary page's values; whole numbers as the differences between
; them; texts as their lengths and then their bytes, or by the start each
; shares with the one before it; or floats with their
; bytes split into one stream for each place.  Which are NULL is a run of
; levels ahead of them.  Pages are read as they are, from Snappy
; (x/codec/snappy), from gzip (x/codec/inflate) or from Zstandard
; (x/codec/zstd).  A file's types are DuckDB's for them: an INT32 said to be a date is a
; DATE, a BYTE_ARRAY said to be text a VARCHAR and one not said a BLOB.
;
; A column may be inside lists and structs, to any depth: its levels say
; at which list each value repeats and how deep it is defined, and the
; values of the column at the top are made from them, as DuckDB's LIST and
; STRUCT.  What is not read is refused by name: a map, a list written in
; another form, another compression, another encoding, a type the engine
; has not.
;
; A table is written as DuckDB writes one: each column in the type DuckDB
; gives it in a Parquet file, every value plain behind its levels, a page
; a column in each row group, in Snappy unless a statement says gzip or
; uncompressed.

(module sql/parquet)
(import x/type/list)
(import x/type/str)
(import x/type/vector)
(import x/type/assoc)
(import x/type/dict)
(import x/num/tower)
(import x/num/float)
(import x/sys/file)
(import x/codec/inflate)
(import x/codec/snappy)
(import x/codec/gzip)
(import x/codec/bytes)
(import x/codec/zstd)
(import x/core/doors char->int int& int+ int- int* int/ int< int= int>> int<< str-byte-ref str-byte-len)
(import x/core/logic equal?)
(import sql/number sql-double-bytes sql-single-bytes sql-double-to-bytes sql-single-to-bytes)
(import sql/eval sql-bytes-blob sql-cast sql-value-text sql-enum-type?)
(import sql/words sql-lower)

; --- bytes -------------------------------------------------------------------
;
; A file's numbers are little-endian.  One of four bytes or fewer is
; worked out in the machine's own whole numbers; one of eight may be wider
; than those and goes through the tower.

(def %pq-byte
  (fn (_ buf at) (int& (char->int (str-byte-ref buf at)) 255)))

; The N bytes of BUF from AT as one whole number, the first the lowest; N
; is five or fewer
(def %pq-uint
  (fn (_ buf at n)
    ((fn (self i acc)
       (if (int< i 0) acc
         (self (int- i 1) (int+ (int* acc 256) (%pq-byte buf (int+ at i))))))
     (int- n 1) 0)))

(def %pq-2^31 2147483648)
(def %pq-2^32 4294967296)
(def %pq-2^63 9223372036854775808)
(def %pq-2^64 18446744073709551616)
(def %pq-least-32 -2147483648)

; Two to each power below eight, for a bit's place in its byte
(def %pq-bit-places (Vector from-list (list 1 2 4 8 16 32 64 128)))

; Four bytes and eight as numbers with a sign, in two's complement
(def %pq-int32
  (fn (_ buf at)
    (let ((u (%pq-uint buf at 4)))
      (if (int< u %pq-2^31) u (int- u %pq-2^32)))))

(def %pq-uint64
  (fn (_ buf at)
    (+ (* (%pq-uint buf (int+ at 4) 4) %pq-2^32) (%pq-uint buf at 4))))

(def %pq-int64
  (fn (_ buf at)
    (let ((u (%pq-uint64 buf at)))
      (if (< u %pq-2^63) u (- u %pq-2^64)))))

; The N bytes of BUF from AT as a list, in the file's order
(def %pq-bytes
  (fn (_ buf at n)
    ((fn (self i acc)
       (if (int< i 0) acc
         (self (int- i 1) (pair (%pq-byte buf (int+ at i)) acc))))
     (int- n 1) ())))

; The same, the last byte first: a float's bytes as sql/number reads them
(def %pq-bytes-reversed
  (fn (_ buf at n)
    ((fn (self i acc)
       (if (int= i n) acc
         (self (int+ i 1) (pair (%pq-byte buf (int+ at i)) acc))))
     0 ())))

; Bytes, a list, as text
(def %pq-text
  (fn (_ bytes) (if (null? bytes) "" (bytes->str bytes))))

; Bytes, a list, the first the highest, as a number with a sign in two's
; complement: how a DECIMAL too wide for eight bytes is written
(def %pq-signed
  (fn (_ bytes)
    (if (null? bytes) 0
      (let ((u (List fold (fn (_ acc b) (+ (* acc 256) b)) 0 bytes)))
        (if (int< (first bytes) 128) u
          (- u (List fold (fn (_ acc b) (* acc 256)) 1 bytes)))))))

; --- Thrift, the compact protocol --------------------------------------------

; A varint of BUF at AT, seven bits a byte, the lowest first, as
; (VALUE . the place after it)
(def %pq-varint
  (fn (_ buf at)
    ((fn (self at acc scale)
       (let ((b (%pq-byte buf at)))
         (if (int< b 128) (pair (+ acc (* b scale)) (int+ at 1))
           (self (int+ at 1) (+ acc (* (int- b 128) scale)) (* scale 128)))))
     at 0 1)))

; A number with a sign from the varint that holds it: the sign is the
; lowest bit
(def %pq-zigzag
  (fn (_ n)
    (if (= (Num remainder n 2) 0) (Num quotient n 2)
      (- 0 (Num quotient (+ n 1) 2)))))

; The types of a field, as the protocol numbers them
(def %pq-thrift-true 1)
(def %pq-thrift-false 2)
(def %pq-thrift-byte 3)
(def %pq-thrift-i32 5)
(def %pq-thrift-i64 6)
(def %pq-thrift-double 7)
(def %pq-thrift-binary 8)
(def %pq-thrift-list 9)
(def %pq-thrift-set 10)
(def %pq-thrift-map 11)
(def %pq-thrift-struct 12)

; How many elements a list's first byte can say; more follow as a varint
(def %pq-thrift-long-list 15)

; A value of TYPE at AT, as (VALUE . the place after it).  A whole number
; is itself, a binary its bytes' (PLACE . LENGTH), a list a list, and a
; struct its fields.  A double and a map are passed over: nothing read
; here is one.
(def %pq-value
  (fn (self buf at type)
    (match
      ((int= type %pq-thrift-true) (pair #t at))
      ((int= type %pq-thrift-false) (pair #f at))
      ((int= type %pq-thrift-byte) (pair (%pq-byte buf at) (int+ at 1)))
      ((int< type %pq-thrift-double)
        (let ((v (%pq-varint buf at)))
          (pair (%pq-zigzag (first v)) (rest v))))
      ((int= type %pq-thrift-double) (pair () (int+ at 8)))
      ((int= type %pq-thrift-binary)
        (let ((n (%pq-varint buf at)))
          (pair (pair (rest n) (first n)) (int+ (rest n) (first n)))))
      ((or (int= type %pq-thrift-list) (int= type %pq-thrift-set))
        (let ((head (%pq-byte buf at)))
          (let ((n (if (int= (int>> head 4) %pq-thrift-long-list)
                     (%pq-varint buf (int+ at 1))
                     (pair (int>> head 4) (int+ at 1)))))
            (%pq-elements buf (rest n) (int& head 15) (first n)))))
      ((int= type %pq-thrift-map)
        (let ((n (%pq-varint buf at)))
          (if (= (first n) 0) (pair () (rest n))
            (let ((types (%pq-byte buf (rest n))))
              ((fn (again at left)
                 (if (int< left 1) (pair () at)
                   (let ((k (%pq-element buf at (int>> types 4))))
                     (again (rest (%pq-element buf (rest k) (int& types 15)))
                            (int- left 1)))))
               (int+ (rest n) 1) (first n))))))
      ((int= type %pq-thrift-struct) (%pq-struct buf at))
      (#t (error "Invalid Input Error: the Parquet file's footer is not one")))))

; An element of a list or a map: a truth there is a byte of its own
(def %pq-element
  (fn (_ buf at type)
    (if (int< type %pq-thrift-byte)
      (pair (int= (%pq-byte buf at) 1) (int+ at 1))
      (%pq-value buf at type))))

; N elements of TYPE from AT, as (the list of them . the place after)
(def %pq-elements
  (fn (_ buf at type n)
    ((fn (self at left acc)
       (if (int< left 1) (pair (List reverse acc) at)
         (let ((v (%pq-element buf at type)))
           (self (rest v) (int- left 1) (pair (first v) acc)))))
     at n ())))

; A struct at AT, as (FIELDS . the place after it), FIELDS each
; (NUMBER . VALUE).  A field's first byte holds its type and how far its
; number is past the last one's; a distance of none means the number
; follows whole.
(def %pq-struct
  (fn (_ buf at)
    ((fn (self at last fields)
       (let ((head (%pq-byte buf at)))
         (if (int= head 0) (pair fields (int+ at 1))
           (let ((id (if (int= (int>> head 4) 0)
                       (let ((v (%pq-varint buf (int+ at 1))))
                         (pair (%pq-zigzag (first v)) (rest v)))
                       (pair (int+ last (int>> head 4)) (int+ at 1)))))
             (let ((v (%pq-value buf (rest id) (int& head 15))))
               (self (rest v) (first id) (pair (pair (first id) (first v)) fields)))))))
     at 0 ())))

; The value of FIELDS' field numbered ID; nil when it has none
(def %pq-field
  (fn (_ fields id)
    (let ((held (List find (fn (_ f) (= (first f) id)) fields)))
      (if (null? held) () (rest held)))))

; A binary field's bytes as text
(def %pq-name
  (fn (_ buf place)
    (%pq-text (%pq-bytes buf (first place) (rest place)))))

; --- what the footer numbers -------------------------------------------------

; A column's physical types
(def %pq-boolean 0)
(def %pq-type-int32 1)
(def %pq-type-int64 2)
(def %pq-type-int96 3)
(def %pq-type-float 4)
(def %pq-type-double 5)
(def %pq-type-byte-array 6)
(def %pq-type-fixed 7)

; How a column's values repeat: once, once or not at all, any number
(def %pq-optional 1)
(def %pq-repeated 2)

; The encodings read, and every one's name
(def %pq-plain 0)
(def %pq-plain-dictionary 2)
(def %pq-rle 3)
(def %pq-delta-binary-packed 5)
(def %pq-delta-length-byte-array 6)
(def %pq-delta-byte-array 7)
(def %pq-rle-dictionary 8)
(def %pq-byte-stream-split 9)
(def %pq-encodings
  (list "PLAIN" "GROUP_VAR_INT" "PLAIN_DICTIONARY" "RLE" "BIT_PACKED"
        "DELTA_BINARY_PACKED" "DELTA_LENGTH_BYTE_ARRAY" "DELTA_BYTE_ARRAY"
        "RLE_DICTIONARY" "BYTE_STREAM_SPLIT"))

; The compressions read, and every one's name
(def %pq-uncompressed 0)
(def %pq-snappy 1)
(def %pq-gzip 2)
(def %pq-zstd 6)
(def %pq-codecs
  (list "UNCOMPRESSED" "SNAPPY" "GZIP" "LZO" "BROTLI" "LZ4" "ZSTD" "LZ4_RAW"))

; The kinds of page
(def %pq-data-page 0)
(def %pq-dictionary-page 2)
(def %pq-data-page-v2 3)

; The Nth of NAMES, or the number itself where there is none
(def %pq-named
  (fn (_ names n)
    (if (and (>= n 0) (< n (List length names))) (List ref n names) (Str8 str n))))

; --- a column's type ---------------------------------------------------------

(def %pq-refuse-type
  (fn (_ name) (error (Str8 append "Not implemented Error: the type " name))))

; The integer type of WIDTH bits, with a sign or without
(def %pq-integer-types
  (list (list 8 (lit tinyint) (lit utinyint)) (list 16 (lit smallint) (lit usmallint))
        (list 32 (lit integer) (lit uinteger)) (list 64 (lit bigint) (lit ubigint))))

; A converted type that says a column is an integer: (NUMBER WIDTH SIGNED)
(def %pq-converted-integers
  (list (list 11 8 #f) (list 12 16 #f) (list 13 32 #f) (list 14 64 #f)
        (list 15 8 #t) (list 16 16 #t) (list 17 32 #t) (list 18 64 #t)))

; A whole number of WIDTH bits read with a sign, as the one without
(def %pq-unsigned
  (fn (_ physical)
    (let ((span (if (int= physical %pq-type-int32) %pq-2^32 %pq-2^64)))
      (fn (_ v) (if (< v 0) (+ v span) v)))))

(def %pq-same (fn (_ v) v))
(def %pq-thousand (fn (_ v) (* v 1000)))

; The converted types and the logical ones a column's type is found from
(def %pq-converted-utf8 0)
(def %pq-converted-enum 4)
(def %pq-converted-decimal 5)
(def %pq-converted-date 6)
(def %pq-converted-time-millis 7)
(def %pq-converted-time-micros 8)
(def %pq-converted-timestamp-millis 9)
(def %pq-converted-timestamp-micros 10)
(def %pq-converted-json 19)
(def %pq-converted-bson 20)
(def %pq-converted-interval 21)
(def %pq-logical-string 1)
(def %pq-logical-enum 4)
(def %pq-logical-decimal 5)
(def %pq-logical-date 6)
(def %pq-logical-time 7)
(def %pq-logical-timestamp 8)
(def %pq-logical-integer 10)
(def %pq-logical-unknown 11)
(def %pq-logical-json 12)
(def %pq-logical-bson 13)
(def %pq-logical-uuid 14)
(def %pq-logical-float16 15)

; What says a group is a map or a list: a converted type, a logical type
(def %pq-converted-map 1)
(def %pq-converted-map-key-value 2)
(def %pq-converted-list 3)
(def %pq-logical-map 2)
(def %pq-logical-list 3)

; A time unit's numbers: thousandths, millionths and billionths of a second
(def %pq-millis 1)
(def %pq-micros 2)
(def %pq-nanos 3)

; What turns a time or a timestamp of UNIT, a logical type's struct of one
; field, into microseconds; NAME is the type refused when it is in
; nanoseconds
(def %pq-to-micros
  (fn (_ unit name)
    (let ((n (first (first unit))))
      (match
        ((= n %pq-nanos) (%pq-refuse-type name))
        ((= n %pq-millis) %pq-thousand)
        (#t %pq-same)))))

; The INTERVAL of twelve BYTES: its months, its days and its thousandths
; of a second, four bytes each
(def %pq-interval
  (fn (_ bytes)
    (let ((part (fn (_ from)
                  (List fold (fn (_ acc b) (+ (* acc 256) b)) 0
                             (List reverse (List take 4 (List drop from bytes)))))))
      (list (part 0) (part 4) (%pq-thousand (part 8))))))

; A schema element E's type as the engine has it and what makes a value of
; it from one read as the physical type: (TYPE . CONVERT).  The logical
; type is asked first, then the converted type of files written before
; there was one, then the physical type alone.
(def %pq-column-type
  (fn (_ e)
    (let ((physical (%pq-field e 1)) (converted (%pq-field e 6))
          (logical (%pq-field e 10)))
      (let ((kind (if (null? logical) () (first (first logical))))
            (body (if (null? logical) () (rest (first logical)))))
        (let ((is (fn (_ k) (and (not (null? kind)) (= kind k))))
              (was (fn (_ c) (and (not (null? converted)) (= converted c))))
              (whole (if (null? converted) ()
                       (List find (fn (_ row) (= (first row) converted))
                                  %pq-converted-integers))))
          (match
            ((is %pq-logical-uuid) (%pq-refuse-type "UUID"))
            ((is %pq-logical-float16) (%pq-refuse-type "FLOAT16"))
            ((or (is %pq-logical-json) (was %pq-converted-json)) (%pq-refuse-type "JSON"))
            ((or (is %pq-logical-bson) (was %pq-converted-bson)) (%pq-refuse-type "BSON"))
            ((was %pq-converted-interval) (pair (lit interval) %pq-interval))
            ((is %pq-logical-unknown) (pair (lit null) %pq-same))
            ((int= physical %pq-boolean) (pair (lit boolean) %pq-same))
            ((or (is %pq-logical-decimal) (was %pq-converted-decimal))
              (pair (list (lit decimal)
                          (if (is %pq-logical-decimal) (%pq-field body 2) (%pq-field e 8))
                          (if (is %pq-logical-decimal) (%pq-field body 1) (%pq-field e 7)))
                    (if (int< physical %pq-type-int96) %pq-same %pq-signed)))
            ((or (is %pq-logical-date) (was %pq-converted-date)) (pair (lit date) %pq-same))
            ((is %pq-logical-timestamp)
              (pair (if (%pq-field body 1) (lit timestamptz) (lit timestamp))
                    (%pq-to-micros (%pq-field body 2) "TIMESTAMP_NS")))
            ((was %pq-converted-timestamp-millis) (pair (lit timestamp) %pq-thousand))
            ((was %pq-converted-timestamp-micros) (pair (lit timestamp) %pq-same))
            ((is %pq-logical-time)
              (if (%pq-field body 1) (%pq-refuse-type "TIME WITH TIME ZONE")
                (pair (lit time) (%pq-to-micros (%pq-field body 2) "TIME_NS"))))
            ((was %pq-converted-time-millis) (pair (lit time) %pq-thousand))
            ((was %pq-converted-time-micros) (pair (lit time) %pq-same))
            ((is %pq-logical-integer)
              (let ((row (List find (fn (_ r) (= (first r) (%pq-field body 1)))
                                    %pq-integer-types)))
                (if (%pq-field body 2) (pair (List second row) %pq-same)
                  (pair (List third row) (%pq-unsigned physical)))))
            ((not (null? whole))
              (let ((row (List find (fn (_ r) (= (first r) (List second whole)))
                                    %pq-integer-types)))
                (if (List third whole) (pair (List second row) %pq-same)
                  (pair (List third row) (%pq-unsigned physical)))))
            ((int= physical %pq-type-int32) (pair (lit integer) %pq-same))
            ((int= physical %pq-type-int64) (pair (lit bigint) %pq-same))
            ((int= physical %pq-type-int96) (pair (lit timestamp) %pq-same))
            ((int= physical %pq-type-float) (pair (lit real) %pq-same))
            ((int= physical %pq-type-double) (pair (lit double) %pq-same))
            ((and (int= physical %pq-type-byte-array)
                  (or (is %pq-logical-string) (was %pq-converted-utf8)
                      (is %pq-logical-enum) (was %pq-converted-enum)))
              (pair (lit varchar) %pq-text))
            (#t (pair (lit blob) sql-bytes-blob))))))))

; --- values ------------------------------------------------------------------

; The day an INT96's count of days starts from, the first of 1970 as a
; Julian day, and the microseconds of a day
(def %pq-julian-epoch 2440588)
(def %pq-micros-day 86400000000)

; One value of the PHYSICAL type, plain, at AT: (VALUE . the place after).
; A fixed array is LENGTH bytes; an INT96, a time of day in nanoseconds
; and a Julian day, is the timestamp it was written for, in microseconds.
(def %pq-plain-value
  (fn (_ buf at physical length)
    (match
      ((int= physical %pq-type-int32) (pair (%pq-int32 buf at) (int+ at 4)))
      ((int= physical %pq-type-int64) (pair (%pq-int64 buf at) (int+ at 8)))
      ((int= physical %pq-type-double)
        (pair (sql-double-bytes (%pq-bytes-reversed buf at 8)) (int+ at 8)))
      ((int= physical %pq-type-float)
        (pair (sql-single-bytes (%pq-bytes-reversed buf at 4)) (int+ at 4)))
      ((int= physical %pq-type-byte-array)
        (let ((n (%pq-uint buf at 4)))
          (pair (%pq-bytes buf (int+ at 4) n) (int+ at (int+ 4 n)))))
      ((int= physical %pq-type-fixed) (pair (%pq-bytes buf at length) (int+ at length)))
      ((int= physical %pq-type-int96)
        (pair (+ (* (- (%pq-uint buf (int+ at 8) 4) %pq-julian-epoch) %pq-micros-day)
                 (Num quotient (%pq-uint64 buf at) 1000))
              (int+ at 12)))
      (#t (error "Invalid Input Error: a column of the Parquet file has no type")))))

; N plain values from AT, in order.  A BOOLEAN is a bit, the lowest of a
; byte first.
(def %pq-plain-values
  (fn (_ buf at physical length n)
    (if (int= physical %pq-boolean)
      ((fn (self i acc)
         (if (int< i 0) acc
           (self (int- i 1)
                 (pair (int= (int& (int>> (%pq-byte buf (int+ at (int>> i 3))) (int& i 7)) 1) 1)
                       acc))))
       (int- n 1) ())
      ((fn (self at left acc)
         (if (int< left 1) (List reverse acc)
           (let ((v (%pq-plain-value buf at physical length)))
             (self (rest v) (int- left 1) (pair (first v) acc)))))
       at n ()))))

; N values of WIDTH bits each, packed from AT, the lowest bit of a byte
; first, put ahead of ACC, the last first
(def %pq-unpacked
  (fn (_ buf at width n acc)
    (let ((mask (int- (int<< 1 width) 1)))
      ((fn (self i acc)
         (if (int= i n) acc
           (let ((bit (int* i width)))
             (self (int+ i 1)
                   (pair (int& (int>> (%pq-uint buf (int+ at (int>> bit 3))
                                                (int>> (int+ (int+ (int& bit 7) width) 7) 3))
                                      (int& bit 7))
                               mask)
                         acc)))))
       0 acc))))

; The same, WIDTH more than the machine's numbers can be shifted by: the
; bytes of each are read as one number through the tower, and its bits
; taken from it
(def %pq-unpacked-wide
  (fn (_ buf at width n acc)
    (let ((span (List fold (fn (_ acc b) (* acc 2)) 1 (List range 0 width))))
      ((fn (self i acc)
         (if (int= i n) acc
           (let ((bit (* i width)))
             (let ((bytes (%pq-bytes-reversed buf (+ at (Num quotient bit 8))
                                              (Num quotient (+ (Num remainder bit 8) width 7) 8))))
               (self (int+ i 1)
                     (pair (Num remainder
                             (Num quotient (List fold (fn (_ acc b) (+ (* acc 256) b)) 0 bytes)
                                           (Vector ref (Num remainder bit 8) %pq-bit-places))
                             span)
                           acc))))))
       0 acc))))

; The widest numbers %pq-unpacked takes: what five bytes hold with seven
; bits passed over
(def %pq-narrow-width 33)

; COUNT numbers of WIDTH bits from AT, before END, as the runs they are
; written in.  A run's first number is a varint: odd, it is that many
; eights of packed numbers, halved; even, it is how many times, halved,
; the one number after it, in whole bytes, repeats.
(def %pq-runs
  (fn (_ buf at end width count)
    (let ((bytes (int>> (int+ width 7) 3)))
      ((fn (self at left acc)
         (match
           ((int< left 1) (List reverse acc))
           ((not (int< at end))
             (error "Invalid Input Error: a page of the Parquet file ends before its values"))
           (#t
             (let ((head (%pq-varint buf at)))
               (let ((n (int>> (first head) 1)) (at (rest head)))
                 (if (int= (int& (first head) 1) 1)
                   (let ((take (if (int< left (int* n 8)) left (int* n 8))))
                     (self (int+ at (int* n width)) (int- left take)
                           (%pq-unpacked buf at width take acc)))
                   (let ((take (if (int< left n) left n))
                         (v (%pq-uint buf at bytes)))
                     (self (int+ at bytes) (int- left take)
                           ((fn (again k acc) (if (int< k 1) acc (again (int- k 1) (pair v acc))))
                            take acc)))))))))
       at count ()))))

; --- the encodings of differences and of split bytes -------------------------

; A whole number of WIDE bytes, as a number with a sign: what a sum of
; differences comes to, two's complement having wrapped it.  One already
; in the column's range, as nearly every sum is, is taken as it is.
(def %pq-wrapped
  (fn (_ n span)
    (match
      ; a machine number is in the range of a column as wide as a word or
      ; wider, and one of 32 bits is compared without the tower
      ((and (Float integer? n) (not (Float integer? span))) n)
      ((and (Float integer? n) (int< n %pq-2^31) (not (int< n %pq-least-32))) n)
      (#t
        (let ((half (if (= span %pq-2^32) %pq-2^31 %pq-2^63)))
          (let ((u (- n (* span (Num quotient n span)))))
            (let ((u (if (< u 0) (+ u span) u)))
              (if (< u half) u (- u span)))))))))

; The whole numbers at AT written as their differences, as (VALUES . the
; place after them).  A header says how many values a block has, in how
; many miniblocks, how many in all and the first; each block then gives
; the least difference in it, a byte to each miniblock saying how many
; bits it takes, and the miniblocks, each difference less that least.  A
; miniblock of no value is not written.  SPAN is two to the bits of the
; column's numbers, for a sum that passes their greatest.
(def %pq-deltas
  (fn (_ buf at span)
    (let ((size (%pq-varint buf at)))
      (let ((parts (%pq-varint buf (rest size))))
        (let ((total (%pq-varint buf (rest parts))))
          (let ((first-value (%pq-varint buf (rest total)))
                (per (Num quotient (first size) (first parts))))
            ((fn (self at left last acc)
               (if (< left 1) (pair (List reverse acc) at)
                 ; a sweep at each block, as x sweeps only when asked
                 (let ((least (do (Heap collect) (%pq-varint buf at))))
                   (let ((widths (%pq-bytes buf (rest least) (first parts)))
                         (low (%pq-zigzag (first least))))
                     ((fn (mini at widths left last acc)
                        (if (or (null? widths) (< left 1))
                          (self at left last acc)
                          (let ((width (first widths)) (take (if (< left per) left per)))
                            (let ((diffs (List reverse
                                           (if (int< width %pq-narrow-width)
                                             (%pq-unpacked buf at width take ())
                                             (%pq-unpacked-wide buf at width take ())))))
                              (let ((sums (List fold
                                            (fn (_ run d)
                                              (pair (%pq-wrapped (+ (first run) low d) span) run))
                                            (list last) diffs)))
                                (mini (+ at (Num quotient (* per width) 8)) (rest widths)
                                      (- left take) (first sums)
                                      (List append (List take (- (List length sums) 1) sums) acc)))))))
                      (+ (rest least) (first parts)) widths left last acc)))))
             (rest first-value) (- (first total) 1) (%pq-zigzag (first first-value))
             (list (%pq-zigzag (first first-value))))))))))

; The texts at AT, their lengths as differences and then their bytes one
; after another, as (VALUES . the place after them)
(def %pq-delta-lengths
  (fn (_ buf at)
    (let ((lengths (%pq-deltas buf at %pq-2^32)))
      ((fn (self lengths at acc)
         (if (null? lengths) (pair (List reverse acc) at)
           (self (rest lengths) (int+ at (first lengths))
                 (pair (%pq-bytes buf at (first lengths)) acc))))
       (first lengths) (rest lengths) ()))))

; The texts at AT written by their shared starts, as (VALUES . the place
; after them): how many bytes each shares with the text before it, as
; differences, then the rest of each, as their lengths and their bytes.
; A page's first text shares nothing.
(def %pq-delta-texts
  (fn (_ buf at)
    (let ((starts (%pq-deltas buf at %pq-2^32)))
      (let ((rests (%pq-delta-lengths buf (rest starts))))
        ((fn (self shared ends last acc)
           (if (null? shared) (pair (List reverse acc) (rest rests))
             (let ((text (List append (List take (first shared) last) (first ends))))
               (self (rest shared) (rest ends) text (pair text acc)))))
         (first starts) (first rests) () ())))))

; How many bytes a value of PHYSICAL takes, LENGTH for a fixed array
(def %pq-physical-size
  (fn (_ physical length)
    (match
      ((or (int= physical %pq-type-int32) (int= physical %pq-type-float)) 4)
      ((or (int= physical %pq-type-int64) (int= physical %pq-type-double)) 8)
      ((int= physical %pq-type-fixed) length)
      (#t (error "Not implemented Error: a Parquet column of byte arrays split into streams")))))

; N values at AT of PHYSICAL, each byte of each in the stream of its place:
; the first bytes of all of them, then the second bytes, and on
(def %pq-split-values
  (fn (_ buf at physical length n)
    (let ((k (%pq-physical-size physical length)))
      (List map
        (fn (_ i)
          (let ((bytes (List map (fn (_ j) (%pq-byte buf (int+ at (int+ (int* j n) i))))
                                 (List range 0 k))))
            (match
              ((int= physical %pq-type-double) (sql-double-bytes (List reverse bytes)))
              ((int= physical %pq-type-float) (sql-single-bytes (List reverse bytes)))
              ((int= physical %pq-type-fixed) bytes)
              (#t (%pq-wrapped (List fold-right (fn (_ acc b) (+ (* acc 256) b)) 0 bytes)
                               (if (int= physical %pq-type-int32) %pq-2^32 %pq-2^64))))))
        (List range 0 n)))))

; VALUES with a NULL wherever LEVELS, a number to a row, has a 0
(def %pq-with-nulls
  (fn (_ levels values)
    ((fn (self levels values acc)
       (match
         ((null? levels) (List reverse acc))
         ((int= (first levels) 0) (self (rest levels) values (pair () acc)))
         (#t (self (rest levels) (rest values) (pair (first values) acc)))))
     levels values ())))

; --- pages -------------------------------------------------------------------

; A gzip member's flags for what its header holds after its ten bytes
(def %pq-gzip-crc 2)
(def %pq-gzip-extra 4)
(def %pq-gzip-name 8)
(def %pq-gzip-comment 16)
(def %pq-gzip-head 10)
(def %pq-gzip-tail 8)

; The place after the text ended by a NUL at AT
(def %pq-past-nul
  (fn (self buf at) (if (int= (%pq-byte buf at) 0) (int+ at 1) (self buf (int+ at 1)))))

; The N bytes of BUF from AT, one gzip member, as (BUFFER . 0) of what it
; holds
(def %pq-gunzip
  (fn (_ buf at n)
    (unless (and (int= (%pq-byte buf at) 31) (int= (%pq-byte buf (int+ at 1)) 139))
      (error "Invalid Input Error: a page of the Parquet file is not the gzip it says"))
    (let ((flags (%pq-byte buf (int+ at 3))))
      (let ((has (fn (_ flag) (not (int= (int& flags flag) 0))))
            (a (int+ at %pq-gzip-head)))
        (let ((b (if (has %pq-gzip-extra) (int+ a (int+ 2 (%pq-uint buf a 2))) a)))
          (let ((c (if (has %pq-gzip-name) (%pq-past-nul buf b) b)))
            (let ((d (if (has %pq-gzip-comment) (%pq-past-nul buf c) c)))
              (let ((start (if (has %pq-gzip-crc) (int+ d 2) d)))
                (pair (first (Inflate raw buf start
                                      (int- (int- (int+ at n) start) %pq-gzip-tail)))
                      0)))))))))

; The N bytes at AT as CODEC leaves them read: (BUFFER . PLACE)
(def %pq-decompressed
  (fn (_ buf at n codec)
    (match
      ((= codec %pq-uncompressed) (pair buf at))
      ((= codec %pq-snappy) (pair (first (Snappy decode buf at n)) 0))
      ((= codec %pq-gzip) (%pq-gunzip buf at n))
      ((= codec %pq-zstd) (pair (first (Zstd decode buf at n)) 0))
      (#t (error (Str8 append "Not implemented Error: a Parquet file compressed with "
                              (%pq-named %pq-codecs codec)))))))

; PRESENT values at AT, before END, in ENCODING: plain, numbers of DICT's
; values behind a byte that says their width, or, for a BOOLEAN, runs
; behind their length.  COLUMN is (PHYSICAL LENGTH CONVERT).
(def %pq-page-values
  (fn (_ buf at end encoding present column dict)
    (match
      ((= encoding %pq-plain)
        (List map (List third column)
                  (%pq-plain-values buf at (first column) (List second column) present)))
      ((or (= encoding %pq-plain-dictionary) (= encoding %pq-rle-dictionary))
        (do (when (null? dict)
              (error "Invalid Input Error: a page of the Parquet file has no dictionary"))
            (List map (fn (_ i) (Vector ref i dict))
                      (%pq-runs buf (int+ at 1) end (%pq-byte buf at) present))))
      ((and (= encoding %pq-rle) (int= (first column) %pq-boolean))
        (List map (fn (_ bit) (int= bit 1))
                  (%pq-runs buf (int+ at 4) end 1 present)))
      ((and (= encoding %pq-delta-binary-packed)
            (or (int= (first column) %pq-type-int32) (int= (first column) %pq-type-int64)))
        (List map (List third column)
                  (List take present
                    (first (%pq-deltas buf at (if (int= (first column) %pq-type-int32)
                                                %pq-2^32 %pq-2^64))))))
      ((and (= encoding %pq-delta-length-byte-array) (int= (first column) %pq-type-byte-array))
        (List map (List third column) (List take present (first (%pq-delta-lengths buf at)))))
      ((and (= encoding %pq-delta-byte-array)
            (or (int= (first column) %pq-type-byte-array) (int= (first column) %pq-type-fixed)))
        (List map (List third column) (List take present (first (%pq-delta-texts buf at)))))
      ((= encoding %pq-byte-stream-split)
        (List map (List third column)
                  (%pq-split-values buf at (first column) (List second column) present)))
      (#t (error (Str8 append "Not implemented Error: a Parquet page encoded as "
                              (%pq-named %pq-encodings encoding)))))))

; How many of LEVELS are a value's
(def %pq-present
  (fn (_ levels) (List fold (fn (_ acc l) (int+ acc l)) 0 levels)))

; How many bits a level up to MOST takes
(def %pq-level-width
  (fn (self most) (if (int< most 1) 0 (int+ 1 (self (int>> most 1))))))

; N levels up to MOST at AT, behind their length, as (LEVELS . the place
; after them); none written when MOST is 0, every one of them 0
(def %pq-levels-behind
  (fn (_ buf at most n)
    (if (int< most 1) (pair (List map (fn (_ i) 0) (List range 0 n)) at)
      (let ((length (%pq-uint buf at 4)))
        (pair (%pq-runs buf (int+ at 4) (int+ (int+ at 4) length) (%pq-level-width most) n)
              (int+ (int+ at 4) length))))))

; The same, LENGTH bytes of them at AT, as a page of the second kind has them
(def %pq-levels-at
  (fn (_ buf at length most n)
    (if (int< most 1) (List map (fn (_ i) 0) (List range 0 n))
      (%pq-runs buf at (int+ at length) (%pq-level-width most) n))))

; A nested column's entries, each (REPEATED DEFINED VALUE): REPS and DEFS
; its levels, VALUES those whose level is the column's whole depth, MOST
(def %pq-entries
  (fn (_ reps defs values most)
    ((fn (self reps defs values acc)
       (match
         ((null? defs) (List reverse acc))
         ((int= (first defs) most)
           (self (rest reps) (rest defs) (rest values)
                 (pair (list (first reps) (first defs) (first values)) acc)))
         (#t (self (rest reps) (rest defs) values
                   (pair (list (first reps) (first defs) ()) acc)))))
     reps defs values ())))

; How many of DEFS are as deep as MOST
(def %pq-reaching
  (fn (_ defs most)
    (List fold (fn (_ acc d) (if (int= d most) (int+ acc 1) acc)) 0 defs)))

; A data page's values, a NULL among them where there is one.  The page is
; SIZE bytes at AT, HEADER its DataPageHeader: the levels behind their
; length when the column may hold a NULL, then the values, all of it
; compressed as one.  LEVELS is whether the column may hold a NULL, or
; for a column inside a list or a struct (MOST-REPEATED . MOST-DEFINED),
; and then the page is its entries: the levels each repeats and is
; defined at, the repeated first, then the values.
(def %pq-page
  (fn (_ buf at size header codec column optional dict)
    (let ((page (%pq-decompressed buf at size codec))
          (n (%pq-field header 1)))
      (let ((data (first page)) (from (rest page)))
        (let ((end (if (= codec %pq-uncompressed) (int+ at size)
                     (int+ from (%pq-field header 0)))))
          (match
            ((pair? optional)
              (let ((reps (%pq-levels-behind data from (first optional) n)))
                (let ((defs (%pq-levels-behind data (rest reps) (rest optional) n)))
                  (%pq-entries (first reps) (first defs)
                    (%pq-page-values data (rest defs) end (%pq-field header 2)
                                     (%pq-reaching (first defs) (rest optional)) column dict)
                    (rest optional)))))
            (optional
              (let ((length (%pq-uint data from 4)))
                (let ((levels (%pq-runs data (int+ from 4) (int+ (int+ from 4) length) 1 n)))
                  (%pq-with-nulls levels
                    (%pq-page-values data (int+ (int+ from 4) length) end (%pq-field header 2)
                                     (%pq-present levels) column dict)))))
            (#t (%pq-page-values data from end (%pq-field header 2) n column dict))))))))

; The same of a page of the second kind, HEADER its DataPageHeaderV2: the
; levels are as they are, the repeated then the defined, their lengths in
; the header, and only the values after them compressed, when the header
; does not say they are not
(def %pq-page-v2
  (fn (_ buf at size header codec column optional dict)
    (let ((n (%pq-field header 1))
          (skip (int+ (%pq-field header 5) (%pq-field header 6)))
          (packed (not (eq? (%pq-field header 7) #f))))
      (let ((levels (if (and optional (not (pair? optional)))
                      (%pq-runs buf (int+ at (%pq-field header 6)) (int+ at skip) 1 n)
                      ()))
            (page (%pq-decompressed buf (int+ at skip) (int- size skip)
                                    (if packed codec %pq-uncompressed))))
        (let ((end (if (and packed (not (= codec %pq-uncompressed)))
                     (int+ (rest page) (int- (%pq-field header 0) skip))
                     (int+ at size))))
          (match
            ((pair? optional)
              (let ((reps (%pq-levels-at buf at (%pq-field header 6) (first optional) n))
                    (defs (%pq-levels-at buf (int+ at (%pq-field header 6)) (%pq-field header 5)
                                         (rest optional) n)))
                (%pq-entries reps defs
                  (%pq-page-values (first page) (rest page) end (%pq-field header 4)
                                   (%pq-reaching defs (rest optional)) column dict)
                  (rest optional))))
            (optional
              (%pq-with-nulls levels
                (%pq-page-values (first page) (rest page) end (%pq-field header 4)
                                 (%pq-present levels) column dict)))
            (#t (%pq-page-values (first page) (rest page) end (%pq-field header 4)
                                 n column dict))))))))

; --- a column of a row group -------------------------------------------------

; A column chunk's values, in order.  META is its ColumnMetaData and
; COLUMN (PHYSICAL LENGTH CONVERT).  Its pages follow one another from its
; dictionary page, when it has one, until every value it says it holds is
; read.
(def %pq-chunk
  (fn (_ buf meta column optional)
    (let ((codec (%pq-field meta 4))
          (start (let ((data (%pq-field meta 9)) (dict (%pq-field meta 11)))
                   (if (and (not (null? dict)) (> dict 0) (< dict data)) dict data))))
      ((fn (self at left dict pages)
         (if (< left 1)
           (List fold (fn (_ acc page) (List append page acc)) () pages)
           ; a sweep at each page, as x sweeps only when asked
           (let ((head (do (Heap collect) (%pq-struct buf at))))
             (let ((header (first head)) (body (rest head)))
               (let ((kind (%pq-field header 1))
                     (size (%pq-field header 3))
                     ; a data page's header with the page's size once
                     ; decompressed held under 0, a number no field has
                     (sized (fn (_ h) (pair (pair 0 (%pq-field header 2)) h))))
                 (match
                   ((= kind %pq-dictionary-page)
                     (let ((page (%pq-decompressed buf body size codec))
                           (n (%pq-field (%pq-field header 7) 1)))
                       (self (+ body size) left
                             (Vector from-list
                               (List map (List third column)
                                 (%pq-plain-values (first page) (rest page) (first column)
                                                   (List second column) n)))
                             pages)))
                   ((= kind %pq-data-page)
                     (let ((h (%pq-field header 5)))
                       (self (+ body size) (- left (%pq-field h 1)) dict
                             (pair (%pq-page buf body size (sized h) codec column optional dict)
                                   pages))))
                   ((= kind %pq-data-page-v2)
                     (let ((h (%pq-field header 8)))
                       (self (+ body size) (- left (%pq-field h 1)) dict
                             (pair (%pq-page-v2 buf body size (sized h) codec column optional dict)
                                   pages))))
                   (#t (self (+ body size) left dict pages))))))))
       start (%pq-field meta 5) () ()))))

; --- columns inside lists and structs ----------------------------------------

; The node of the schema that SCHEMA starts with, the elements after it in
; their order, and the number of the column after its own: (NODE SCHEMA
; LEAF).  DEF and REP are the levels of the node above it, LEAF the number
; of its first column.  A node is one of
;   (leaf NAME TYPE DEF REP NUMBER (PHYSICAL LENGTH CONVERT))
;   (struct NAME TYPE DEF REP CHILDREN)
;   (list NAME TYPE DEF REP ELEMENT)
; DEF the level a value of it is defined at; for a list REP the level its
; elements repeat at.  A list is written as DuckDB and the format's own
; rules write it: a group said to be a list, holding one repeated group,
; holding the element.
(def %pq-node
  (fn (self buf schema def rep leaf)
    (let ((e (first schema)))
      (let ((children (%pq-field e 5)) (repeats (%pq-field e 3))
            (converted (%pq-field e 6)) (logical (%pq-field e 10))
            (name (%pq-name buf (%pq-field e 4))))
        (let ((kind (if (null? logical) () (first (first logical))))
              (d (if (and (not (null? repeats)) (= repeats %pq-optional)) (int+ def 1) def)))
          (match
            ((and (not (null? repeats)) (= repeats %pq-repeated))
              (error "Not implemented Error: a Parquet column repeated outside a list"))
            ((or (null? children) (< children 1))
              (let ((type (%pq-column-type e)))
                (list (list (lit leaf) name (first type) d rep leaf
                            (list (%pq-field e 1) (%pq-field e 2) (rest type)))
                      (rest schema) (int+ leaf 1))))
            ((or (and (not (null? converted))
                      (or (= converted %pq-converted-map) (= converted %pq-converted-map-key-value)))
                 (and (not (null? kind)) (= kind %pq-logical-map)))
              (error "Not implemented Error: a Parquet column of maps"))
            ((or (and (not (null? converted)) (= converted %pq-converted-list))
                 (and (not (null? kind)) (= kind %pq-logical-list)))
              (let ((group (if (null? (rest schema)) () (first (rest schema)))))
                (unless (and (= children 1) (not (null? group))
                             (not (null? (%pq-field group 3)))
                             (= (%pq-field group 3) %pq-repeated)
                             (not (null? (%pq-field group 5))) (= (%pq-field group 5) 1))
                  (error "Not implemented Error: a Parquet list written in another form"))
                (let ((held (self buf (rest (rest schema)) (int+ d 1) (int+ rep 1) leaf)))
                  (let ((element (first held)))
                    (list (list (lit list) name (list (lit list) (List third element))
                                d (int+ rep 1) element)
                          (List second held) (List third held))))))
            (#t
              ((fn (more n schema leaf acc)
                 (if (int< n 1)
                   (let ((fields (List reverse acc)))
                     (list (list (lit struct) name
                                 (pair (lit struct)
                                       (List map (fn (_ f) (list (List second f) (List third f)))
                                                 fields))
                                 d rep fields)
                           schema leaf))
                   (let ((held (self buf schema d rep leaf)))
                     (more (int- n 1) (List second held) (List third held)
                           (pair (first held) acc)))))
               children (rest schema) leaf ()))))))))

; The nodes of SCHEMA, the footer's list of elements, under its root
(def %pq-nodes
  (fn (_ buf schema)
    ((fn (self schema leaf acc)
       (if (null? schema) (List reverse acc)
         (let ((held (%pq-node buf schema 0 0 leaf)))
           (self (List second held) (List third held) (pair (first held) acc)))))
     (rest schema) 0 ())))

; The leaves under NODE, in their order
(def %pq-leaves
  (fn (self node)
    (match
      ((eq? (first node) (lit leaf)) (list node))
      ((eq? (first node) (lit list)) (self (List ref 5 node)))
      (#t (List fold (fn (_ acc child) (List append acc (self child))) ()
                     (List ref 5 node))))))

; ENTRIES in runs, one where an entry repeats at LEVEL or above it
(def %pq-split
  (fn (_ entries level)
    (List reverse
      (List map (fn (_ run) (List reverse run))
        (List fold
          (fn (_ acc e)
            (if (and (not (null? acc)) (int< level (first e)))
              (pair (pair e (first acc)) (rest acc))
              (pair (list e) acc)))
          () entries)))))

; The value of NODE that GROUPS hold, the entries of each of its leaves for
; it, as sql/eval holds it: a list boxed, a struct its fields in order
(def %pq-assembled
  (fn (self node groups)
    (let ((e (first (first groups))) (def (List ref 3 node)))
      (match
        ((eq? (first node) (lit leaf)) (if (int= (List second e) def) (List third e) ()))
        ((int< (List second e) def) ())
        ((eq? (first node) (lit struct))
          ((fn (more children groups acc)
             (if (null? children) (List reverse acc)
               (let ((n (List length (%pq-leaves (first children)))))
                 (more (rest children) (List drop n groups)
                       (pair (self (first children) (List take n groups)) acc)))))
           (List ref 5 node) groups ()))
        ((int= (List second e) def) (list ()))
        (#t
          (list (List map (fn (_ each) (self (List ref 5 node) each))
                          (List transpose
                            (List map (fn (_ g) (%pq-split g (List ref 4 node))) groups)))))))))

; --- the file ----------------------------------------------------------------

; What a Parquet file starts and ends with, what one encrypted ends with,
; and how many bytes the end is: the footer's length and those four
(def %pq-magic (list 80 65 82 49))
(def %pq-magic-encrypted (list 80 65 82 69))
(def %pq-tail 8)

; The footer of the SIZE bytes of BUF: the file's FileMetaData
(def %pq-footer
  (fn (_ buf size)
    (when (and (>= size 12) (equal? (%pq-bytes buf (- size 4) 4) %pq-magic-encrypted))
      (error "Not implemented Error: a Parquet file that is encrypted"))
    (unless (and (>= size 12) (equal? (%pq-bytes buf 0 4) %pq-magic)
                 (equal? (%pq-bytes buf (- size 4) 4) %pq-magic))
      (error "Invalid Input Error: the file is not a Parquet file"))
    (first (%pq-struct buf (- size %pq-tail (%pq-uint buf (- size %pq-tail) 4))))))

; The table the Parquet file at PATH is: (NAMES TYPES ROWS), each row a
; list of sql/eval's values.  It takes no option.  A column at the top is
; read as it is; one inside a list or a struct as its entries, which make
; each row's value of the column at the top they are in.
(def sql-parquet-read
  (fn (_ path options)
    (unless (null? options)
      (error (Str8 append "Binder Error: Invalid named parameter \"" (first (first options))
                          "\" for function read_parquet")))
    (let ((buf (File read-all path))
          (size (Assoc get (lit size) (File stat path))))
      (let ((footer (%pq-footer buf size)))
        (let ((nodes (%pq-nodes buf (%pq-field footer 2)))
              (groups (%pq-field footer 4)))
          (let ((chunks
                  (fn (_ leaf levels)
                    (List fold
                      (fn (_ acc group)
                        (let ((chunk (List ref (List ref 5 leaf) (%pq-field group 1))))
                          (unless (null? (%pq-field chunk 1))
                            (error "Not implemented Error: a Parquet file whose columns are in other files"))
                          (List append acc
                            (%pq-chunk buf (%pq-field chunk 3) (List ref 6 leaf) levels))))
                      () groups))))
            (let ((values
                    (List map
                      (fn (_ node)
                        (List map (fn (_ v) (pair (List third node) v))
                          (if (eq? (first node) (lit leaf))
                            (chunks node (int= (List ref 3 node) 1))
                            (List map (fn (_ row) (%pq-assembled node row))
                              (List transpose
                                (List map
                                  (fn (_ leaf)
                                    (%pq-split (chunks leaf (pair (List ref 4 leaf) (List ref 3 leaf)))
                                               0))
                                  (%pq-leaves node)))))))
                      nodes)))
              (list (List map (fn (_ n) (List second n)) nodes)
                    (List map (fn (_ n) (List third n)) nodes)
                    (if (or (null? values) (null? (first values))) ()
                      (List transpose values))))))))))

; --- writing: numbers and Thrift ---------------------------------------------

; Below this a number is taken apart by the machine's own operations on
; any machine
(def %pq-small 1073741824)

; Two to the power of the bits in K bytes
(def %pq-span (fn (self k) (if (= k 0) 1 (* 256 (self (- k 1))))))

; N put to the writer W as its K lowest bytes, the lowest first, one below
; zero in two's complement
(def %pq-put-number!
  (fn (_ w n k)
    (if (and (>= n 0) (< n %pq-small))
      ((fn (self left n)
         (unless (int= left 0)
           (Bytes put-u8 w (int& n 255))
           (self (int- left 1) (int>> n 8))))
       k n)
      ((fn (self left n)
         (unless (int= left 0)
           (Bytes put-u8 w (Num remainder n 256))
           (self (int- left 1) (Num quotient n 256))))
       k (if (< n 0) (+ n (%pq-span k)) n)))))

; BYTES, a list, put to W
(def %pq-put-bytes!
  (fn (_ w bytes) (List for-each (fn (_ b) (Bytes put-u8 w b)) bytes)))

; N, not below zero, put to W as a varint
(def %pq-put-varint!
  (fn (self w n)
    (if (< n 128) (Bytes put-u8 w n)
      (do (Bytes put-u8 w (+ 128 (Num remainder n 128)))
          (self w (Num quotient n 128))))))

; A value V of the Thrift type KIND put to W.  A binary is a text; a list
; (KIND VALUE ...); a struct its fields, each (NUMBER KIND VALUE), by
; number, none more than fifteen past the one before it.  A truth is all
; in its kind.
(def %pq-put-value!
  (fn (self w kind v)
    (match
      ((int< kind %pq-thrift-byte) ())
      ((int= kind %pq-thrift-byte) (Bytes put-u8 w v))
      ((int< kind %pq-thrift-double)
        (%pq-put-varint! w (if (< v 0) (- (* -2 v) 1) (* 2 v))))
      ((int= kind %pq-thrift-binary)
        (let ((n (str-byte-len v)))
          (%pq-put-varint! w n)
          (Bytes put w (list v 0 n))))
      ((int= kind %pq-thrift-list)
        (let ((n (List length (rest v))))
          (if (int< n %pq-thrift-long-list)
            (Bytes put-u8 w (int+ (int* n 16) (first v)))
            (do (Bytes put-u8 w (int+ (int* %pq-thrift-long-list 16) (first v)))
                (%pq-put-varint! w n)))
          (List for-each (fn (_ e) (self w (first v) e)) (rest v))))
      (#t
        (do (List fold
              (fn (_ last field)
                (Bytes put-u8 w (int+ (int* (int- (first field) last) 16) (List second field)))
                (self w (List second field) (List third field))
                (first field))
              0 v)
            (Bytes put-u8 w 0))))))

; A field of a struct, by its type
(def %pq-int-field (fn (_ id n) (list id %pq-thrift-i32 n)))
(def %pq-long-field (fn (_ id n) (list id %pq-thrift-i64 n)))
(def %pq-text-field (fn (_ id text) (list id %pq-thrift-binary text)))
(def %pq-struct-field (fn (_ id fields) (list id %pq-thrift-struct fields)))
(def %pq-list-field (fn (_ id kind values) (list id %pq-thrift-list (pair kind values))))

; --- writing: a column's type ------------------------------------------------

; How many bytes an INTERVAL is, and a DECIMAL of more digits than eight
; bytes hold
(def %pq-interval-length 12)
(def %pq-decimal-length 16)

; The most digits a DECIMAL has in four bytes, and in eight
(def %pq-decimal-short 9)
(def %pq-decimal-long 18)

; A type, the physical type it is written as, and the converted type that
; says what it is, nil when the physical type says it.  A whole number too
; wide for eight bytes is a DOUBLE, as DuckDB writes it.
(def %pq-written-types
  (list (list (lit boolean) %pq-boolean ())
        (list (lit tinyint) %pq-type-int32 15)
        (list (lit smallint) %pq-type-int32 16)
        (list (lit integer) %pq-type-int32 17)
        (list (lit bigint) %pq-type-int64 18)
        (list (lit utinyint) %pq-type-int32 11)
        (list (lit usmallint) %pq-type-int32 12)
        (list (lit uinteger) %pq-type-int32 13)
        (list (lit ubigint) %pq-type-int64 14)
        (list (lit hugeint) %pq-type-double ())
        (list (lit uhugeint) %pq-type-double ())
        (list (lit real) %pq-type-float ())
        (list (lit double) %pq-type-double ())
        (list (lit varchar) %pq-type-byte-array %pq-converted-utf8)
        (list (lit blob) %pq-type-byte-array ())
        (list (lit date) %pq-type-int32 %pq-converted-date)
        (list (lit time) %pq-type-int64 %pq-converted-time-micros)
        (list (lit timestamp) %pq-type-int64 %pq-converted-timestamp-micros)
        (list (lit timestamptz) %pq-type-int64 %pq-converted-timestamp-micros)
        (list (lit interval) %pq-type-fixed %pq-converted-interval)
        (list (lit null) %pq-type-int32 ())))

(def %pq-decimal? (fn (_ t) (and (pair? t) (eq? (first t) (lit decimal)))))

; The row of %pq-written-types for the type T, a DECIMAL's by its width
(def %pq-written-type
  (fn (_ t)
    (if (%pq-decimal? t)
      (list t
            (match
              ((<= (List second t) %pq-decimal-short) %pq-type-int32)
              ((<= (List second t) %pq-decimal-long) %pq-type-int64)
              (#t %pq-type-fixed))
            %pq-converted-decimal)
      (let ((row (List find (fn (_ r) (eq? (first r) t)) %pq-written-types)))
        (when (null? row)
          (error (Str8 str "Not implemented Error: a Parquet column of the type " t)))
        row))))

; The logical type's field that says more of T than a converted type does;
; nil for a type that needs none.  A time's unit is millionths of a second.
(def %pq-written-logical
  (fn (_ t)
    (let ((moment (fn (_ zoned)
                    (list (list 1 (if zoned %pq-thrift-true %pq-thrift-false) ())
                          (%pq-struct-field 2 (list (%pq-struct-field %pq-micros ())))))))
      (match
        ((%pq-decimal? t)
          (%pq-struct-field %pq-logical-decimal
            (list (%pq-int-field 1 (List third t)) (%pq-int-field 2 (List second t)))))
        ((eq? t (lit time)) (%pq-struct-field %pq-logical-time (moment #f)))
        ((eq? t (lit timestamp)) (%pq-struct-field %pq-logical-timestamp (moment #f)))
        ((eq? t (lit timestamptz)) (%pq-struct-field %pq-logical-timestamp (moment #t)))
        ((eq? t (lit null)) (%pq-struct-field %pq-logical-unknown ()))
        (#t ())))))

; The schema's element for a column NAME of the type T that holds values
(def %pq-leaf-element
  (fn (_ name t)
    (let ((row (%pq-written-type t)) (logical (%pq-written-logical t)))
      (List reject null?
        (list (%pq-int-field 1 (List second row))
              (if (int= (List second row) %pq-type-fixed)
                (%pq-int-field 2 (if (%pq-decimal? t) %pq-decimal-length %pq-interval-length))
                ())
              (%pq-int-field 3 %pq-optional)
              (%pq-text-field 4 name)
              (if (null? (List third row)) () (%pq-int-field 6 (List third row)))
              (if (%pq-decimal? t) (%pq-int-field 7 (List third t)) ())
              (if (%pq-decimal? t) (%pq-int-field 8 (List second t)) ())
              (if (null? logical) () (%pq-struct-field 10 (list logical))))))))

; The element for a group NAME of COUNT children, CONVERTED its converted
; type or nil
(def %pq-group-element
  (fn (_ name repetition count converted)
    (List reject null?
      (list (%pq-int-field 3 repetition) (%pq-text-field 4 name) (%pq-int-field 5 count)
            (if (null? converted) () (%pq-int-field 6 converted))))))

; What a column NAME of the type T is in the file: (ELEMENTS . LEAVES),
; the schema's elements for it in order, and each column that holds values
; as (TYPE PATH STEPS).  PATH is the names from the top to it.  STEPS is
; how a value of it is reached from a value at the top: the symbol list
; for each of a list's elements, a number for that field of a struct.  A
; field without a name, a tuple's, is named by its place as DuckDB names
; it.
(def %pq-written-node
  (fn (self name t path steps)
    (let ((path (List append path (list name))))
      (match
        ((and (pair? t) (eq? (first t) (lit list)))
          (let ((held (self "element" (List second t) (List append path (list "list"))
                            (List append steps (list (lit list))))))
            (pair (pair (%pq-group-element name %pq-optional 1 %pq-converted-list)
                        (pair (%pq-group-element "list" %pq-repeated 1 ()) (first held)))
                  (rest held))))
        ((and (pair? t) (eq? (first t) (lit struct)))
          (do (when (null? (rest t))
                (error "Not implemented Error: a Parquet column of structs with no fields"))
              (let ((held (List map
                            (fn (_ i field)
                              (self (if (= (str-byte-len (first field)) 0)
                                      (Str8 str "element" (+ i 1))
                                      (first field))
                                    (List second field) path (List append steps (list i))))
                            (List range 0 (List length (rest t))) (rest t))))
                (pair (pair (%pq-group-element name %pq-optional (List length held) ())
                            (List flat-map first held))
                      (List flat-map rest held)))))
        ; A value of an ENUM is written as its text
        (#t
          (let ((t (if (sql-enum-type? t) (lit varchar) t)))
            (pair (list (%pq-leaf-element name t)) (list (list t path steps)))))))))

; NAMES with each that an earlier one is, in either case, told from it by
; a number after it, as DuckDB names them
(def %pq-distinct-names
  (fn (_ names)
    (let ((seen (Dict make)))
      (List map
        (fn (_ name)
          (let ((free ((fn (self name)
                         (let ((key (sql-lower name)))
                           (if (not (seen has? key)) name
                             (let ((n (seen get key)))
                               (seen set! key (+ n 1))
                               (self (Str8 str name "_" n))))))
                       name)))
            (seen set! (sql-lower free) 1)
            free))
        names))))

; --- writing: values ---------------------------------------------------------

; The sixteen bytes of N in two's complement, the highest first
(def %pq-wide-bytes
  (fn (_ n)
    ((fn (self left n acc)
       (if (int= left 0) acc
         (self (int- left 1) (Num quotient n 256) (pair (Num remainder n 256) acc))))
     %pq-decimal-length (if (< n 0) (+ n (%pq-span %pq-decimal-length)) n) ())))

; What puts a value of the type T, plain, to a writer.  A BOOLEAN is not a
; whole number of bytes and is %pq-put-bits!'s.
(def %pq-putter
  (fn (_ t)
    (let ((physical (List second (%pq-written-type t)))
          (region (fn (_ w r)
                    (%pq-put-number! w (List third r) 4)
                    (Bytes put w r))))
      (match
        ((eq? t (lit varchar)) (fn (_ w x) (region w (list x 0 (str-byte-len x)))))
        ((eq? t (lit blob)) (fn (_ w x) (region w (Bytes of-hex x))))
        ((eq? t (lit interval))
          (fn (_ w x)
            (when (List any? (fn (_ part) (< part 0)) x)
              (error "IO Error: Parquet files do not support negative intervals"))
            (%pq-put-number! w (first x) 4)
            (%pq-put-number! w (List second x) 4)
            (%pq-put-number! w (Num quotient (List third x) 1000) 4)))
        ((int= physical %pq-type-int32) (fn (_ w x) (%pq-put-number! w x 4)))
        ((int= physical %pq-type-int64) (fn (_ w x) (%pq-put-number! w x 8)))
        ((int= physical %pq-type-fixed) (fn (_ w x) (%pq-put-bytes! w (%pq-wide-bytes x))))
        ((int= physical %pq-type-float)
          (fn (_ w x) (%pq-put-bytes! w (List reverse (sql-single-to-bytes x)))))
        ((eq? t (lit double))
          (fn (_ w x) (%pq-put-bytes! w (List reverse (sql-double-to-bytes x)))))
        (#t
          (fn (_ w x)
            (%pq-put-bytes! w
              (List reverse (sql-double-to-bytes (sql-cast (pair t x) (lit double)))))))))))

; TRUTHS put to W a bit each, the lowest bit of a byte first
(def %pq-put-bits!
  (fn (_ w truths)
    ((fn (self left byte place)
       (match
         ((int= place 256) (do (Bytes put-u8 w byte) (self left 0 1)))
         ((null? left) (unless (int= place 1) (Bytes put-u8 w byte)))
         (#t (self (rest left) (if (first left) (int+ byte place) byte) (int* place 2)))))
     truths 0 1)))

; LEVELS, each below 256, put to W behind their length, as runs: how many
; times a level repeats, doubled, and the level in a byte
(def %pq-put-levels!
  (fn (_ w levels)
    (let ((runs (Bytes writer)))
      ((fn (self left level n)
         (if (and (not (null? left)) (int= (first left) level))
           (self (rest left) level (int+ n 1))
           (do (unless (int= n 0)
                 (%pq-put-varint! runs (int* n 2))
                 (Bytes put-u8 runs level))
               (unless (null? left) (self (rest left) (first left) 1)))))
       levels -1 0)
      (%pq-put-number! w (Bytes size runs) 4)
      (Bytes put w (Bytes written runs)))))

; The entries of V, a value at the top, for the column STEPS lead to, put
; ahead of ACC, the last first: each (REPEATED DEFINED VALUE), as
; %pq-entries has them.  REP is the level V repeats at, DEF how deep what
; holds it is defined, LEVEL how many lists it is inside.
(def %pq-shredded
  (fn (self v steps rep def level acc)
    (match
      ((null? v) (pair (list rep def ()) acc))
      ((null? steps) (pair (list rep (int+ def 1) v) acc))
      ((eq? (first steps) (lit list))
        (if (null? (first v)) (pair (list rep (int+ def 1) ()) acc)
          ((fn (more left rep acc)
             (if (null? left) acc
               (more (rest left) (int+ level 1)
                     (self (first left) (rest steps) rep (int+ def 2) (int+ level 1) acc))))
           (first v) rep acc)))
      (#t (self (List ref (first steps) v) (rest steps) rep (int+ def 1) level acc)))))

; --- writing: the file -------------------------------------------------------

; The compressions written, by the names a statement may say, and those
; DuckDB writes too
(def %pq-written-codecs
  (list (pair "uncompressed" %pq-uncompressed) (pair "snappy" %pq-snappy)
        (pair "gzip" %pq-gzip)))
(def %pq-unwritten-codecs (list "brotli" "lz4" "lz4_raw" "zstd"))

; The region R as CODEC leaves it, a region
(def %pq-compressed
  (fn (_ r codec)
    (match
      ((= codec %pq-snappy)
        (let ((out (Snappy encode (first r) (List second r) (List third r))))
          (list (first out) 0 (List second out))))
      ((= codec %pq-gzip)
        (Gzip feed (Gzip stream) (first r) (List second r) (List third r) #t))
      (#t r))))

; VALUES, a row group's for the column at the top that LEAF, (TYPE PATH
; STEPS), is in, put to W as a page; answers the ColumnChunk that says
; where it is
(def %pq-put-chunk!
  (fn (_ w leaf values codec)
    (let ((t (first leaf)) (steps (List third leaf)) (at (Bytes size w)) (page (Bytes writer)))
      (let ((lists (List length (List filter (fn (_ s) (eq? s (lit list))) steps)))
            (entries (List reverse
                       (List fold (fn (_ acc v) (%pq-shredded v steps 0 0 0 acc)) () values))))
        (let ((most (int+ (int+ (List length steps) lists) 1)))
          (unless (int= lists 0) (%pq-put-levels! page (List map first entries)))
          (%pq-put-levels! page (List map (fn (_ e) (List second e)) entries))
          (let ((present (List map (fn (_ e) (List third e))
                           (List filter (fn (_ e) (int= (List second e) most)) entries))))
            (if (eq? t (lit boolean)) (%pq-put-bits! page present)
              (let ((put! (%pq-putter t)))
                (List for-each (fn (_ x) (put! page x)) present))))
          (let ((packed (%pq-compressed (Bytes written page) codec))
                (count (List length entries)))
            (%pq-put-value! w %pq-thrift-struct
              (list (%pq-int-field 1 %pq-data-page)
                    (%pq-int-field 2 (Bytes size page))
                    (%pq-int-field 3 (List third packed))
                    (%pq-struct-field 5
                      (list (%pq-int-field 1 count) (%pq-int-field 2 %pq-plain)
                            (%pq-int-field 3 %pq-rle) (%pq-int-field 4 %pq-rle)))))
            (let ((header (- (Bytes size w) at)))
              (Bytes put w packed)
              (list (%pq-long-field 2 at)
                    (%pq-struct-field 3
                      (list (%pq-int-field 1 (List second (%pq-written-type t)))
                            (%pq-list-field 2 %pq-thrift-i32 (list %pq-plain %pq-rle))
                            (%pq-list-field 3 %pq-thrift-binary (List second leaf))
                            (%pq-int-field 4 codec)
                            (%pq-long-field 5 count)
                            (%pq-long-field 6 (+ header (Bytes size page)))
                            (%pq-long-field 7 (+ header (List third packed)))
                            (%pq-long-field 9 at)))))))))))

; How many rows a row group has, but for the last: DuckDB's own number
(def %pq-group-rows 122880)

; ROWS put to W as a row group; answers the RowGroup that says where its
; columns are.  TYPES are the columns' at the top, NODES what each is in
; the file.
(def %pq-put-group!
  (fn (_ w types nodes rows codec)
    (let ((at (Bytes size w)))
      (let ((chunks
              (List flat-map %pq-same
                (List map
                  (fn (_ t node column)
                    (let ((values (List map
                                    (fn (_ v)
                                      (if (or (null? (rest v)) (equal? (first v) t)) (rest v)
                                        (sql-cast v t)))
                                    column)))
                      (List map
                        (fn (_ leaf)
                          ; a sweep at each column, as x sweeps only when asked
                          (Heap collect)
                          (%pq-put-chunk! w leaf values codec))
                        (rest node))))
                  types nodes (List transpose rows)))))
        (list (%pq-list-field 1 %pq-thrift-struct chunks)
              (%pq-long-field 2 (- (Bytes size w) at))
              (%pq-long-field 3 (List length rows)))))))

; The codec OPTIONS, each (NAME . VALUE), say, Snappy when none does.
; HEADER is unsaid, or what a statement said of a CSV's.
(def %pq-written-codec
  (fn (_ header options)
    (let ((unknown (if (eq? header (lit unsaid))
                     (List find (fn (_ o) (not (str=? (first o) "compression"))) options)
                     (list "header"))))
      (unless (null? unknown)
        (error (Str8 append "Not implemented Error: Unrecognized option \"" (first unknown)
                            "\" for parquet"))))
    (if (null? options) %pq-snappy
      (let ((name (sql-lower (sql-value-text (rest (first options))))))
        (let ((codec (List find (fn (_ c) (str=? (first c) name)) %pq-written-codecs)))
          (match
            ((not (null? codec)) (rest codec))
            ((List any? (fn (_ c) (str=? c name)) %pq-unwritten-codecs)
              (error (Str8 append "Not implemented Error: writing a Parquet file compressed with "
                                  name)))
            (#t (error "Binder Error: Expected \"compression\" argument to be any of [uncompressed, brotli, gzip, snappy, lz4, lz4_raw or zstd]"))))))))

; The bytes of the region R as the whole of the file at PATH
(def %pq-write-file
  (fn (_ path r)
    (let ((fd (File open path (list (lit wronly) (lit creat) (lit trunc)) 420)))
      (when (< fd 0) (error (Str8 append "IO Error: Cannot open file \"" path "\"")))
      (let ((n (File write fd (first r) (List third r))))
        (File close fd)
        (unless (= n (List third r))
          (error (Str8 append "IO Error: Could not write all of file \"" path "\"")))))))

; RESULT, (NAMES TYPES ROWS), written to the Parquet file at PATH with
; OPTIONS, each (NAME . VALUE); HEADER is unsaid when the statement says
; nothing of one, the only thing a Parquet file takes
(def sql-parquet-write
  (fn (_ result path header options)
    (let ((codec (%pq-written-codec header options)) (w (Bytes writer))
          (types (List second result)) (rows (List third result)))
      (let ((nodes (List map (fn (_ name t) (%pq-written-node name t () ()))
                             (%pq-distinct-names (first result)) types)))
        (%pq-put-bytes! w %pq-magic)
        (let ((groups
                ((fn (self rows acc)
                   (if (null? rows) (List reverse acc)
                     (self (List drop %pq-group-rows rows)
                           (pair (%pq-put-group! w types nodes (List take %pq-group-rows rows) codec)
                                 acc))))
                 rows ()))
              (at (Bytes size w)))
          (%pq-put-value! w %pq-thrift-struct
            (list (%pq-int-field 1 1)
                  (%pq-list-field 2 %pq-thrift-struct
                    (pair (list (%pq-text-field 4 "schema") (%pq-int-field 5 (List length nodes)))
                          (List flat-map first nodes)))
                  (%pq-long-field 3 (List length rows))
                  (%pq-list-field 4 %pq-thrift-struct groups)
                  (%pq-text-field 6 "x-sql")))
          (%pq-put-number! w (- (Bytes size w) at) 4)
          (%pq-put-bytes! w %pq-magic)
          (%pq-write-file path (Bytes written w)))))))

(provide sql/parquet sql-parquet-read sql-parquet-write)
