#lang racket/base

;; Pure utility functions for site operations

(require camp
         camp/log
         (only-in camp/private/build doc-output-path output-path->url)
         (only-in camp/private/dates current-site-timezone)
         racket/list
         racket/path
         racket/string
         racket/vector
         (only-in camp/private/collections is-source? path->slug source-metas))

(provide (all-from-out camp) ; includes resolve-site-spec
         source-pattern->directory
         get-source-folders
         get-pages-in-folder
         pages-matching-title
         source-url
         folder->collection)

;; ============================================================================
;; Path utilities

(define (source-pattern->directory source-pattern)
  (define p (string->path source-pattern))
  (define parts (explode-path p))
  (if (= 1 (length parts))
      "."
      (apply build-path (drop-right parts 1))))

;; ============================================================================
;; Site data extraction

(define (get-source-folders site)
  (define root (site-root site))
  (list->vector
   (filter directory-exists?
           (for/list ([coll (in-list (site-collections site))])
             (define source-pattern (collection-source coll))
             (build-path root (source-pattern->directory source-pattern))))))

(define (folder->collection site folder)
  (define root (site-root site))
  (for/first ([coll (in-list (site-collections site))]
              #:when (equal? (simplify-path (build-path root (source-pattern->directory (collection-source coll))))
                             (simplify-path folder)))
    coll))

;; failed is the source at which the last build stopped, or #f
(define (get-pages-in-folder site folder [failed #f])
  (define root (site-root site))
  (define source-ext (site-sources site))
  (define pages
    (parameterize ([current-site-timezone (site-timezone site)])
      (for/list ([coll (in-list (site-collections site))])
        (define source-dir
          (build-path root (source-pattern->directory (collection-source coll))))
        (if (equal? (simplify-path source-dir) (simplify-path folder))
            (get-pages-for-directory folder source-ext coll failed)
            '()))))
  (list->vector (flatten pages)))

;; Case-insensitive substring match on the title column
(define (pages-matching-title pages query)
  (define q (string-foldcase query))
  (vector-filter (λ (e) (string-contains? (string-foldcase (format "~a" (vector-ref e 1))) q))
                 pages))

(define (source-url site p)
  (define target (simple-form-path p))
  (define dir (path-only target))
  (for*/first ([folder (in-vector (get-source-folders site))]
               #:when (equal? (path->directory-path (simple-form-path folder)) dir)
               [e (in-vector (get-pages-in-folder site folder))]
               #:when (equal? (simple-form-path (vector-ref e 4)) target))
    (vector-ref e 3)))

;; Rows come from the text of each source (see source-metas), so that listing
;; compiles nothing and a source that does not compile keeps its row
(define (get-pages-for-directory folder source-ext coll failed)
  (define output-pattern (collection-output-paths coll))
  (for/list ([p (in-list (directory-list folder #:build? #t))]
             #:when (and (file-exists? p)
                         (is-source? p source-ext)))
    (define metas (source-metas/safe p))
    (define (meta k) (hash-ref metas k #f))
    (define slug (or (meta 'slug) (path->slug p source-ext)))
    (define url
      (with-handlers ([exn:fail? (λ (_) (path->string (file-name-from-path p)))])
        (output-path->url (doc-output-path (document metas '() '()) slug output-pattern))))
    (vector (or (meta 'date) "")
            (or (meta 'title) slug)
            (cond [(equal? p failed) "Error"]
                  [(meta 'draft?) "Draft"]
                  [else ""])
            url
            p)))

(define (source-metas/safe p)
  (with-handlers ([exn:fail?
                   (λ (e)
                     (log-camp-warning "could not read ~a: ~a"
                                       (file-name-from-path p) (exn-message e))
                     (hasheq))])
    (source-metas p)))
