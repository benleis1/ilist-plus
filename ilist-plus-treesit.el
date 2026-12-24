;;; ilist-plus-treesit.el --- Treesitter indexers for ilist-plus -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Benjamin Leis

;; SPDX-License-Identifier: MIT

;; Author: Benjamin Leis <benleis1@gmail.com>
;; Maintainer: Benjamin Leis <benleis1@gmail.com>
;; Assisted-by: Claude:Opus
;; URL: https://github.com/benleis1/ilist-plus

;;; Commentary:

;; Hierarchical imenu index for treesitter java.  Autoloaded by ilist-plus
;; the first time `ilist-plus-java-ts-index' is called.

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

(defun ilist-plus-compare (left right)
  "Compare two imenu nodes LEFT and RIGHT."
  (string-lessp (car left) (car right)))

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
          (subresults '())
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
              (unless (assoc type subresults) (push (cons type nil) subresults))
              (push (cons objectname subleafs) (cdr (assoc type subresults)))

              (cond ((equal type "class_declaration")
                     (push (cons objectname subleafs) classes))
                    ((equal type "enum_declaration")
                     (push (cons objectname subleafs) enums))
                    ((equal type "interface_declaration")
                     (push (cons objectname subleafs) interfaces)))))))

      (when enums (push (cons "Enums" (reverse enums)) result))
      (when (assoc "class_declaration" subresults)
        (push (cons "Classes" (reverse (cdr (assoc "class_declaration" subresults)))) result))
      (when interfaces (push (cons "Interfaces" (reverse interfaces)) result))
      result)))

(provide 'ilist-plus-treesit)
;;; ilist-plus-treesit.el ends here
