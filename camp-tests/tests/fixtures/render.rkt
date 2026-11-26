#lang racket/base

;; Minimal render functions for testing

(require camp
         racket/file
         racket/format)

(provide feed-content
         render-or-fail
         render-page
         render-post
         render-with-asset
         render-with-stylesheet)

(define (render-with-stylesheet doc context)
  `(html (head (link ((rel "stylesheet") (href ,(static-url "/style.css")))))
         (body ,@(camp-doc->html-xexpr doc))))

(define (feed-content doc context)
  `(p "Feed content for " ,(context-url context)))

(define (render-page doc context)
  `(html (body ,@(camp-doc->html-xexpr doc))))

(define (render-post doc context)
  `(html (body ,@(camp-doc->html-xexpr doc))))

(define (render-or-fail doc context)
  (when (hash-ref (document-metas doc) 'fail? #f)
    (error 'render-or-fail "the page asked to fail"))
  (render-page doc context))

(define (render-with-asset doc context)
  (define asset
    (build-path (current-output-dir) "assets" (~a (context-slug context) ".txt")))
  (make-parent-directory* asset)
  (display-to-file (context-slug context) asset #:exists 'replace)
  (render-page doc context))
