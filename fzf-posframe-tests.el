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
(require 'ert)
(require 'fzf-posframe)

(ert-deftest fzf-posframe-display-options ()
  (let ((fzf-posframe-parameters '((left-fringe . 4)))
        (fzf-posframe-border-width 3)
        (fzf-posframe-width 12)
        (fzf-posframe-height 15)
        (fzf-posframe-min-width 30)
        (fzf-posframe-min-height nil))
    (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t))
              ((symbol-function 'face-attribute)
               (lambda (face _attribute &rest _)
                 (if (eq face 'fzf-posframe-border) "gray50" 'unspecified)))
              ((symbol-function 'posframe-show)
               (lambda (_buffer &rest options) options)))
      (let ((options (fzf-posframe-display-at-frame-center "test")))
        (should (plist-get options :accept-focus))
        (should (plist-get options :lines-truncate))
        (should-not (plist-get options :background-color))
        (should-not (plist-get options :foreground-color))
        (should (= (plist-get options :width) 30))
        (should (= (plist-get options :min-width) 30))
        (should (= (plist-get options :height) 15))
        (should (= (plist-get options :min-height) 15))
        (should (= (plist-get options :internal-border-width) 3))
        (should (equal (plist-get options :internal-border-color) "gray50"))
        (should (equal (plist-get options :override-parameters)
                       '((left-fringe . 4))))))))

(ert-deftest fzf-posframe-position-includes-border-without-mutating-input ()
  (let ((info (list :posframe-width 100 :posframe-height 50))
        seen)
    (should
     (equal (fzf-posframe--position
             (lambda (plist)
               (setq seen plist)
               '(24 . -30))
             info 6)
            '(24 . 0)))
    (should (equal seen '(:posframe-width 106 :posframe-height 56)))
    (should (equal info '(:posframe-width 100 :posframe-height 50)))))

(ert-deftest fzf-posframe-built-in-placement ()
  (let ((fzf-posframe-position-handler nil)
        (fzf-posframe-width nil)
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
      (let ((fzf-posframe-style 'frame-bottom-left))
        (should (equal (fzf-posframe-display "test") '(0 . 368))))
      (let ((fzf-posframe-style 'frame-bottom-window-center))
        (should (equal (fzf-posframe-display "test") '(275 . 368)))))
    (let ((fzf-posframe-style 'unknown-style))
      (cl-letf (((symbol-function 'fzf-posframe-display-at-point) #'identity))
        (should (eq (fzf-posframe-display 'point-fallback) 'point-fallback))))
    (let ((fzf-posframe-style 'external-style))
      (cl-letf (((symbol-function 'fzf-posframe-display-at-external-style)
                 (lambda (buffer) (list 'external buffer))))
        (should (equal (fzf-posframe-display "test") '(external "test")))))))

(ert-deftest fzf-posframe-fixed-size-placement-uses-outer-size ()
  (let ((fzf-posframe-width 60)
        (fzf-posframe-height 15)
        (fzf-posframe-min-height 10))
    (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t))
              ((symbol-function 'set-frame-size-and-position-pixelwise) #'ignore)
              ((symbol-function 'posframe--set-frame-size-and-position) #'ignore)
              ((symbol-function 'frame-parameter)
               (lambda (_frame _parameter) 3))
              ((symbol-function 'posframe-show)
               (lambda (_buffer &rest args)
                 (funcall (plist-get args :poshandler)
                          '(:parent-frame-height 600 :posframe-height 210
                            :posframe-width 360 :mode-line-height 18
                            :minibuffer-height 14)))))
      (should (equal (fzf-posframe-display-at-frame-bottom-left "test")
                     '(0 . 352))))))

(ert-deftest fzf-posframe-custom-position-overrides-style ()
  (let ((fzf-posframe-position-handler (lambda (info) (plist-get info :point)))
        (fzf-posframe-style 'frame-center)
        (fzf-posframe-width nil)
        (fzf-posframe-height nil))
    (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t))
              ((symbol-function 'posframe-show)
               (lambda (_buffer &rest args)
                 (funcall (plist-get args :poshandler) '(:point (12 . 32))))))
      (should (equal (fzf-posframe-display "test") '(12 . 32))))))

(ert-deftest fzf-posframe-start-proxies-upstream-when-not-workable ()
  (cl-letf (((symbol-function 'fzf-posframe-workable-p) #'ignore))
    (should (equal (fzf-posframe--start #'list "/tmp/" 'action "--preview")
                   '("/tmp/" action "--preview")))))

(ert-deftest fzf-posframe-start-nested-entry-points-only-display-once ()
  (let ((fzf/buffer-name (generate-new-buffer-name " *fzf posframe nested*"))
        (fzf--hook nil)
        (fzf-posframe--session nil)
        (origin (current-buffer))
        (displays 0)
        buffer)
    (unwind-protect
        (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t))
                  ((symbol-function 'fzf-posframe-display)
                   (lambda (buf)
                     (should (eq buf buffer))
                     (should (eq (current-buffer) origin))
                     (cl-incf displays)
                     (selected-frame)))
                  ((symbol-function 'select-frame-set-input-focus) #'ignore))
          (should
           (eq (fzf-posframe--start
                (lambda ()
                  (fzf-posframe--start
                   (lambda ()
                     (should fzf/maximize)
                     (setq buffer (get-buffer-create fzf/buffer-name))
                     (make-pipe-process :name "fzf-posframe-nested"
                                        :buffer buffer :noquery t)
                     (switch-to-buffer buffer)
                     'started))))
               'started))
          (should (= displays 1))
          (should (eq fzf-posframe--session buffer)))
      (fzf-posframe-cleanup))
    (should-not (buffer-live-p buffer))))

(ert-deftest fzf-posframe-start-does-not-adopt-an-unrelated-process ()
  (let* ((buffer (generate-new-buffer " *fzf posframe unchanged*"))
         (fzf/buffer-name (buffer-name buffer))
         (fzf-posframe--session nil))
    (unwind-protect
        (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t)))
          (let ((process (make-pipe-process :name "fzf-posframe-unchanged"
                                            :buffer buffer :noquery t)))
            (should (eq (fzf-posframe--start (lambda () 'no-start)) 'no-start))
            (should (process-live-p process))
            (should-not fzf-posframe--session)))
      (kill-buffer buffer))))

(define-error 'fzf-posframe-test-startup-error "Simulated startup failure")

(ert-deftest fzf-posframe-failed-modern-start-cleans-created-resources ()
  (let* ((buffer-name (generate-new-buffer-name " *fzf posframe startup*"))
         (fzf--hook nil)
         (handler (lambda (&rest _) (ert-fail "Aborted callback was invoked")))
         process)
    (unwind-protect
        (progn
          (should-error
           (fzf-posframe--run-start
            (lambda ()
              (setq fzf--hook handler
                    process (make-pipe-process :name "fzf-posframe-aborted"
                                               :buffer (get-buffer-create buffer-name)
                                               :noquery t))
              (advice-add #'term-handle-exit :after handler)
              (signal 'fzf-posframe-test-startup-error nil))
            nil nil buffer-name)
           :type 'fzf-posframe-test-startup-error)
          (should-not (get-buffer buffer-name))
          (should (processp process))
          (should-not (process-live-p process))
          (should-not (advice-member-p handler #'term-handle-exit))
          (should-not fzf--hook))
      (advice-remove #'term-handle-exit handler)
      (let ((buffer (get-buffer buffer-name)))
        (when buffer
          (kill-buffer buffer))))))

(ert-deftest fzf-posframe-failed-legacy-start-preserves-existing-buffer ()
  (let* ((buffer (generate-new-buffer " *fzf posframe existing*"))
         (fzf/args "-x")
         process)
    (unwind-protect
        (progn
          (should-error
           (fzf-posframe--run-start
            (lambda ()
              (should (equal fzf/args "-x --print-query"))
              (setq process (make-pipe-process :name "fzf-posframe-old"
                                               :buffer buffer :noquery t))
              (signal 'fzf-posframe-test-startup-error nil))
            nil t (buffer-name buffer))
           :type 'fzf-posframe-test-startup-error)
          (should (buffer-live-p buffer))
          (should (processp process))
          (should-not (process-live-p process))
          (should (equal fzf/args "-x")))
      (kill-buffer buffer))))

(ert-deftest fzf-posframe-failed-display-cleans-started-session ()
  (let ((fzf/buffer-name (generate-new-buffer-name " *fzf posframe no child*"))
        (fzf--hook nil)
        (fzf-posframe--session nil)
        process buffer)
    (unwind-protect
        (cl-letf (((symbol-function 'fzf-posframe-workable-p) (lambda () t))
                  ((symbol-function 'fzf-posframe-display) #'ignore))
          (should-error
           (fzf-posframe--start
            (lambda ()
              (setq buffer (get-buffer-create fzf/buffer-name)
                    process (make-pipe-process :name "fzf-posframe-no-display"
                                               :buffer buffer :noquery t))))
           :type 'user-error)
          (should-not (buffer-live-p buffer))
          (should-not (process-live-p process))
          (should-not fzf-posframe--session))
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

(ert-deftest fzf-posframe-scopes-exit-to-its-exact-process ()
  (let ((buffer (generate-new-buffer " *fzf posframe exit*"))
        (fzf-posframe--session nil)
        events)
    (unwind-protect
        (cl-letf (((symbol-function 'posframe-delete-frame)
                   (lambda (buf) (push (eq buf buffer) events))))
          (let* ((process (make-pipe-process :name "fzf-posframe-exit"
                                             :buffer buffer :noquery t))
                 (handler (lambda (name _) (push name events)))
                 (fzf--hook handler)
                 (raw-map term-raw-map))
            (setq fzf-posframe--session buffer)
            (with-current-buffer buffer (use-local-map term-raw-map))
            (advice-add #'term-handle-exit :after handler)
            (fzf-posframe--prepare-terminal
             buffer process (selected-frame) handler nil)
            (with-temp-buffer
              (term-handle-exit (process-name process) "finished"))
            (with-current-buffer buffer
              (should-not (eq term-raw-map raw-map))
              (cl-letf (((symbol-function 'term-send-raw-string)
                         (lambda (keys) (push keys events))))
                (call-interactively (key-binding [escape])))
              (term-handle-exit "unrelated" "finished")
              (should (equal events '("\e")))
              (term-handle-exit (process-name process) "finished"))
            (with-temp-buffer (term-handle-exit "later" "finished"))
            (should (equal (reverse events) '("\e" "fzf-posframe-exit" t)))
            (should-not (buffer-live-p buffer))
            (should-not fzf-posframe--session)
            (should-not fzf--hook)
            (should-not (advice-member-p handler #'term-handle-exit))))
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

(ert-deftest fzf-posframe-exit-cleans-session-when-callback-signals ()
  (let ((buffer (generate-new-buffer " *fzf posframe callback*"))
        (fzf-posframe--session nil)
        (fzf--hook (lambda (&rest _) (error "Callback failed"))))
    (unwind-protect
        (let ((process (make-pipe-process :name "fzf-posframe-callback"
                                          :buffer buffer :noquery t)))
          (setq fzf-posframe--session buffer)
          (fzf-posframe--prepare-terminal
           buffer process (selected-frame) fzf--hook nil)
          (with-current-buffer buffer
            (should-error (term-handle-exit (process-name process) "finished")))
          (should-not (buffer-live-p buffer))
          (should-not fzf-posframe--session))
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

(ert-deftest fzf-posframe-frame-deletion-does-not-delete-it-twice ()
  (let ((buffer (generate-new-buffer " *fzf posframe child-close*"))
        (fzf-posframe--session nil))
    (unwind-protect
        (cl-letf (((symbol-function 'posframe-delete-frame)
                   (lambda (_) (ert-fail "Frame deletion re-entered"))))
          (let ((process (make-pipe-process :name "fzf-posframe-delete"
                                            :buffer buffer :noquery t)))
            (setq fzf-posframe--session buffer)
            (fzf-posframe--prepare-terminal buffer process 'parent nil nil)
            (with-current-buffer buffer (setq fzf-posframe--frame 'child))
            (fzf-posframe--frame-deleted 'unrelated)
            (should (buffer-live-p buffer))
            (fzf-posframe--frame-deleted 'child)
            (should-not (buffer-live-p buffer))
            (should-not fzf-posframe--session)))
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

;;; fzf-posframe-tests.el ends here
