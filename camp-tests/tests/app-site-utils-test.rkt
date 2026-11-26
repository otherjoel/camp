#lang racket/base

;; Tests for camp/app/private/site-utils (page listing entries)

(require rackunit
         racket/file
         racket/path
         camp/app/private/site-utils)

(define fixture-site
  (load-site
   (simplify-path
    (build-path (path-only (syntax-source #'here))
                "fixtures" "test-site" "site.rkt"))))

(define (entry-for entries filename)
  (for/first ([e (in-vector entries)]
              #:when (equal? (path->string (file-name-from-path (vector-ref e 4))) filename))
    e))

(define-values (date-col title-col status-col url-col) (values 0 1 2 3))

;; ---------------------------------------------------------------------------
;; Draft status column

(define fixture-entries
  (get-pages-in-folder fixture-site (build-path (site-root fixture-site) "blog")))

(check-equal? (vector-ref (entry-for fixture-entries "draft-post.md.rkt") status-col) "Draft")
(check-equal? (vector-ref (entry-for fixture-entries "first-post.md.rkt") status-col) "")

;; ---------------------------------------------------------------------------
;; Title search

(define (titles-matching query)
  (sort (for/list ([e (in-vector (pages-matching-title fixture-entries query))])
          (vector-ref e title-col))
        string<?))

(test-case "an empty search matches every page"
  (check-equal? (titles-matching "") '("Draft Post" "First Post" "Second Post" "Third Post")))

(test-case "a search matches anywhere in the title, ignoring case"
  (check-equal? (titles-matching "POST") '("Draft Post" "First Post" "Second Post" "Third Post"))
  (check-equal? (titles-matching "ir") '("First Post" "Third Post"))
  (check-equal? (titles-matching "d p") '("Second Post" "Third Post"))
  (check-equal? (titles-matching "zebra") '()))

(test-case "a search matches only titles"
  (check-equal? (titles-matching "2024") '())
  (check-equal? (titles-matching "custom-slug") '()))

;; ---------------------------------------------------------------------------
;; URL of a source

(define fixture-root (site-root fixture-site))

(test-case "a source's URL is the one its page listing shows"
  (check-equal? (source-url fixture-site (build-path fixture-root "blog" "third-post.md.rkt"))
                "/blog/2024/03/custom-slug/")
  (check-equal? (source-url fixture-site (build-path fixture-root "blog" "." "first-post.md.rkt"))
                "/blog/2024/01/first-post/"))

(test-case "a file that is not a source of the site has no URL"
  (check-false (source-url fixture-site (build-path fixture-root "site.rkt")))
  (check-false (source-url fixture-site (build-path fixture-root "blog" "no-such.md.rkt"))))

;; ---------------------------------------------------------------------------
;; Entries come from the text of the sources, which are never compiled

(define temp-root (make-temporary-directory "camp-site-utils-test-~a"))
(define temp-blog (build-path temp-root "blog"))
(define temp-site (hash-set fixture-site 'root temp-root))

(define (write-source! name . lines)
  (define p (build-path temp-blog name))
  (make-parent-directory* p)
  (display-lines-to-file lines p)
  p)

(define broken
  (write-source! "broken.md.rkt"
                 "#lang punct no/such/module"
                 "---"
                 "title: Broken Page"
                 "summary: "
                 "date: 2024-03-05"
                 "---"
                 "•unbalanced{"))
(define broken-draft
  (write-source! "broken-draft.md.rkt"
                 "#lang punct" "---" "title: Broken Draft" "date: 2024-03-06" "draft?: true" "---"
                 "•(no-such-function)"))
(void
 (write-source! "listing.page.rkt"
                "#lang camp/page" "#:title \"Listing\"" "#:output-path \"listing/\"" "(unbalanced")
 (write-source! "opaque.md.rkt" "#lang racket/base" "(provide doc)" "(define doc 'not-a-doc)")
 (file-or-directory-permissions
  (write-source! "locked.md.rkt" "#lang punct" "---" "title: Locked" "---")
  #o000))

(define (temp-entries [failed #f])
  (get-pages-in-folder temp-site temp-blog failed))

(test-case "a page that does not compile keeps its date, title and URL"
  (define e (entry-for (temp-entries) "broken.md.rkt"))
  (check-equal? (vector-ref e date-col) "2024-03-05")
  (check-equal? (vector-ref e title-col) "Broken Page")
  (check-equal? (vector-ref e status-col) "")
  (check-equal? (vector-ref e url-col) "/blog/2024/03/broken/"))

(test-case "camp/page keywords give the title and the output path"
  (define e (entry-for (temp-entries) "listing.page.rkt"))
  (check-equal? (vector-ref e title-col) "Listing")
  (check-equal? (vector-ref e url-col) "/listing/"))

(test-case "a source with no title in its text shows its file name"
  (check-equal? (vector-ref (entry-for (temp-entries) "opaque.md.rkt") title-col) "opaque"))

(test-case "a source that cannot be opened shows its file name"
  (check-equal? (vector-ref (entry-for (temp-entries) "locked.md.rkt") title-col) "locked"))

(test-case "the page at which the last build stopped has the status Error"
  (check-equal? (vector-ref (entry-for (temp-entries broken) "broken.md.rkt") status-col) "Error")
  (check-equal? (vector-ref (entry-for (temp-entries broken) "broken-draft.md.rkt") status-col) "Draft")
  (check-equal? (vector-ref (entry-for (temp-entries broken-draft) "broken-draft.md.rkt") status-col)
                "Error"))

(test-case "listing compiles nothing"
  (check-equal? (vector-length (temp-entries)) 5)
  (check-false (directory-exists? (build-path temp-blog "compiled"))))

(delete-directory/files temp-root)
