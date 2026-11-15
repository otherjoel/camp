#lang racket/base

;; Tests for static-url and fingerprinted static files

(require rackunit
         racket/file
         racket/logging
         racket/path
         compiler/cm
         camp
         camp/build
         (only-in camp/private/build
                  copy-static-files sync-static-files static-change-needs-build?)
         (only-in camp/private/log camp-logger))

(define fixture-site-root
  (simplify-path
   (build-path (path-only (syntax-source #'here))
               "fixtures" "test-site")))

(define (fingerprinted? rx-prefix ext v)
  (regexp-match? (pregexp (string-append "^" rx-prefix "-[0-9a-f]{8}" (regexp-quote ext) "$")) v))

;; ---------------------------------------------------------------------------
;; static-url

(test-case "static-url: error outside a build"
  (check-exn #rx"not in build context" (λ () (static-url "/style.css"))))

(test-case "static-url: fingerprints the filename, keeps the folder"
  (define site (load-site (build-path fixture-site-root "site.rkt")))
  (collect/call-with-page site "first-post"
    (λ (doc ctx)
      (define url (static-url "/style.css"))
      (check-true (fingerprinted? "/style" ".css" url) url)
      (check-true (fingerprinted? "/css/extra" ".css" (static-url "/css/extra.css")))
      (check-equal? (static-url "style.css") url "leading slash is optional")
      (check-equal? (static-url "/style.css") url "stable within a build")
      (check-exn #rx"no such file in the static folder: /nope.css"
                 (λ () (static-url "/nope.css"))))))

(test-case "static-url: the path must name the file exactly"
  (define site (load-site (build-path fixture-site-root "site.rkt")))
  (collect/call-with-page site "first-post"
    (λ (doc ctx)
      (for ([path (in-list '("./style.css" "css/../style.css" "/css//extra.css" "/Style.css"
                             "../site.rkt" "/css" "/"))])
        (check-exn #rx"no such file in the static folder" (λ () (static-url path)) path)))))

;; ---------------------------------------------------------------------------
;; Build

(define (call-with-static-test-site proc)
  (define temp-dir (make-temporary-file "camp-static-url-test-~a" 'directory))
  (dynamic-wind
    void
    (λ ()
      (define site-rkt (build-path temp-dir "site.rkt"))
      (define post (build-path temp-dir "blog" "hello.md.rkt"))
      (define static-dir (build-path temp-dir "static"))
      (make-parent-directory* post)
      (make-directory* (build-path static-dir "img"))
      (display-lines-to-file
       '("#lang camp/site"
         ""
         "title = \"Static URL Test Site\""
         "url = \"https://test.example.com\""
         "founded = 2024-01-01"
         "authors = [\"Test (test@example.com)\"]"
         "output-folder = \"out\""
         "default-render = '(camp/tests/fixtures/render render-with-stylesheet)'"
         ""
         "[[collections]]"
         "name = \"blog\""
         "source = \"blog/*\""
         "output-paths = \"blog/*/\"")
       site-rkt)
      (display-lines-to-file
       '("#lang punct"
         "---"
         "title: Hello"
         "date: 2024-01-10"
         "---"
         "Hello.")
       post)
      (display-to-file "body { color: red; }" (build-path static-dir "style.css"))
      (display-to-file "not a fingerprint" (build-path static-dir "style-00000000.css"))
      (display-to-file "logo" (build-path static-dir "img" "logo.txt"))
      (managed-compile-zo post)
      (proc (load-site site-rkt) static-dir (build-path temp-dir "out")))
    (λ () (delete-directory/files temp-dir))))

(define (output-names dir)
  (sort (map path->string (directory-list dir)) string<?))

(test-case "build!: writes fingerprinted files in place of the plain copy"
  (call-with-static-test-site
   (λ (site static-dir output-dir)
     (define fingerprints (build! site (collect site)))
     (define name (hash-ref fingerprints "style.css"))
     (check-true (fingerprinted? "style" ".css" name) name)
     (check-equal? (hash-count fingerprints) 1)
     (check-equal? (output-names output-dir)
                   (sort (list "blog" "img" name "style-00000000.css") string<?))
     (check-equal? (file->string (build-path output-dir name)) "body { color: red; }")
     (check-equal? (file->string (build-path output-dir "img" "logo.txt")) "logo")
     (check-true (regexp-match? (regexp (regexp-quote (string-append "href=\"/" name "\"")))
                                (file->string (build-path output-dir "blog" "hello" "index.html")))))))

(test-case "build!: a changed file gets a new name and the old one is removed"
  (call-with-static-test-site
   (λ (site static-dir output-dir)
     (define old-name (hash-ref (build! site (collect site)) "style.css"))
     (display-to-file "body { color: blue; }" (build-path static-dir "style.css") #:exists 'replace)
     (define new-name (hash-ref (build! site (collect site)) "style.css"))
     (check-not-equal? new-name old-name)
     (check-false (file-exists? (build-path output-dir old-name)))
     (check-equal? (file->string (build-path output-dir new-name)) "body { color: blue; }")
     (check-true (file-exists? (build-path output-dir "style-00000000.css"))))))

(test-case "build!: returns only the files that static-url named"
  (call-with-static-test-site
   (λ (site static-dir output-dir)
     (define fingerprints (build! site (collect site)))
     (check-equal? (hash-keys fingerprints) '("style.css"))
     (check-pred immutable? fingerprints))))

(test-case "build!: warns when a static file replaces a page"
  (call-with-static-test-site
   (λ (site static-dir output-dir)
     (make-directory* (build-path static-dir "blog" "hello"))
     (display-to-file "static" (build-path static-dir "blog" "hello" "index.html"))
     (define warnings '())
     (with-intercepted-logging
       (λ (vec) (set! warnings (cons (vector-ref vec 1) warnings)))
       (λ () (build! site (collect site)))
       #:logger camp-logger
       'warning)
     (check-equal? (length warnings) 1)
     (check-regexp-match #rx"blog/hello/index.html" (car warnings))
     (check-equal? (file->string (build-path output-dir "blog" "hello" "index.html")) "static"))))

(test-case "build!: removes a plain copy left by an earlier build"
  (call-with-static-test-site
   (λ (site static-dir output-dir)
     (make-directory* output-dir)
     (display-to-file "old" (build-path output-dir "style.css"))
     (build! site (collect site))
     (check-false (file-exists? (build-path output-dir "style.css"))))))

;; ---------------------------------------------------------------------------
;; Copy and sync

(define fixture-static-dir (build-path fixture-site-root "static"))

(test-case "copy-static-files: applies fingerprints and returns output paths"
  (define out (make-temporary-file "camp-static-url-test-~a" 'directory))
  (define written
    (copy-static-files fixture-static-dir out (hash "css/extra.css" "css/extra-12345678.css")))
  (check-equal? (sort written string<?) '("css/extra-12345678.css" "style.css"))
  (check-true (file-exists? (build-path out "css" "extra-12345678.css")))
  (check-false (file-exists? (build-path out "css" "extra.css")))
  (delete-directory/files out))

(test-case "sync-static-files: keeps fingerprinted names, removes superseded ones"
  (define out (make-temporary-file "camp-static-url-test-~a" 'directory))
  (define manifest (make-temporary-file "camp-static-url-manifest-~a"))
  (sync-static-files fixture-static-dir out manifest (hash "style.css" "style-11111111.css"))
  (check-equal? (output-names out) '("css" "style-11111111.css"))
  (sync-static-files fixture-static-dir out manifest (hash "style.css" "style-22222222.css"))
  (check-equal? (output-names out) '("css" "style-22222222.css"))
  (delete-directory/files out)
  (delete-file manifest))

(test-case "sync-static-files: a file can become a folder, and a folder a file"
  (define static-dir (make-temporary-file "camp-static-url-test-~a" 'directory))
  (define out (make-temporary-file "camp-static-url-test-~a" 'directory))
  (define manifest (make-temporary-file "camp-static-url-manifest-~a"))
  (display-to-file "file" (build-path static-dir "notes"))
  (sync-static-files static-dir out manifest)
  (delete-file (build-path static-dir "notes"))
  (make-directory (build-path static-dir "notes"))
  (display-to-file "in folder" (build-path static-dir "notes" "a.txt"))
  (sync-static-files static-dir out manifest)
  (check-equal? (file->string (build-path out "notes" "a.txt")) "in folder")
  (delete-directory/files (build-path static-dir "notes"))
  (display-to-file "file again" (build-path static-dir "notes"))
  (sync-static-files static-dir out manifest)
  (check-equal? (file->string (build-path out "notes")) "file again")
  (delete-directory/files static-dir)
  (delete-directory/files out)
  (delete-file manifest))

(test-case "static-change-needs-build?: for fingerprinted files, and before the first build"
  (define fingerprints (hash "css/extra.css" "css/extra-12345678.css"))
  (define extra (build-path fixture-static-dir "css" "extra.css"))
  (define style (build-path fixture-static-dir "style.css"))
  (check-true (static-change-needs-build? fingerprints fixture-static-dir extra))
  (check-false (static-change-needs-build? fingerprints fixture-static-dir style))
  (check-true (static-change-needs-build? #f fixture-static-dir style)))
