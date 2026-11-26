#lang racket/base

(require (for-syntax racket/base)
         gregor
         hash-view
         racket/match
         racket/path
         "dates.rkt")

(provide
 (hash-view-out site)
 (hash-view-out collection)
 (hash-view-out feed-config)
 (struct-out page)
 page-link
 page-link?
 page-link-url
 page-link-title
 page-link-metas
 page-link-date
 page-link-updated
 (struct-out site-info)
 (struct-out exn:fail:camp:page)
 with-page-failures
 (hash-view-out context)
 ;; Pagination
 (struct-out pagination)
 (struct-out paginated-content)
 ;; Book publishing
 (hash-view-out book)
 (hash-view-out book-part)
 (hash-view-out part)
 (hash-view-out chapter))

;; ---------------------------------------------------------------------------
;; Configuration hash-views

(hash-view site
  (title
   url
   founded
   authors
   sources
   static-folder
   output-folder
   collections
   [root #:default #f]                ; site root directory, set by load-site
   [racket-collection #:default #f]   ; package collection name, set by load-site
   [deploy-script #:default #f]
   [default-render #:default #f]
   [timezone #:default #f]
   [feeds #:default '()]))

(hash-view collection
  (name
   source
   output-paths
   [render-with #:default #f]
   [order #:default "descending"]
   [sort-key #:default "date"]
   [taxonomies #:default '()]))

(hash-view feed-config
  (filename
   collections
   render-with
   [include-with #:default #f]))

;; ---------------------------------------------------------------------------
;; Structs

(struct page (source-path output-path doc slug collection-name) #:transparent)
(struct page-link (url title metas date updated)
  #:name page-link-info
  #:constructor-name raw-page-link
  #:transparent)

;; As an expression, page-link is make-page-link; as a match pattern it takes
;; either the constructor's 3 fields or all 5.
(define-match-expander page-link
  (λ (stx)
    (syntax-case stx ()
      [(_ url title metas) #'(page-link-info url title metas _ _)]
      [(_ url title metas date updated) #'(page-link-info url title metas date updated)]))
  (λ (stx)
    (syntax-case stx ()
      [(_ arg ...) #'(make-page-link arg ...)]
      [_ #'make-page-link])))

;; date and updated are derived from metas so they can never disagree with them
(define make-page-link
  (procedure-rename
   (λ (url title metas)
     (define published (cond [(hash-ref metas 'date #f) => meta->moment] [else #f]))
     (define raw-updated (hash-ref metas 'updated #f))
     (define updated (if (and published raw-updated) (meta->moment raw-updated) published))
     (when (and published (moment<? updated published))
       (raise-arguments-error 'page-link
                              "updated is earlier than date"
                              "page" url
                              "date" (hash-ref metas 'date)
                              "updated" raw-updated))
     (raw-page-link url title metas published updated))
   'page-link))

(struct site-info (pages term-index page-index taxonomy-index
                   pages-by-collection       ; collection-name → (listof page?)
                   page-links-by-collection  ; collection-name → (listof page-link?)
                   page-by-slug)             ; slug → page?
  #:transparent)

;; ---------------------------------------------------------------------------
;; Page failures

(define (exn-srclocs e)
  (if (exn:srclocs? e) ((exn:srclocs-accessor e) e) '()))

(struct exn:fail:camp:page exn:fail (source cause)
  #:property prop:exn:srclocs (λ (e) (exn-srclocs (exn:fail:camp:page-cause e))))

;; A failure in body is the failure of the page at source, unless its source
;; locations are all in other files (a module that the page requires, say)
(define-syntax-rule (with-page-failures source body ...)
  (call-with-page-failures source (λ () body ...)))

(define (call-with-page-failures source thunk)
  (define (elsewhere? e)
    (define files (filter path? (map srcloc-source (exn-srclocs e))))
    (and (pair? files)
         (not (member (simple-form-path source) (map simple-form-path files)))))
  (with-handlers ([(λ (e) (and (exn:fail? e) (not (elsewhere? e))))
                   (λ (e)
                     (raise (exn:fail:camp:page (exn-message e) (exn-continuation-marks e)
                                                source e)))])
    (thunk)))

;; ---------------------------------------------------------------------------
;; Pagination

(struct pagination
  (page-num        ; positive-integer?
   total-pages     ; positive-integer?
   total-items     ; natural?
   base-url        ; string?
   current-url     ; string?
   prev-url        ; (or/c string? #f)
   next-url)       ; (or/c string? #f)
  #:transparent)

(struct paginated-content
  (collection-name  ; string?
   per-page         ; exact-positive-integer?
   page-slug        ; string?
   render-proc)     ; (-> (listof page-link?) pagination? xexpr?)
  #:transparent)

;; ---------------------------------------------------------------------------
;; Render context

(hash-view context
  (slug
   url
   collection
   taxonomies
   [source #:default #f]))

;; ---------------------------------------------------------------------------
;; Book publishing hash-views

;; Book configuration (from #lang camp/book)
(hash-view book
  (render-with                        ; (list module-path identifier)
   output-folder
   parts
   [path #:default #f]                ; absolute path to book file, set by load-book
   [includes #:default '()]))         ; files/dirs to copy to output before typst

;; Book part configuration (from [[parts]] in book config)
(hash-view book-part
  (name
   [pages #:default '()]
   [collections #:default '()]
   [date-from #:default #f]
   [date-to #:default #f]
   [taxonomies #:default #hasheq()]))

;; Gathered part (passed to render procedure)
(hash-view part
  (name
   chapters))

;; Gathered chapter (passed to render procedure)
(hash-view chapter
  (slug
   doc))
