#lang racket/base

;; Fingerprinted URLs for static files

(require file/sha1
         racket/promise
         racket/string)

(provide current-fingerprints
         fingerprint-table
         used-fingerprints
         static-url
         strip-fingerprint)

;; Set for the duration of a build to a fingerprint-table; #f otherwise
(define current-fingerprints (make-parameter #f))

;; Static-relative path → promise of the fingerprinted path, for each of the files in dir that
;; rel-paths names. All paths are /-separated strings.
(define (fingerprint-table dir rel-paths)
  (for/hash ([rel (in-list rel-paths)])
    (values rel (delay (add-fingerprint rel (call-with-input-file (build-path dir rel) sha1))))))

;; The entries that static-url was called for, as static-relative path → fingerprinted path
(define (used-fingerprints table)
  (for/hash ([(rel fingerprinted) (in-hash table)]
             #:when (promise-forced? fingerprinted))
    (values rel (force fingerprinted))))

(define (static-url path)
  (define table (current-fingerprints))
  (unless table
    (error 'static-url "no static folder available (not in build context)"))
  (define fingerprinted
    (hash-ref table (string-trim path "/" #:right? #f)
              (λ () (error 'static-url "no such file in the static folder: ~a" path))))
  (string-append "/" (force fingerprinted)))

(define (add-fingerprint rel digest)
  (regexp-replace #rx"(\\.[^./]*)?$" rel (string-append "-" (substring digest 0 8) "\\1")))

(define (strip-fingerprint rel)
  (regexp-replace #px"-[0-9a-f]{8}((?:\\.[^./]*)?)$" rel "\\1"))
