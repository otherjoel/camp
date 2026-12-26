#lang racket/base

;; Tests for custom Finder icons (macOS only)

(require racket/file
         racket/runtime-path
         rackunit)

(define-runtime-path icns "../../camp-app/app.icns")

(when (eq? (system-type 'os) 'macosx)
  (define set-file-icon! (dynamic-require 'camp/app/private/mac-icon 'set-file-icon!))
  (define dir (make-temporary-directory "camp-icon-~a"))
  (check-false (set-file-icon! dir (build-path dir "missing.icns")))
  (check-true (set-file-icon! dir (simplify-path icns)))
  (check-true (file-exists? (build-path dir "Icon\r")))
  (delete-directory/files dir))
