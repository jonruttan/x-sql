; # x-sql -- SQL on x-lang
;
; ## lib/sql/lex.x -- statement text to tokens
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; Two readings of one text.  sql-lex is every byte of it as a token, blanks
; and comments included, which is what a painter colours.  sql-tokenize is
; what the parser reads, by a lexer that drops the blanks and the comments
; itself:
;
;   (kw "SELECT")   a reserved word, upper case
;   (id "name")     an identifier as written
;   (qid "Name")    an identifier written in double quotes, the quotes gone
;   (str "text")    a string constant, the quotes gone
;   (num "42" 1)    a number as written; 1 an integer, 2 a fraction or an
;                   exponent, 3 hexadecimal
;   (op "<=")       an operator or a punctuation mark
;
; A quote inside a quoted literal is written twice, and the Lexer reads
; 'it''s' as one literal; sql-tokenize writes the pair as one quote.  A
; literal left open is not a token, and its quote is the error.

(module sql/lex)
(import x/type/list)
(import x/type/str)
(import x/reader/lexer)
(import x/reader/reader)
(import x/type/dict)
(import sql/words sql-upper sql-reserved sql-ops)

; space, tab, carriage return, newline and form feed
(def %sql-blanks (list 32 9 13 10 12))
(def %sql-name-start (list (pair 97 122) (pair 65 90) 95))
(def %sql-name-rest (list (pair 97 122) (pair 65 90) (pair 48 57) 95 36))

(def sql-lexer-rules
  (fn (_)
    (list (Lexer run (lit blank) %sql-blanks %sql-blanks)
          (Lexer until (lit comment) "--" "\n" (lit to-end))
          (Lexer until (lit comment) "/*" "*/")
          (Lexer quoted (lit str) 39 39 39)
          (Lexer quoted (lit qid) 34 34 34)
          (Lexer run (lit id) %sql-name-start %sql-name-rest)
          (Lexer number (lit num) ())
          (Lexer table (lit op) sql-ops)
          (Lexer any (lit bad)))))

(def %sql-lexer (Lexer make (sql-lexer-rules)))

(def sql-lex (fn (_ text) (%sql-lexer read-str text)))

; The parser's lexer: the same tokens with the blanks and the comments
; dropped
(def %sql-parse-lexer
  (Lexer make
    (list (Lexer skip %sql-blanks)
          (Lexer until () "--" "\n" (lit to-end))
          (Lexer until () "/*" "*/")
          (Lexer quoted (lit str) 39 39 39)
          (Lexer quoted (lit qid) 34 34 34)
          (Lexer run (lit id) %sql-name-start %sql-name-rest)
          (Lexer number (lit num) ())
          (Lexer table (lit op) sql-ops)
          (Lexer any (lit bad)))))

; A quoted literal without its two quotes, each QUOTE written TWICE inside
; it written once
(def %sql-unquote
  (fn (_ text quote twice)
    (let ((inner (Str8 sub 1 (- (Str8 length text) 2) text)))
      (if (Str8 includes? twice inner)
        (Str8 join quote (Str8 split twice inner))
        inner))))

; A word as written to its token, each distinct spelling worked out once.
; One get a word: a spelling met before is a hit, and only a miss works the
; token out and stores it.
(def %sql-words (Dict make))

(def %sql-word
  (fn (_ text)
    (let ((known (%sql-words get text)))
      (if (null? known)
        (let ((up (sql-upper text)))
          (let ((tok (if (List includes? up sql-reserved)
                       (list (lit kw) up)
                       (list (lit id) text))))
            (%sql-words set! text tok)
            tok))
        known))))

; RAW's tokens to the parser's, onto ACC newest first; the text of a token is
; the head of its rest
(def %sql-cook
  (fn (self raw acc)
    (if (null? raw) (List reverse acc)
      (let ((tok (first raw)))
        (let ((tag (first tok)) (text (first (rest tok))))
          (self (rest raw)
            (pair
              (match
                ((eq? tag (lit id)) (%sql-word text))
                ((eq? tag (lit str)) (list tag (%sql-unquote text "'" "''")))
                ((eq? tag (lit qid)) (list tag (%sql-unquote text "\"" "\"\"")))
                ((eq? tag (lit bad))
                  (error
                    (match
                      ((str=? text "'") "Parser Error: unterminated string literal")
                      ((str=? text "\"") "Parser Error: unterminated quoted identifier")
                      (#t (Str8 str "Parser Error: syntax error at or near \"" text "\"")))))
                (#t tok))
              acc)))))))

(def sql-tokenize
  (fn (_ text) (%sql-cook (%sql-parse-lexer read-str text) ())))

; --- a source on the reader's input ------------------------------------------
; A statement is read off the input the reader is on, a token at a time
; (Lexer with-input, read-token), and no more of the source is held than
; the statement being read.

; THUNK run with the reader's input lent to the lexer
(def sql-with-input (fn (_ thunk) (%sql-lexer with-input thunk)))

; The next statement on the input, as sql-lex's tokens: every byte of it,
; its semicolon the last.  The end of the input, or its closing fence,
; closes a statement left open; nil when nothing is left.
(def sql-input-statement
  (fn (_)
    ((fn (self acc)
       (let ((tok (%sql-lexer read-token)))
         (match
           ((Reader eof? tok) (List reverse acc))
           ((and (eq? (first tok) (lit op)) (str=? (List second tok) ";"))
             (List reverse (pair tok acc)))
           (#t (self (pair tok acc))))))
     ())))

; The text sql-lex's tokens RAW were read from
(def sql-tokens-text
  (fn (_ raw) (Str8 join "" (List map (fn (_ tok) (List second tok)) raw))))

; sql-lex's tokens RAW as the parser's: the blanks and the comments
; dropped, the rest as sql-tokenize answers them
(def sql-tokens-cook
  (fn (_ raw)
    (%sql-cook
      (List reject (fn (_ tok) (or (eq? (first tok) (lit blank)) (eq? (first tok) (lit comment)))) raw)
      ())))

(provide sql/lex sql-lexer-rules sql-lex sql-tokenize
  sql-with-input sql-input-statement sql-tokens-text sql-tokens-cook)
