; # x-sql -- SQL on x-lang
;
; ## lib/sql/types.x -- the types CREATE TYPE names, and the ENUM
;
; @description The types named in a session, and a statement with its
;   types' names read.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The parser reads a whole script before any of it runs, so a type it does
; not know it leaves as (named-type NAME), and the name is looked up when
; the statement runs: a script may make a type and use it.
;
; An ENUM is (enum TEXT ...), its values in their order.

(module sql/types)
(import x/type/list)
(import x/type/str)
(import x/type/dict)
(import sql/words sql-lower)

; The values of an ENUM as its type is written: each in quotes, a quote in
; one written twice, and parentheses around them
(def sql-enum-values-text
  (fn (_ values)
    (Str8 append "("
      (Str8 join ", "
        (List map (fn (_ x) (Str8 append "'" (Str8 replace "'" "''" x) "'")) values))
      ")")))

; The first of VALUES that one before it is, or nil
(def %sql-repeated
  (fn (_ values)
    (let ((seen (Dict make)))
      (List find
        (fn (_ x) (if (seen has? x) #t (do (seen set! x #t) #f)))
        values))))

; The ENUM of VALUES, each of them a different text
(def sql-enum-of
  (fn (_ values)
    (let ((twice (%sql-repeated values)))
      (unless (null? twice)
        (error (Str8 append "Invalid Input Error: Attempted to create ENUM type with duplicate value "
                            twice)))
      (pair (lit enum) values))))

; --- names -------------------------------------------------------------------

; A type's name in lower case to (NAME TYPE USES), USES the names, in lower
; case, of the types it was written with
(def %sql-named-types (Dict make))

(def sql-type-named? (fn (_ name) (%sql-named-types has? (sql-lower name))))

(def sql-type-define!
  (fn (_ name type uses)
    (%sql-named-types set! (sql-lower name) (list name type uses))))

(def sql-type-forget! (fn (_ name) (%sql-named-types del! (sql-lower name))))

; The names of the types written with the type NAME, in order
(def sql-types-using
  (fn (_ name)
    (List sort (fn (_ a b) (Str8 <? a b))
      (List map first
        (List filter (fn (_ t) (List includes? (sql-lower name) (List third t)))
                     (%sql-named-types vals))))))

(def %sql-type-reference?
  (fn (_ x) (and (pair? x) (eq? (first x) (lit named-type)))))

(def %sql-type-found
  (fn (_ name)
    (let ((found (%sql-named-types get (sql-lower name))))
      (if (null? found)
        (error (Str8 append "Catalog Error: Type with name " name " does not exist!"))
        (List second found)))))

; The names, in lower case, of the types X has left to look up
(def sql-type-uses
  (fn (self x)
    (match
      ((not (pair? x)) ())
      ((%sql-type-reference? x) (list (sql-lower (List second x))))
      (#t (List append (self (first x)) (self (rest x)))))))

(def %sql-type-reference-in?
  (fn (self x)
    (match
      ((not (pair? x)) #f)
      ((%sql-type-reference? x) #t)
      ((self (first x)) #t)
      (#t (self (rest x))))))

(def %sql-types-found
  (fn (self x)
    (match
      ((not (pair? x)) x)
      ((%sql-type-reference? x) (%sql-type-found (List second x)))
      (#t (pair (self (first x)) (self (rest x)))))))

; X, a type or a statement, with the type each name in it names.  One with
; no name in it is itself, and nothing is made.
(def sql-types-resolved
  (fn (_ x) (if (%sql-type-reference-in? x) (%sql-types-found x) x)))

(provide sql/types
  sql-enum-values-text sql-enum-of sql-type-named? sql-type-define!
  sql-type-forget! sql-types-using sql-type-uses sql-types-resolved)
