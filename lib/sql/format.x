; # x-sql -- SQL on x-lang
;
; ## lib/sql/format.x -- a moment written by a format, and read by one
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2027 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; strftime and strptime.  A format is text in which a % and a letter stand
; for a part of a moment.  sql-format-items takes it apart once, as a list
; of its texts and its letters, and refuses one DuckDB refuses;
; sql-format-write and sql-format-read go through that list.
;
; What each letter writes is a method of SqlFormatWrite and what it reads a
; method of SqlFormatRead, each named by the letter.

(module sql/format)
(import x/type/list)
(import x/type/str)
(import x/type/class)
(import x/type/assoc)
(import x/num/tower)
(import sql/words sql-lower)
(import sql/time
  sql-micros-second sql-micros-minute sql-micros-hour sql-micros-day
  sql-floor-div sql-floor-mod sql-civil sql-days sql-month-names sql-day-names
  sql-day-of-year sql-iso-week)
(import sql/number sql-pow10)

(def %sf-byte (fn (_ text i) (Char ->int (Str8 ref i text))))
(def %sf-from (fn (_ text i) (Str8 sub i (- (Str8 length text) i) text)))

; --- a format taken apart ----------------------------------------------------

(def %sf-refuse
  (fn (_ format why)
    (error (Str8 append "Invalid Input Error: Failed to parse format specifier " format ": " why))))

; The letters that may have a - before them, which leaves out the zeros a
; number is filled with
(def %sf-trimmed (list "d" "m" "y" "H" "I" "M" "S" "j"))

; The letters that stand for a format of their own
(def %sf-whole
  (list (pair "x" "%Y-%m-%d") (pair "X" "%H:%M:%S") (pair "c" "%Y-%m-%d %H:%M:%S")))

; The items LETTER of FORMAT stands for, TRIM whether a - is before it: a
; text, or (LETTER . TRIM)
(def %sf-letter
  (fn (_ format letter trim)
    (let ((whole (List find (fn (_ row) (str=? (first row) letter)) %sf-whole)))
      (match
        ((and (not trim) (str=? letter "%")) (list "%"))
        ((and (not trim) (not (null? whole))) (sql-format-items (rest whole)))
        ((if trim (List includes? letter %sf-trimmed)
           (not (null? (class-static-ref SqlFormatWrite (Str8 ->sym letter)))))
          (list (pair letter trim)))
        (#t (%sf-refuse format
              (Str8 append "Unrecognized format for strftime/strptime: %" (if trim "-" "") letter)))))))

; FORMAT as a list of its texts and of its letters, each (LETTER . TRIM)
(def sql-format-items
  (fn (_ format)
    (when (= (Str8 length format) 0) (%sf-refuse format "Empty format string"))
    (let ((end (Str8 length format)))
      ((fn (self i acc)
         (let ((at (Str8 index-of "%" (%sf-from format i))))
           (if (null? at)
             (List flat-map (fn (_ items) items)
               (List reverse (if (= i end) acc (pair (list (%sf-from format i)) acc))))
             (let ((letter (+ i at 1)))
               (let ((trim (and (< letter end) (= (%sf-byte format letter) 45))))
                 (let ((place (if trim (+ letter 1) letter))
                       (before (if (= at 0) acc (pair (list (Str8 sub i at format)) acc))))
                   (when (>= place end) (%sf-refuse format "Trailing format character %"))
                   (self (+ place 1)
                         (pair (%sf-letter format (Str8 sub place 1 format) trim) before))))))))
       0 ()))))

; Whether a moment read by ITEMS has a zone
(def sql-format-zoned?
  (fn (_ items)
    (List any? (fn (_ item) (and (pair? item) (List includes? (first item) (list "z" "Z")))) items)))

; --- writing -----------------------------------------------------------------

