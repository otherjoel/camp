#lang racket/base

(require racket/format
         racket/list
         racket/string
         gregor
         "dates.rkt"
         "structs.rkt")

(provide filter-pages
         normalize-taxonomy-value)

;; ---------------------------------------------------------------------------
;; Taxonomy Value Normalization

(define (normalize-taxonomy-value val)
  (cond
    [(not val) '()]
    [(string? val)
     (map string-trim (string-split val ","))]
    [(list? val)
     (map (λ (v) (if (symbol? v) (symbol->string v) (~a v))) val)]
    [else '()]))

;; ---------------------------------------------------------------------------
;; Page Filtering

(define (filter-pages pages
                      #:date-from [date-from #f]
                      #:date-to [date-to #f]
                      #:date-key [date-key 'date]
                      #:taxonomies [taxonomies #hasheq()])
  (for/list ([pl (in-list pages)]
             #:when (and (passes-date-filter? pl date-from date-to date-key)
                         (passes-taxonomy-filter? pl taxonomies)))
    pl))

;; ---------------------------------------------------------------------------
;; Date Filtering

(define (passes-date-filter? pl date-from date-to date-key)
  (cond
    [(and (not date-from) (not date-to)) #t]
    [(page-link-moment pl date-key)
     => (λ (m)
          (define page-date (->date m))
          (and (or (not date-from) (date>=? page-date (->date date-from)))
               (or (not date-to) (date<=? page-date (->date date-to)))))]
    [else #f]))  ; no date means excluded from date-filtered results

(define (page-link-moment pl key)
  (case key
    [(date) (page-link-date pl)]
    [(updated) (page-link-updated pl)]
    [else (cond [(hash-ref (page-link-metas pl) key #f) => meta->moment]
                [else #f])]))

;; ---------------------------------------------------------------------------
;; Taxonomy Filtering

(define (passes-taxonomy-filter? pl taxonomies)
  (cond
    [(hash-empty? taxonomies) #t]
    [else
     (define metas (page-link-metas pl))
     (for/and ([(tax-key filter-val) (in-hash taxonomies)])
       (define tax-sym (if (symbol? tax-key) tax-key (string->symbol tax-key)))
       (define page-terms (normalize-taxonomy-value (hash-ref metas tax-sym #f)))
       (cond
         [(string? filter-val)
          ;; Exact match: page must have this term
          (member filter-val page-terms)]
         [(list? filter-val)
          ;; Any match: page must have at least one of these terms
          (for/or ([term (in-list filter-val)])
            (member term page-terms))]
         [else #t]))]))  ; ignore invalid filter values
