#lang racket/base

;; Custom Finder icons (macOS). Since macOS 26 the system shrinks a bundle's
;; own .icns onto a gray rounded square; a custom icon is drawn as it is.

(require ffi/unsafe
         ffi/unsafe/nsstring
         ffi/unsafe/objc)

(provide set-file-icon!)

(void (ffi-lib "/System/Library/Frameworks/AppKit.framework/AppKit"))
(import-class NSImage NSWorkspace)

;; Returns whether the icon was set
(define (set-file-icon! file icon)
  (define image
    (tell (tell NSImage alloc) initWithContentsOfFile: #:type _NSString (path->string icon)))
  (and image
       (begin0
         (tell #:type _BOOL (tell NSWorkspace sharedWorkspace)
               setIcon: image
               forFile: #:type _NSString (path->string file)
               options: #:type _ulong 0)
         (tellv image release))))