; N filled with zeros to WIDTH digits
(def %sf-filled (fn (_ n width) (Str8 pad-left width #\0 (Str8 str n))))

(def %sf-clock (fn (_ m unit count) (Num remainder (Num quotient (List second m) unit) count)))

; Which week of its year a day is in, the weeks begun by the weekday START
; and the days before the first of them in week 0
(def %sf-week
  (fn (_ m start)
    (let ((since (sql-floor-mod (- (List ref 3 (List third m)) start) 7)))
      (Num quotient (- (+ (sql-day-of-year (first m)) 6) since) 7))))

; The text of a letter for the moment M, (DAYS CLOCK CIVIL OFFSET ZONE)
(def-class SqlFormatWrite ()
  (static
    (method Y (self m) (%sf-filled (first (List third m)) 4))
    (method y (self m) (%sf-filled (Num remainder (first (List third m)) 100) 2))
    (method m (self m) (%sf-filled (List second (List third m)) 2))
    (method d (self m) (%sf-filled (List third (List third m)) 2))
    (method B (self m) (List ref (- (List second (List third m)) 1) sql-month-names))
    (method b (self m) (Str8 sub 0 3 (SqlFormatWrite B m)))
    (method h (self m) (SqlFormatWrite b m))
    (method A (self m) (List ref (List ref 3 (List third m)) sql-day-names))
    (method a (self m) (Str8 sub 0 3 (SqlFormatWrite A m)))
    (method j (self m) (%sf-filled (sql-day-of-year (first m)) 3))
    (method H (self m) (%sf-filled (%sf-clock m sql-micros-hour 24) 2))
    (method I (self m)
      (let ((hour (%sf-clock m sql-micros-hour 12))) (%sf-filled (if (= hour 0) 12 hour) 2)))
    (method p (self m) (if (< (%sf-clock m sql-micros-hour 24) 12) "AM" "PM"))
    (method M (self m) (%sf-filled (%sf-clock m sql-micros-minute 60) 2))
    (method S (self m) (%sf-filled (%sf-clock m sql-micros-second 60) 2))
    ; What is past the second, in thousandths, millionths and
    ; thousand-millionths
    (method g (self m) (%sf-filled (%sf-clock m 1000 1000) 3))
    (method f (self m) (%sf-filled (%sf-clock m 1 sql-micros-second) 6))
    (method n (self m) (Str8 append (SqlFormatWrite f m) "000"))
    (method w (self m) (Str8 str (List ref 3 (List third m))))
    (method u (self m)
      (let ((day (List ref 3 (List third m)))) (Str8 str (if (= day 0) 7 day))))
    (method U (self m) (%sf-filled (%sf-week m 0) 2))
    (method W (self m) (%sf-filled (%sf-week m 1) 2))
    (method V (self m) (%sf-filled (rest (sql-iso-week (first m))) 2))
    (method G (self m) (%sf-filled (first (sql-iso-week (first m))) 4))
    (method z (self m) (List ref 3 m))
    (method Z (self m) (List ref 4 m))))

; TEXT, a number filled with zeros, without them
(def %sf-unfilled
  (fn (self text)
    (if (and (> (Str8 length text) 1) (Str8 starts? "0" text)) (self (%sf-from text 1)) text)))

; The moment MICROS of a clock written by ITEMS, OFFSET and ZONE the texts
; of its zone
(def sql-format-write
  (fn (_ items micros offset zone)
    (let ((days (sql-floor-div micros sql-micros-day)))
      (let ((m (list days (sql-floor-mod micros sql-micros-day) (sql-civil days) offset zone)))
        (Str8 join ""
          (List map
            (fn (_ item)
              (if (not (pair? item)) item
                (let ((text ((class-static-ref SqlFormatWrite (Str8 ->sym (first item)))
                             SqlFormatWrite m)))
                  (if (rest item) (%sf-unfilled text) text))))
            items))))))

; --- reading -----------------------------------------------------------------

; A reader takes the text, the place it has reached and what has been read,
; an alist the newest first; it answers the place after it and the alist
; with its own part before, or nil when the text has no such part there.

; The reader's answer: VALUE under KEY, read up to J
(def %sf-read (fn (_ j key value state) (pair j (pair (pair key value) state))))

(def %sf-digit? (fn (_ b) (and (>= b 48) (<= b 57))))
(def %sf-space? (fn (_ b) (or (= b 32) (and (>= b 9) (<= b 13)))))

; The number at I of at most WIDTH digits, as (N . J), or nil
(def %sf-number
  (fn (_ text i width)
    (let ((end (Str8 length text)))
      ((fn (self j n)
         (if (and (< j end) (< (- j i) width) (%sf-digit? (%sf-byte text j)))
           (self (+ j 1) (+ (* n 10) (- (%sf-byte text j) 48)))
           (if (= j i) () (pair n j))))
       i 0))))

; The number at I under KEY, from LOW to HIGH
(def %sf-ranged
  (fn (_ text i state key width low high)
    (let ((n (%sf-number text i width)))
      (if (or (null? n) (< (first n) low) (> (first n) high)) ()
        (%sf-read (rest n) key (first n) state)))))

; The same, and the date is told by the means HOW
(def %sf-dated
  (fn (_ how read)
    (if (null? read) () (pair (first read) (pair (pair (lit by) how) (rest read))))))

; The digits at I, at most WIDTH, as a part of a second
(def %sf-fraction
  (fn (_ text i state width)
    (let ((n (%sf-number text i width)))
      (if (null? n) ()
        (%sf-read (rest n) (lit micros) (* (first n) (sql-pow10 (- 6 (- (rest n) i)))) state)))))

; Which of NAMES is at I, in any case, as (INDEX . J), or nil
(def %sf-name
  (fn (_ text i names)
    ((fn (self names index)
       (if (null? names) ()
         (let ((width (Str8 length (first names))))
           (if (and (<= (+ i width) (Str8 length text))
                    (str=? (sql-lower (Str8 sub i width text)) (sql-lower (first names))))
             (pair index (+ i width))
             (self (rest names) (+ index 1))))))
     names 0)))

(def %sf-short (fn (_ names) (List map (fn (_ name) (Str8 sub 0 3 name)) names)))

; A month's name at I
(def %sf-month
  (fn (_ text i state names)
    (let ((found (%sf-name text i names)))
      (if (null? found) ()
        (%sf-dated (lit month) (%sf-read (rest found) (lit month) (+ (first found) 1) state))))))

; A weekday's name at I, which says nothing of the date
(def %sf-weekday
  (fn (_ text i state names)
    (let ((found (%sf-name text i names)))
      (if (null? found) () (pair (rest found) state)))))

; Two digits at I, a : before them passed over, as (N . J), or nil
(def %sf-offset-part
  (fn (_ text i)
    (let ((at (if (and (< i (Str8 length text)) (= (%sf-byte text i) 58)) (+ i 1) i)))
      (let ((n (%sf-number text at 2)))
        (if (and (not (null? n)) (= (- (rest n) at) 2)) n ())))))

; The place after the word at I: up to a blank or the end
(def %sf-word-end
  (fn (self text i)
    (if (or (= i (Str8 length text)) (%sf-space? (%sf-byte text i))) i (self text (+ i 1)))))

(def-class SqlFormatRead ()
  (static
    (method Y (self text i state) (%sf-ranged text i state (lit year) 4 0 9999))
    (method y (self text i state)
      (let ((n (%sf-number text i 2)))
        (if (null? n) ()
          (%sf-read (rest n) (lit year) (+ (first n) (if (< (first n) 69) 2000 1900)) state))))
    (method m (self text i state)
      (%sf-dated (lit month) (%sf-ranged text i state (lit month) 2 1 12)))
    (method d (self text i state)
      (%sf-dated (lit month) (%sf-ranged text i state (lit day) 2 1 31)))
    (method B (self text i state) (%sf-month text i state sql-month-names))
    (method b (self text i state) (%sf-month text i state (%sf-short sql-month-names)))
    (method h (self text i state) (SqlFormatRead b text i state))
    (method A (self text i state) (%sf-weekday text i state sql-day-names))
    (method a (self text i state) (%sf-weekday text i state (%sf-short sql-day-names)))
    (method j (self text i state)
      (%sf-dated (lit yearday) (%sf-ranged text i state (lit yearday) 3 1 366)))
    (method H (self text i state) (%sf-ranged text i state (lit hour) 2 0 23))
    (method I (self text i state) (%sf-ranged text i state (lit hour) 2 1 12))
    (method p (self text i state)
      (let ((found (%sf-name text i (list "AM" "PM"))))
        (if (null? found) () (%sf-read (rest found) (lit half) (first found) state))))
    (method M (self text i state) (%sf-ranged text i state (lit minute) 2 0 59))
    (method S (self text i state) (%sf-ranged text i state (lit second) 2 0 59))
    (method g (self text i state) (%sf-fraction text i state 3))
    (method f (self text i state) (%sf-fraction text i state 6))
    (method n (self text i state)
      (error "Not implemented Error: strptime of nanoseconds, a TIMESTAMP_NS"))
    (method w (self text i state) (%sf-ranged text i state (lit weekday) 1 0 6))
    (method u (self text i state) (%sf-ranged text i state (lit isoday) 1 1 7))
    (method U (self text i state)
      (%sf-dated (lit sunday) (%sf-ranged text i state (lit week) 2 0 53)))
    (method W (self text i state)
      (%sf-dated (lit monday) (%sf-ranged text i state (lit week) 2 0 53)))
    ; An ISO week is of an ISO year, and not of a calendar one
    (method V (self text i state)
      (if (Assoc has? (lit year) state) ()
        (%sf-dated (lit iso) (%sf-ranged text i state (lit week) 2 1 53))))
    (method G (self text i state)
      (%sf-dated (lit iso) (%sf-ranged text i state (lit isoyear) 4 0 9999)))
    ; A sign, two digits of hours, and minutes and seconds when there are any
    (method z (self text i state)
      (if (or (>= i (Str8 length text)) (not (List includes? (Str8 sub i 1 text) (list "+" "-")))) ()
        (let ((hours (%sf-number text (+ i 1) 2)) (sign (if (= (%sf-byte text i) 45) -1 1)))
          (if (or (null? hours) (not (= (- (rest hours) i) 3))) ()
            (let ((minutes (%sf-offset-part text (rest hours))))
              (if (null? minutes)
                (%sf-read (rest hours) (lit zone) (list (* sign 3600 (first hours))) state)
                (let ((seconds (%sf-offset-part text (rest minutes))))
                  (%sf-read (rest (if (null? seconds) minutes seconds)) (lit zone)
                    (list (* sign (+ (* 3600 (first hours)) (* 60 (first minutes))
                                     (if (null? seconds) 0 (first seconds)))))
                    state))))))))
    (method Z (self text i state)
      (let ((end (%sf-word-end text i)))
        (if (= end i) () (%sf-read end (lit zone) (Str8 sub i (- end i) text) state))))))

; The place after the blanks at I
(def %sf-past-spaces
  (fn (self text i)
    (if (and (< i (Str8 length text)) (%sf-space? (%sf-byte text i))) (self text (+ i 1)) i)))

; The place after WANTED, a format's text, at I of TEXT, or nil: a run of
; blanks matches any other
(def %sf-past-text
  (fn (self text i wanted k)
    (match
      ((= k (Str8 length wanted)) i)
      ((= i (Str8 length text)) ())
      ((%sf-space? (%sf-byte wanted k))
        (if (%sf-space? (%sf-byte text i))
          (self text (%sf-past-spaces text i) wanted (%sf-past-spaces wanted k))
          ()))
      ((= (%sf-byte text i) (%sf-byte wanted k)) (self text (+ i 1) wanted (+ k 1)))
      (#t ()))))

; What ITEMS read of TEXT from I, or nil when they do not read all of it
(def %sf-state
  (fn (self text i items state)
    (match
      ((null? items) (if (= (%sf-past-spaces text i) (Str8 length text)) (pair i state) ()))
      ((pair? (first items))
        (let ((read ((class-static-ref SqlFormatRead (Str8 ->sym (first (first items))))
                     SqlFormatRead text i state)))
          (if (null? read) () (self text (first read) (rest items) (rest read)))))
      (#t
        (let ((after (%sf-past-text text i (first items) 0)))
          (if (null? after) () (self text after (rest items) state)))))))

; The year of a date whose format names none
(def %sf-year 1900)

; The first weekday START, Sunday 0, on or after DAYS
(def %sf-first
  (fn (_ days start)
    (+ days (sql-floor-mod (- start (List ref 3 (sql-civil days))) 7))))

; The day the week STATE has is begun by the weekday START, and its weekday
(def %sf-week-day
  (fn (_ state new-year start)
    (+ (%sf-first new-year start)
       (* 7 (- (Assoc get (lit week) state) 1))
       (sql-floor-mod (- (Assoc get-or start (lit weekday) state) start) 7))))

; The day of an ISO year, week and weekday.  Week 1 is that of 4 January.
(def %sf-iso-day
  (fn (_ state)
    (let ((fourth (sql-days (Assoc get-or %sf-year (lit isoyear) state) 1 4)))
      (+ (- fourth (sql-floor-mod (- (List ref 3 (sql-civil fourth)) 1) 7))
         (* 7 (- (Assoc get-or 1 (lit week) state) 1))
         (- (Assoc get-or 1 (lit isoday) state) 1)))))

; The day STATE has, or nil when its year has no such day
(def %sf-day
  (fn (_ state)
    (let ((year (Assoc get-or %sf-year (lit year) state)) (by (Assoc get (lit by) state)))
      (let ((new-year (sql-days year 1 1)))
        (match
          ((eq? by (lit yearday))
            (let ((day (+ new-year (- (Assoc get (lit yearday) state) 1))))
              (if (= (first (sql-civil day)) year) day ())))
          ((eq? by (lit sunday)) (%sf-week-day state new-year 0))
          ((eq? by (lit monday)) (%sf-week-day state new-year 1))
          ((eq? by (lit iso)) (%sf-iso-day state))
          (#t
            (let ((month (Assoc get-or 1 (lit month) state)) (day (Assoc get-or 1 (lit day) state)))
              (let ((days (sql-days year month day)))
                (if (null? days)
                  (error (Str8 str "Conversion Error: Date out of range: " year "-" month "-" day))
                  days)))))))))

; The hour STATE has, AM and PM minded; nil when it is past 12 with either
(def %sf-hour
  (fn (_ state)
    (let ((hour (Assoc get-or 0 (lit hour) state)) (half (Assoc get (lit half) state)))
      (match
        ((null? half) hour)
        ((> hour 12) ())
        (#t (+ (Num remainder hour 12) (* 12 half)))))))

; The moment TEXT is by ITEMS, as (MICROS . ZONE): the clock's time, and
; nil, a list of its seconds east of UTC, or a zone's name.  Nil when TEXT
; is not written so; a day its month has not is an error.
(def sql-format-read
  (fn (_ text items)
    (let ((read (%sf-state text (%sf-past-spaces text 0) items ())))
      (if (null? read) ()
        (let ((state (rest read)))
          (let ((hour (%sf-hour state)) (day (%sf-day state)))
            (if (or (null? hour) (null? day)) ()
              (pair (+ (* day sql-micros-day) (* hour sql-micros-hour)
                       (* (Assoc get-or 0 (lit minute) state) sql-micros-minute)
                       (* (Assoc get-or 0 (lit second) state) sql-micros-second)
                       (Assoc get-or 0 (lit micros) state))
                    (Assoc get (lit zone) state)))))))))

(provide sql/format
  sql-format-items sql-format-zoned? sql-format-write sql-format-read)
