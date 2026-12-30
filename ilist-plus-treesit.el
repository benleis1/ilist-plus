;;; ilist-plus-treesit.el --- Treesitter indexers for ilist-plus -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Benjamin Leis

;; SPDX-License-Identifier: MIT

;; Author: Benjamin Leis <benleis1@gmail.com>
;; Maintainer: Benjamin Leis <benleis1@gmail.com>
;; Assisted-by: Claude:Opus
;; URL: https://github.com/benleis1/ilist-plus

;;; Commentary:

;; Hierarchical imenu indexes for treesitter java and typst.  Autoloaded by
;; ilist-plus the first time one of them is called.

;;; Code:

(require 'treesit)
(require 'ilist-plus)

;; Generate a marker for the given node
;; This can only be done while in the buffer
(defun ilist-plus-make-marker (buffer point)
  "Make a marker at the given POINT in the BUFFER."
  (with-current-buffer buffer
    (copy-marker point)))

(defun ilist-plus-get-def-name (node)
  "Return the treesitter NODE name."
  (treesit-node-text
   (treesit-node-child-by-field-name node "name") t))

(defun ilist-plus-get-field-name (node)
  "Treesitter NODE name function for class fields."
  (treesit-node-text
   (treesit-node-child-by-field-name (treesit-node-child-by-field-name node "declarator") "name") t))

(defun ilist-plus-leaf (node buffer name-func)
  "Simple wrapper to make an imenu leaf from a treesitter NODE.
BUFFER supplies the buffer the node is from and NAME-FUNC is a mapping
functor like `ilist-plus-get-field-name'."
  (cons (funcall name-func node)
        (ilist-plus-make-marker buffer (treesit-node-start node))))

;; Sort a list of imenu nodes
(defun ilist-plus-sort (seq)
  (sort seq 'ilist-plus-compare))

;; Walk the parent node class of an interface, class or enum and
;; construct a list of all fields, constructors and methods.
;; Recursion occurs when there is an inner class.
(defun ilist-plus-walk-object-declaration (classnode buffer)
  (let ((constructors ())
        (fields ())
        (methods ())
        (inner-classes ())
        (result ())
        (orderfn (if (eq ilist-plus-sort-strategy 'alphabetical) 'ilist-plus-sort 'reverse)))
    (dolist (node (treesit-node-children classnode))
      (progn
        (cond ((equal (treesit-node-type node) "constructor_declaration")
               (push (ilist-plus-leaf node buffer 'ilist-plus-get-def-name) constructors))

              ((equal (treesit-node-type node) "method_declaration")
               (push (ilist-plus-leaf node buffer 'ilist-plus-get-def-name) methods))

              ((equal (treesit-node-type node) "class_declaration")
               (let* ((body (treesit-node-child-by-field-name node "body"))
                      (classname (ilist-plus-get-def-name node))
			(subleafs (cons (cons "declaration" (ilist-plus-make-marker buffer (treesit-node-start node)))
					(ilist-plus-walk-object-declaration body buffer))))

                 (push (cons classname subleafs) inner-classes)))

              ((equal (treesit-node-type node) "field_declaration")
               (push (ilist-plus-leaf node buffer 'ilist-plus-get-field-name) fields)))))

    (when inner-classes (push (cons "Inner Classes" (funcall orderfn inner-classes)) result))
    (when methods (push (cons "Methods" (funcall orderfn methods)) result))
    (when fields (push (cons "Fields" (funcall orderfn fields)) result))
    (when constructors (push (cons "Constructors" (funcall orderfn constructors)) result))
    ;; final value
    result))

;; Main routine that walks top level of the grammar tree and constructs imenu nodes
;; to turn on - (setq imenu-create-index-function 'ilist-plus-java-ts-index)
(defun ilist-plus-java-ts-index (&optional buffer)
  (interactive)
  (unless buffer (setq buffer (current-buffer)))
  (with-current-buffer (if buffer (get-buffer buffer) (current-buffer))
    (let ((classes '())
          (interfaces '())
          (enums '())
          (result '()))

      (dolist (node (treesit-node-children (treesit-buffer-root-node)))
        (let ((type (treesit-node-type node)))
          (when (or (equal type "class_declaration")
                    (equal type "interface_declaration")
                    (equal type "enum_declaration"))
            (let* ((body (treesit-node-child-by-field-name node "body"))
                   (subleafs  (when body (ilist-plus-walk-object-declaration body buffer)))
                   (objectname (ilist-plus-get-def-name node))
                   (object-start (treesit-node-start node)))

              (push (cons "declaration" (ilist-plus-make-marker buffer object-start)) subleafs)

              (cond ((equal type "class_declaration")
                     (push (cons objectname subleafs) classes))
                    ((equal type "enum_declaration")
                     (push (cons objectname subleafs) enums))
                    ((equal type "interface_declaration")
                     (push (cons objectname subleafs) interfaces)))))))

      (when enums (push (cons "Enums" (reverse enums)) result))
      (when classes (push (cons "Classes" (reverse classes)) result))
      (when interfaces (push (cons "Interfaces" (reverse interfaces)) result))
      result)))

;; Typst.  Headings are flat siblings in the grammar, so nest them by level.

(defun ilist-plus-typst-plain-text (node)
  "Return the text of the typst NODE without its markup."
  (let* ((type (treesit-node-type node))
         (call (and (equal type "code") (treesit-node-child node 0 t)))
         (body (and call (equal (treesit-node-type call) "call")
                    (treesit-node-child call -1 t))))
    (cond
     ((member type '("label" "comment")) "")
     ((equal type "escape") (substring (treesit-node-text node t) 1))
     ((equal (treesit-node-type body) "content")
      (ilist-plus-typst-plain-text body))
     ((= (treesit-node-child-count node) 0) (treesit-node-text node t))
     (t (let ((pos (treesit-node-start node))
              (markup (pcase type
                        ("heading" "\\`=+\\'")
                        ((or "strong" "emph" "raw_span" "content")
                         "\\`[]*_`[]\\'")))
              parts)
          (dolist (child (treesit-node-children node))
            (push (buffer-substring-no-properties
                   pos (treesit-node-start child))
                  parts)
            (unless (and markup
                         (string-match-p markup (treesit-node-type child)))
              (push (ilist-plus-typst-plain-text child) parts))
            (setq pos (treesit-node-end child)))
          (push (buffer-substring-no-properties pos (treesit-node-end node))
                parts)
          (apply #'concat (nreverse parts)))))))

(defun ilist-plus-typst-nest (headings)
  "Nest HEADINGS, a list of (LEVEL NAME . POSITION), into an imenu alist."
  (let (index)
    (while headings
      (pcase-let ((`(,level ,name . ,pos) (pop headings))
                  (children nil))
        (while (and headings (> (caar headings) level))
          (push (pop headings) children))
        (push (if children
                  ;; Leading glyph entry jumps to the parent heading itself.
                  (cons name (cons (cons "" pos)
                                   (ilist-plus-typst-nest (nreverse children))))
                (cons name pos))
              index)))
    (nreverse index)))

;; to turn on - (setq imenu-create-index-function 'ilist-plus-typst-ts-index)
(defun ilist-plus-typst-ts-index ()
  "Return the typst imenu index with headings nested by level."
  (let ((headings
         (mapcar (pcase-lambda (`(,_ . ,node))
                   (cons (length (treesit-node-text
                                  (treesit-node-child node 0) t))
                         (cons (string-trim (ilist-plus-typst-plain-text node))
                               (copy-marker (treesit-node-start node)))))
                 (treesit-query-capture 'typst '((heading) @heading)))))
    ;; Keep the other categories the major mode defines, such as Functions.
    (append (assoc-delete-all "Headings" (treesit-simple-imenu))
            (and headings
                 `(("Headings" . ,(ilist-plus-typst-nest headings)))))))

(provide 'ilist-plus-treesit)
;;; ilist-plus-treesit.el ends here
