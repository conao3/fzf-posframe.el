;;; fzf-posframe-tests.el --- Test definitions for fzf-posframe  -*- lexical-binding: t; -*-

;; Copyright (C) 2019  Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; URL: https://github.com/conao3/fzf-posframe.el

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; Test definitions for `fzf-posframe'.


;;; Code:

(require 'cl-lib)
(require 'cort)
(require 'fzf-posframe)


(cort-deftest fzf-posframe-display-options
  '((:equal
     (let ((fzf-posframe-parameters '((left-fringe . 4)))
           (fzf-posframe-border-width 3))
       (cl-letf (((symbol-function 'fzf-posframe-workable-p)
                  (lambda () t))
                 ((symbol-function 'face-attribute)
                  (lambda (face _attribute &rest _)
                    (if (eq face 'fzf-posframe-border) "gray50" 'unspecified)))
                 ((symbol-function 'posframe-show)
                  (lambda (_buffer &rest args)
                    (mapcar (lambda (key) (plist-get args key))
                            '(:accept-focus :lines-truncate :foreground-color
                              :background-color :internal-border-width
                              :internal-border-color :override-parameters)))))
         (fzf-posframe-display-at-frame-center "test")))
     '(t t nil nil 3 "gray50" ((left-fringe . 4))))))

(cort-deftest fzf-posframe-placement
  '((:equal
     (let ((fzf-posframe-width nil)
           (fzf-posframe-height nil)
           (info '(:parent-frame-height 600 :posframe-height 200
                   :parent-window-width 800 :posframe-width 300
                   :parent-window-left 25 :parent-window-top 0
                   :parent-window-height 570 :mode-line-height 18
                   :minibuffer-height 14)))
       (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t))
                 ((symbol-function 'posframe-show)
                  (lambda (_buffer &rest args)
                    (funcall (plist-get args :poshandler) info))))
         (list (fzf-posframe-display-at-frame-bottom-left "test")
               (fzf-posframe-display-at-frame-bottom-window-center "test"))))
     '((0 . 368) (275 . 368)))
    (:equal
     (let ((fzf-posframe-width 60)
           (fzf-posframe-height 15)
           (fzf-posframe-min-height 10))
       (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t))
                 ((symbol-function 'set-frame-size-and-position-pixelwise)
                  #'ignore)
                 ((symbol-function 'posframe--set-frame-size-and-position)
                  #'ignore)
                 ((symbol-function 'frame-parameter)
                  (lambda (_frame _parameter) 3))
                 ((symbol-function 'posframe-show)
                  (lambda (_buffer &rest args)
                    (list (plist-get args :min-height)
                          (funcall (plist-get args :poshandler)
                                   '(:parent-frame-height 600
                                     :posframe-height 210 :posframe-width 360
                                     :mode-line-height 18 :minibuffer-height 14))))))
         (fzf-posframe-display-at-frame-bottom-left "test")))
     '(15 (0 . 352)))
    (:equal
     (let ((fzf-posframe-style 'unknown-style))
       (cl-letf (((symbol-function 'fzf-posframe-display-at-point)
                  (lambda (buffer) (list 'point buffer))))
         (fzf-posframe-display "test")))
     '(point "test"))))

(cort-deftest fzf-posframe-start
  '((:equal
     ;; With no graphical display, preserve the upstream call and its result.
     (fzf-posframe--start #'list "/tmp/" 'action "--preview")
     '("/tmp/" action "--preview"))
    (:equal
     (let ((fzf/buffer-name " *fzf-posframe startup test*")
           (fzf--hook #'ignore)
           (fzf-posframe--session nil)
           (origin (current-buffer))
           (buffer (generate-new-buffer " *fzf-posframe startup test*"))
           calls)
       (unwind-protect
           (let ((process (make-pipe-process :name "fzf-posframe-test"
                                            :buffer buffer :noquery t)))
             (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t))
                       ((symbol-function 'fzf-posframe--prepare-terminal)
                        (lambda (buf proc _parent handler legacy)
                          (push (list (eq buf buffer) (eq proc process)
                                      handler legacy)
                                calls)))
                       ((symbol-function 'fzf-posframe-display)
                        (lambda (buf)
                          (push (list (eq buf buffer) (eq (current-buffer) origin))
                                calls)
                          nil)))
               (list (fzf-posframe--start
                      (lambda (&rest args)
                        (push (cons fzf/maximize args) calls)
                        (switch-to-buffer buffer)
                        'started)
                      "/tmp/" 'action "--preview")
                     (nreverse calls)
                     (buffer-live-p buffer))))
         (when (buffer-live-p buffer)
           (kill-buffer buffer))))
     '(started ((t "/tmp/" action "--preview") (t t ignore nil) (t t)) nil))))

(cort-deftest fzf-posframe-legacy-start
  '((:equal
     (let ((fzf/args "-x"))
       (list (fzf-posframe--run-start (lambda () fzf/args) nil t " *fzf test*")
             fzf/args))
     '("-x --print-query" "-x"))))

(cort-deftest fzf-posframe-scoped-exit-and-cleanup
  '((:equal
     (let ((buffer (generate-new-buffer " *fzf-posframe exit test*"))
           (fzf-posframe--session nil)
           messages)
       (unwind-protect
           (cl-letf (((symbol-function 'posframe-delete-frame)
                      (lambda (buf) (push (eq buf buffer) messages))))
             (let* ((process (make-pipe-process :name "fzf-posframe-exit-test"
                                                :buffer buffer :noquery t))
                    (handler (lambda (name _) (push name messages)))
                    (fzf--hook handler))
               (setq fzf-posframe--session buffer)
               (with-current-buffer buffer (use-local-map term-raw-map))
               (fzf-posframe--prepare-terminal
                buffer process (selected-frame) handler nil)
               (with-temp-buffer (term-handle-exit "unrelated" "finished"))
               (with-current-buffer buffer
                 (cl-letf (((symbol-function 'term-send-raw-string)
                            (lambda (keys) (push keys messages))))
                   (call-interactively (key-binding [escape])))
                 (term-handle-exit "fzf" "finished"))
               (with-temp-buffer (term-handle-exit "later" "finished"))
               (list (reverse messages) (buffer-live-p buffer)
                     fzf-posframe--session fzf--hook)))
         (when (buffer-live-p buffer)
           (kill-buffer buffer))))
     '(("\e" "fzf" t) nil nil nil))))

;;; fzf-posframe-tests.el ends here
