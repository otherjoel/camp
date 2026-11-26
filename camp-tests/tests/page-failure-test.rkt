#lang racket/base

;; Tests for exn:fail:camp:page: collect and build! name the source of the
;; page at which they failed

(require rackunit
         racket/file
         racket/path
         camp
         camp/build)

(define (write-page! p . body)
  (make-parent-directory* p)
  (display-lines-to-file (list* "#lang punct" "---" "title: Page" "date: 2026-01-01" "---" body)
                         p #:exists 'truncate))

;; Calls proc with a new site, whose blog folder has one good page, and the
;; path of another page for proc to write
(define (call-with-test-site proc)
  (define root (make-temporary-directory "camp-page-failure-test-~a"))
  (dynamic-wind
   void
   (λ ()
     (display-lines-to-file
      '("#lang camp/site"
        ""
        "title = \"Page Failure Test Site\""
        "url = \"https://test.example.com\""
        "founded = 2024-01-01"
        "authors = [\"Test (test@example.com)\"]"
        "output-folder = \"out\""
        "default-render = '(camp/tests/fixtures/render render-or-fail)'"
        ""
        "[[collections]]"
        "name = \"blog\""
        "source = \"blog/*\""
        "output-paths = \"blog/*/\"")
      (build-path root "site.rkt"))
     (write-page! (build-path root "blog" "a-good-page.md.rkt") "Fine.")
     (proc (load-site (build-path root "site.rkt")) (build-path root "blog" "other.md.rkt")))
   (λ () (delete-directory/files root))))

(define (failure-of thunk)
  (with-handlers ([exn:fail? values])
    (thunk)
    #f))

(test-case "collect: a source that cannot be read"
  (call-with-test-site
   (λ (site other)
     (display-lines-to-file '("#lang punct" "---" "title: Broken" "summary: " "---") other)
     (define e (failure-of (λ () (collect site))))
     (check-pred exn:fail:camp:page? e)
     (check-equal? (exn:fail:camp:page-source e) other)
     (check-regexp-match #rx"Line in metas block" (exn-message e)))))

(test-case "collect: a source that fails when it runs"
  (call-with-test-site
   (λ (site other)
     (write-page! other "•(error \"boom\")")
     (define e (failure-of (λ () (collect site))))
     (check-pred exn:fail:camp:page? e)
     (check-equal? (exn:fail:camp:page-source e) other)
     (check-regexp-match #rx"boom" (exn-message e)))))

(test-case "collect: an error in a module that the source requires is not the page's"
  (call-with-test-site
   (λ (site other)
     (display-to-file "#lang racket/base\n(define)\n" (build-path (path-only other) "helper.rkt"))
     (display-lines-to-file '("#lang punct \"helper.rkt\"" "---" "title: Dependent" "date: 2026-01-01" "---")
                            other)
     (define e (failure-of (λ () (collect site))))
     (check-pred exn:fail:syntax? e)
     (check-false (exn:fail:camp:page? e)))))

(test-case "build!: a page that fails to render"
  (call-with-test-site
   (λ (site other)
     (display-lines-to-file '("#lang punct" "---" "title: Unrenderable" "date: 2026-01-02" "fail?: yes" "---")
                            other)
     (define info (collect site))
     (define e (failure-of (λ () (build! site info))))
     (check-pred exn:fail:camp:page? e)
     (check-equal? (exn:fail:camp:page-source e) other)
     (check-regexp-match #rx"asked to fail" (exn-message e)))))

(test-case "a site with no failing page builds"
  (call-with-test-site
   (λ (site other)
     (write-page! other "Also fine.")
     (check-false (failure-of (λ () (build! site (collect site))))))))
