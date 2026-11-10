#lang racket/base

(require racket/contract
         "private/xref.rkt")

(provide/contract
 [defterm (->* () #:rest list? list?)]
 [term (->* () (#:key (or/c string? #f)) #:rest list? list?)]
 [page-ref (->* (string?) #:rest list? list?)])
