#lang racket/base

;; Tests for source-metas: the metas a source states in its text, read
;; without compiling the source

(require rackunit
         racket/file
         (only-in camp/private/collections source-metas))

(define dir (make-temporary-directory "camp-source-metas-test-~a"))

(define (metas-of . lines)
  (define p (make-temporary-file "source-~a.rkt" #:base-dir dir))
  (display-lines-to-file lines p #:exists 'truncate)
  (source-metas p))

;; ---------------------------------------------------------------------------
;; Punct sources

(test-case "punct: strings and quoted datums from the metas block"
  (check-equal? (metas-of "#lang punct \"helper.rkt\" racket/string"
                          ""
                          "---"
                          "title: A Short Hike"
                          "date: 2021-10-15"
                          "draft?: '#t"
                          "tags: '(\"a\" \"b\")"
                          "---"
                          ""
                          "ignored: this line is body text")
                (hasheq 'title "A Short Hike"
                        'date "2021-10-15"
                        'draft? #t
                        'tags '("a" "b"))))

(test-case "punct: a source that does not compile keeps its well-formed metas"
  (check-equal? (metas-of "#lang punct no/such/module"
                          "---"
                          "title: Broken"
                          "summary: "
                          "tags: '(a b"
                          "date: 2026-11-09"
                          "---"
                          "•unbalanced{")
                (hasheq 'title "Broken" 'date "2026-11-09")))

(test-case "punct: the first of two lines with one key wins, as in the module"
  (check-equal? (metas-of "#lang punct" "---" "title: One" "title: Two" "---")
                (hasheq 'title "One")))

(test-case "punct: no metas block"
  (check-equal? (metas-of "#lang punct" "" "Just a body.") (hasheq)))

;; ---------------------------------------------------------------------------
;; camp/page sources

(test-case "camp/page: keywords with literal values"
  (check-equal? (metas-of "#lang camp/page"
                          ""
                          "(require racket/string)"
                          ""
                          "#:title \"Library\""
                          "#:output-path \"library/\""
                          "#:draft? #t"
                          "#:order 3"
                          "#:tags '(\"a\" \"b\")"
                          "#:summary (string-append \"not\" \" literal\")"
                          ""
                          "`(div ,(string-join '(\"x\" \"y\")))")
                (hasheq 'title "Library"
                        'output-path "library/"
                        'draft? #t
                        'order 3
                        'tags '("a" "b"))))

(test-case "camp/page: the first of two keywords with one name wins, as in the module"
  (check-equal? (metas-of "#lang camp/page" "#:title \"One\"" "#:title \"Two\"")
                (hasheq 'title "One")))

(test-case "camp/page: metas before a form that cannot be read"
  (check-equal? (metas-of "#lang camp/page" "#:title \"Half\"" "(div" "#:date \"2026-01-01\"")
                (hasheq 'title "Half")))

;; ---------------------------------------------------------------------------
;; Other sources

(test-case "a source in another language states no metas"
  (check-equal? (metas-of "#lang racket/base" "(provide doc)" "#:title \"No\"") (hasheq))
  (check-equal? (metas-of "#lang punctual" "---" "title: No" "---") (hasheq))
  (check-equal? (metas-of "#lang camp/pages" "#:title \"No\"") (hasheq)))

(test-case "an empty source"
  (check-equal? (source-metas (make-temporary-file "source-~a.rkt" #:base-dir dir)) (hasheq)))

(delete-directory/files dir)
