#lang racket/base

;; Feed include-with predicates for testing

(require camp
         gregor)

(provide since-february?)

(define (since-february? pl)
  (date>=? (->date (page-link-date pl)) (date 2024 2 1)))
