; # x-sql -- SQL on x-lang
;
; ## lib/sql/link.x -- a byte stream to a server
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A SqlLink is the two ends of a byte stream as functions, so a protocol
; is the same over a socket and over bytes a spec supplies.  It starts in
; the clear.  A protocol that has asked its server for TLS, in its own
; way, calls secure!, and the same link then carries TLS 1.3 (x/net/tls13:
; X25519 and ChaCha20-Poly1305).
;
; A link that knows how to ask its server to stop a statement has an
; interrupt.  While watch runs a statement, ctrl-c is caught rather than
; stopping the program: a read waiting for the server is interrupted, the
; interrupt is called, and the read goes on, so the server's answer to the
; cancelled statement, its error, is read as any other.

(module sql/link)
(import x/type/list)
(import x/type/str)
(import x/type/class)
(import x/codec/bytes)
(import x/type/dict)
(import x/sys/socket)
(import x/net/tls13)
(import x/sys/posix)
(import x/type/err)
(import x/type/assoc)

(def-class SqlLink ()
  (doc send "A function of a region: every byte of it goes to the server")
  (doc recv "A function of nothing: the next bytes from the server as (STRING . COUNT), nil when it has closed")
  (doc upgrade "A function of a host's name and how to check the server's certificate for it, as sql-link-verify answers: TLS begun on the stream, answering (SEND . RECV) for what goes through it; nil for a stream that cannot")
  (doc shut "A function of nothing that closes the stream, or nil")
  (doc (held (Bytes of "")) "The bytes received and not yet taken")
  (doc (secure #f) "Whether the stream is encrypted")
  (doc (interrupt ()) "A function of nothing that asks the server to stop the statement it is running, or nil")

  ; The next N bytes from the server, as a region
  (method take (self n)
    (if (>= (Bytes length (self held)) n)
      (let ((held (self held)))
        (set-field! (lit held) (Bytes sub held n (- (Bytes length held) n)))
        (Bytes sub held 0 n))
      (let ((run (%sql-link-run self)))
        (when (null? run)
          (error "Connection Error: the server closed the connection"))
        (set-field! (lit held)
          (Bytes join (self held) (Bytes region (first run) 0 (rest run))))
        (self take n))))

  ; TLS from here on, the server's certificate checked for HOST against
  ; Mozilla's roots when VERIFY.  Bytes the server sent ahead of its side
  ; of the handshake would be read as if they had been encrypted, so they
  ; are an error.
  (method secure! (self host verify)
    (when (null? (self upgrade))
      (error "Connection Error: this connection cannot carry TLS"))
    (when (> (Bytes length (self held)) 0)
      (error "Connection Error: the server sent bytes before TLS began"))
    (let ((ends ((self upgrade) host verify)))
      (set-field! (lit send) (first ends))
      (set-field! (lit recv) (rest ends))
      (set-field! (lit secure) #t)
      ()))

  ; INTERRUPT, a function of nothing, is what ctrl-c calls during watch
  (method interrupt! (self interrupt)
    (set-field! (lit interrupt) interrupt)
    ())

  ; What THUNK, a function of nothing, answers, run with ctrl-c caught when
  ; the link has an interrupt.  The engine's own ctrl-c is put back after,
  ; and whatever THUNK raised is raised again.
  (method watch (self thunk)
    (if (or (null? (self interrupt)) (not (= (Sys catch-signal (Sys sigint)) 0)))
      (thunk)
      (do (Sys take-signal (Sys sigint))
          (let ((tried (guard (e (pair (lit failed) (Str8 str e)))
                         (pair (lit ran) (thunk)))))
            (sigint-install)
            (if (eq? (first tried) (lit ran)) (rest tried) (error (rest tried)))))))

  ; The stream closed, where it can be
  (method close! (self)
    (unless (null? (self shut)) (guard (_ ()) ((self shut))))
    ()))

; Whether E is a read interrupted by a signal: EINTR, 4 on Darwin and
; Linux alike
(def %sql-eintr 4)
(def %sql-interrupted?
  (fn (_ e)
    (and (Err err? e) (e label? (lit io))
         (eq? (Assoc get (lit errno) (e data)) %sql-eintr))))

; LINK's next bytes from the server.  A ctrl-c caught since the last read
; calls the interrupt first; one that interrupts a waiting read calls it
; and reads again.  The interrupt failing, as when the server cannot be
; reached a second time, leaves the read to go on.
(def %sql-link-run
  (fn (self link)
    (when (and (not (null? (link interrupt))) (Sys take-signal (Sys sigint)))
      (guard (_ ()) ((link interrupt))))
    (let ((tried (guard (e (pair (lit failed) e)) (pair (lit read) ((link recv))))))
      (match
        ((eq? (first tried) (lit read)) (rest tried))
        ((%sql-interrupted? (rest tried)) (do (Heap collect) (self link)))
        (#t (error (Str8 str (rest tried))))))))

; A region's bytes as a string.  For text: a NUL among them ends it.
(def sql-link-text (fn (_ region) (first (Bytes copy region))))

; The most bytes one read of the socket takes
(def %sql-read-size 65536)

; A link over a TCP connection to HOST, a name or an address, at PORT.
; The TLS session, once there is one, is held where both ends and the
; close can reach it.
(def sql-socket-link
  (fn (_ host port)
    (let ((fd (Socket tcp-connect (Socket resolve host) port))
          (tls (Dict make)))
      (let ((send (fn (_ region)
                    (let ((whole (Bytes copy region)))
                      (Socket send-run fd (first whole) (Bytes length whole)))))
            (recv (fn (_) (Socket recv-run fd %sql-read-size)))
            (upgrade (fn (_ name verify)
                       (let ((session (Tls13 over fd fd
                                        (match
                                          ((not verify) (list (pair (lit host) name) (list (lit insecure))))
                                          ((eq? verify #t) (list (pair (lit host) name)))
                                          (#t (list (pair (lit host) name) (pair (lit roots) verify)))))))
                         (tls set! (lit session) session)
                         (pair (fn (_ region) (Tls13 send session region))
                               (fn (_) (Tls13 recv-run session %sql-read-size))))))
            (shut (fn (_)
                    (when (tls has? (lit session))
                      (guard (_ ()) (Tls13 close (tls get (lit session)))))
                    (Socket close fd))))
        (new SqlLink send send recv recv upgrade upgrade shut shut)))))

; How a session in the sslmode MODE checks the server's certificate: #f,
; not at all; #t, against Mozilla's roots; or, for verify-full with
; ROOTS, a list of parsed certificates, against those
(def sql-link-verify
  (fn (_ mode roots)
    (match
      ((not (str=? mode "verify-full")) #f)
      ((null? roots) #t)
      (#t roots))))

; The roots a session's TLS list (MODE HOST . ROOTS) gives, nil when it
; gives none
(def sql-link-roots
  (fn (_ tls) (if (null? (List drop 2 tls)) () (first (List drop 2 tls)))))

(provide sql/link SqlLink sql-link-text sql-socket-link sql-link-verify sql-link-roots)
