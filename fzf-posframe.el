;;; fzf-posframe.el --- Show fzf window via posframe  -*- lexical-binding: t; -*-

;; Copyright (C) 2020  Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; Version: 0.0.1
;; Keywords: convenience
;; Package-Requires: ((emacs "26.1") (fzf "0.2") (posframe "0.8.5"))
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

;; Enable `fzf-posframe-mode', then run `M-x fzf' to search in a
;; floating child frame.  Set `fzf-posframe-style' to change its position.


;;; Code:

(require 'term)
(require 'fzf)
(require 'posframe)

(defgroup fzf-posframe nil
  "Show fzf window via posframe."
  :group 'convenience
  :link '(url-link :tag "Github" "https://github.com/conao3/fzf-posframe.el"))

(defcustom fzf-posframe-style 'frame-center
  "Choose where to display the fzf child frame."
  :type '(choice (const frame-center)
                 (const window-center)
                 (const point)
                 (const window-bottom-left)
                 (const frame-bottom-left)
                 (const frame-bottom-window-center))
  :group 'fzf-posframe)

(defcustom fzf-posframe-position-handler nil
  "Function to position the fzf child frame, or nil to use its style.
The function receives the posframe position plist and returns a cons
cell (X . Y) in pixels relative to the parent frame."
  :type '(choice (const :tag "Use the configured style" nil) function)
  :group 'fzf-posframe)

(defcustom fzf-posframe-font nil
  "Font for the fzf child frame.
A nil value inherits the selected frame's font."
  :type '(choice (const :tag "Inherit" nil) string)
  :group 'fzf-posframe)

(defcustom fzf-posframe-width nil
  "Width of the fzf child frame in columns, or nil to fit its buffer."
  :type '(choice (const :tag "Fit buffer" nil) integer)
  :group 'fzf-posframe)

(defcustom fzf-posframe-height nil
  "Height of the fzf child frame in lines, or nil to fit its buffer."
  :type '(choice (const :tag "Fit buffer" nil) integer)
  :group 'fzf-posframe)

(defcustom fzf-posframe-min-width 30
  "Minimum width of the fzf child frame in columns.
A nil value uses a minimum of 10 columns."
  :type '(choice (const :tag "Default" nil) integer)
  :group 'fzf-posframe)

(defcustom fzf-posframe-min-height 20
  "Minimum height of the fzf child frame in lines.
A nil value uses a minimum of one line."
  :type '(choice (const :tag "Default" nil) integer)
  :group 'fzf-posframe)

(defcustom fzf-posframe-border-width 1
  "Width of the fzf child frame's border in pixels.
A zero or nil value omits the border."
  :type '(choice (const :tag "No border" nil) integer)
  :group 'fzf-posframe)

(defcustom fzf-posframe-parameters nil
  "Alist of frame parameters that override the defaults for the child frame."
  :type '(alist :key-type symbol :value-type sexp)
  :group 'fzf-posframe)

(defface fzf-posframe
  '((t (:inherit default)))
  "Face used by the fzf-posframe."
  :group 'fzf-posframe)

(defface fzf-posframe-border
  '((t (:background "gray50")))
  "Face used by the fzf-posframe's border."
  :group 'fzf-posframe)

(defvar fzf-posframe-buffer "*fzf*"
  "Name of the terminal buffer used by legacy versions of fzf.")

(defvar fzf-posframe--session nil
  "Terminal buffer for the active fzf child frame.")

(defvar-local fzf-posframe--frame nil
  "Child frame associated with this fzf terminal buffer.")

(defvar-local fzf-posframe--parent nil
  "Parent frame associated with this fzf terminal buffer.")

(defvar fzf-posframe--deleting-frame nil
  "Frame being deleted externally while its fzf terminal is closed.")

(defvar fzf-posframe--starting nil
  "Non-nil while calling the underlying fzf entry point.")

(declare-function fzf--start "fzf" (directory action &optional custom-args))
(declare-function fzf/start "fzf" (&rest args))
(declare-function fzf/after-term-handle-exit "fzf" (process-name msg))
(defvar fzf/maximize)
(defvar fzf/window-height)
(defvar fzf/buffer-name)
(defvar fzf--hook)

(defun fzf-posframe--face-color (face attribute)
  "Return FACE's effective color for ATTRIBUTE, or nil."
  (let ((color (face-attribute face attribute nil 'default)))
    (and (stringp color) color)))

(defun fzf-posframe--position (handler info border)
  "Run HANDLER on INFO, adding BORDER pixels to each child dimension."
  (when (> border 0)
    (setq info (copy-sequence info))
    (dolist (key '(:posframe-width :posframe-height))
      (setq info (plist-put info key (+ (plist-get info key) border)))))
  (let ((position (funcall handler info)))
    (cons (max 0 (car position)) (max 0 (cdr position)))))

(defun fzf-posframe--display (buf poshandler)
  "Show BUF using POSHANDLER and return its child frame."
  (when (fzf-posframe-workable-p)
    (let* ((min-width (or fzf-posframe-min-width 10))
           (min-height (or fzf-posframe-min-height 1))
           ;; Older posframe treats :width and :height as upper bounds.
           (width (when fzf-posframe-width (max fzf-posframe-width min-width)))
           (height (when fzf-posframe-height (max fzf-posframe-height min-height))))
      (posframe-show
       buf
       :font fzf-posframe-font
       :position (point)
       :poshandler
       (lambda (info)
         ;; Recent posframe's fixed-size pixelwise path omits the border
         ;; from the dimensions it supplies to the position handler.
         (fzf-posframe--position
          poshandler info
          (if (and width height
                   (fboundp 'set-frame-size-and-position-pixelwise)
                   (fboundp 'posframe--set-frame-size-and-position))
              (* 2 (or (frame-parameter (plist-get info :posframe)
                                        'internal-border-width)
                       0))
            0)))
       :background-color (fzf-posframe--face-color 'fzf-posframe :background)
       :foreground-color (fzf-posframe--face-color 'fzf-posframe :foreground)
       :height height
       :width width
       :min-height (or height min-height)
       :min-width (or width min-width)
       :internal-border-width fzf-posframe-border-width
       :internal-border-color (fzf-posframe--face-color
                               'fzf-posframe-border :background)
       :lines-truncate t
       :accept-focus t
       :override-parameters fzf-posframe-parameters))))

;;; Keep the named display functions for callers that select a style directly.

(defun fzf-posframe-display-at-window-center (buf)
  "Display BUF at the center of the selected window."
  (fzf-posframe--display buf #'posframe-poshandler-window-center))

(defun fzf-posframe-display-at-frame-center (buf)
  "Display BUF at the center of the selected frame."
  (fzf-posframe--display buf #'posframe-poshandler-frame-center))

(defun fzf-posframe-display-at-window-bottom-left (buf)
  "Display BUF at the bottom left of the selected window."
  (fzf-posframe--display buf #'posframe-poshandler-window-bottom-left-corner))

(defun fzf-posframe--bottom (info)
  "Return the frame-bottom y coordinate using position INFO."
  ;; Negative coordinates are not interpreted as offsets by the pixelwise
  ;; resize-and-move path used by recent posframe and Emacs.
  (- (plist-get info :parent-frame-height)
     (plist-get info :posframe-height)
     (plist-get info :mode-line-height)
     (plist-get info :minibuffer-height)))

(defun fzf-posframe-display-at-frame-bottom-left (buf)
  "Display BUF at the bottom left of the selected frame."
  (fzf-posframe--display buf
                         (lambda (info)
                           (cons 0 (fzf-posframe--bottom info)))))

(defun fzf-posframe-display-at-point (buf)
  "Display BUF next to point in the selected window."
  (fzf-posframe--display buf #'posframe-poshandler-point-bottom-left-corner))

(defun fzf-posframe-display-at-frame-bottom-window-center (buf)
  "Display BUF at the bottom of the frame, centered in the window."
  (fzf-posframe--display
   buf (lambda (info)
         (cons (car (posframe-poshandler-window-center info))
               (fzf-posframe--bottom info)))))

(defun fzf-posframe-display (buf)
  "Display BUF using the custom position handler or selected style."
  (if fzf-posframe-position-handler
      (fzf-posframe--display buf fzf-posframe-position-handler)
    (let ((function (intern-soft (format "fzf-posframe-display-at-%s"
                                         fzf-posframe-style))))
      (funcall (if (and function (fboundp function))
                   function
                 #'fzf-posframe-display-at-point)
               buf))))

(defun fzf-posframe-workable-p ()
  "Return non-nil if the selected frame supports an fzf child frame."
  (and (display-graphic-p) (posframe-workable-p)))

(defun fzf-posframe-window ()
  "Return the window displaying the fzf child frame, or nil."
  (let ((buffer (if (buffer-live-p fzf-posframe--session)
                    fzf-posframe--session
                  (get-buffer fzf-posframe-buffer))))
    (when buffer
      (let ((frame (buffer-local-value 'fzf-posframe--frame buffer)))
        (if (frame-live-p frame)
            (get-buffer-window buffer frame)
          ;; Direct calls to the public display functions do not register
          ;; a session.  Skip ordinary windows showing the same buffer.
          (catch 'window
            (dolist (window (get-buffer-window-list buffer nil t))
              (when (frame-parent (window-frame window))
                (throw 'window window)))))))))

(defun fzf-posframe-cleanup ()
  "Close the active fzf child frame and its terminal."
  (interactive)
  (let ((buffer fzf-posframe--session))
    (if (buffer-live-p buffer)
        (kill-buffer buffer)
      (setq fzf-posframe--session nil))))

(defun fzf-posframe--frame-deleted (frame)
  "Close the fzf terminal when its child or parent FRAME is deleted."
  (when (buffer-live-p fzf-posframe--session)
    (with-current-buffer fzf-posframe--session
      (when (or (eq frame fzf-posframe--frame)
                (eq frame fzf-posframe--parent))
        (let ((fzf-posframe--deleting-frame frame))
          (fzf-posframe-cleanup))))))

(defun fzf-posframe--send-escape ()
  "Send a literal Escape to fzf instead of starting a Meta prefix."
  (interactive)
  (term-send-raw-string "\e"))

(defun fzf-posframe--prepare-terminal (buffer process parent exit-handler legacy)
  "Tie BUFFER, PROCESS and its child frame to PARENT and EXIT-HANDLER.
LEGACY means EXIT-HANDLER only understands successful selections."
  (with-current-buffer buffer
    (let (handler)
      (setq handler
            (lambda (name event)
              (when (and (eq (current-buffer) buffer)
                         (equal name (process-name process)))
                (advice-remove #'term-handle-exit handler)
                (unwind-protect
                    (when (and (functionp exit-handler)
                               (or (not legacy)
                                   (zerop (process-exit-status process))))
                      (funcall exit-handler name event))
                  (when (buffer-live-p buffer)
                    (kill-buffer buffer))))))
      (setq fzf-posframe--parent parent)
      ;; Register cleanup before modifying the terminal or displaying the child.
      (add-hook 'kill-buffer-hook
                (lambda ()
                  (advice-remove #'term-handle-exit handler)
                  (when (and (boundp 'fzf--hook) (eq fzf--hook exit-handler))
                    (setq fzf--hook nil))
                  (when (eq fzf-posframe--session buffer)
                    (setq fzf-posframe--session nil))
                  (unless (and fzf-posframe--deleting-frame
                               (memq fzf-posframe--deleting-frame
                                     (list fzf-posframe--frame parent)))
                    (let* ((child fzf-posframe--frame)
                           (return-focus (eq (selected-frame) child))
                           (frame (if (frame-live-p child) child parent)))
                      ;; Posframe searches on the selected terminal.
                      (if (frame-live-p frame)
                          (with-selected-frame frame
                            (posframe-delete-frame buffer))
                        (posframe-delete-frame buffer))
                      (when (and return-focus (frame-live-p parent))
                        (select-frame-set-input-focus parent)))))
                nil t)
      ;; Upstream uses global advice. Scope it to this terminal's exit.
      (when (functionp exit-handler)
        (advice-remove #'term-handle-exit exit-handler))
      (advice-add #'term-handle-exit :after handler)
      (set-process-query-on-exit-flag process nil)
      (when (term-in-char-mode)
        (setq-local term-raw-map (copy-keymap term-raw-map))
        (define-key term-raw-map [escape] #'fzf-posframe--send-escape)
        (use-local-map term-raw-map)))))

(defun fzf-posframe--run-start (start args legacy buffer-name)
  "Invoke START with ARGS, restoring the layout even on failure.
LEGACY identifies old fzf releases that require linum and a separate
query line.  On failure clean up only resources created by this call
for BUFFER-NAME."
  (when legacy
    ;; Legacy fzf calls linum-mode directly, even on newer Emacs releases.
    (let ((inhibit-message t))
      (require 'linum nil t)))
  (let ((fzf/args (if legacy
                      ;; Recent fzf can print the selected file on the prompt
                      ;; line. Keep it separate for the legacy result parser.
                      (concat fzf/args " --print-query")
                    fzf/args))
        (original-buffer (get-buffer buffer-name))
        (original-hook (bound-and-true-p fzf--hook))
        (legacy-advice (and legacy (advice-member-p #'fzf/after-term-handle-exit
                                                   #'term-handle-exit)))
        started)
    (let ((original-process (and original-buffer
                                 (get-buffer-process original-buffer)))
          (fzf-posframe--starting t))
      (unwind-protect
          (prog1 (save-window-excursion (apply start args))
            (setq started t))
        (unless started
          (if legacy
              (unless legacy-advice
                (advice-remove #'term-handle-exit #'fzf/after-term-handle-exit))
            (when (and (boundp 'fzf--hook) (not (eq fzf--hook original-hook)))
              (when (functionp fzf--hook)
                (advice-remove #'term-handle-exit fzf--hook))
              (setq fzf--hook original-hook)))
          (let* ((buffer (get-buffer buffer-name))
                 (process (and buffer (get-buffer-process buffer))))
            (when (and process (not (eq process original-process)))
              (set-process-sentinel process #'ignore)
              (delete-process process))
            (when (and buffer (not (eq buffer original-buffer)))
              (kill-buffer buffer))))))))

(defun fzf-posframe--start (start &rest args)
  "Run fzf with START and ARGS, then show its terminal in a child frame."
  (if (or fzf-posframe--starting (not (fzf-posframe-workable-p)))
      (apply start args)
    (fzf-posframe-cleanup)
    (let* ((parent (selected-frame))
           (legacy (not (boundp 'fzf/buffer-name)))
           (buffer-name (if legacy fzf-posframe-buffer fzf/buffer-name))
           (previous-buffer (get-buffer buffer-name))
           (previous-process (and previous-buffer
                                  (get-buffer-process previous-buffer)))
           ;; Newer fzf can start without splitting. Old fzf always splits,
           ;; so give it a small temporary window and restore the layout.
           (fzf/maximize t)
           (fzf/window-height (if legacy (max window-min-height 2)
                                fzf/window-height))
           (result (fzf-posframe--run-start start args legacy buffer-name))
           (buffer (get-buffer buffer-name))
           (process (and buffer (get-buffer-process buffer))))
      (when (and process (not (eq process previous-process)))
        (setq fzf-posframe--session buffer)
        (let (shown)
          (unwind-protect
              (progn
                (fzf-posframe--prepare-terminal
                 buffer process parent
                 (if legacy #'fzf/after-term-handle-exit
                   (bound-and-true-p fzf--hook))
                 legacy)
                (let ((frame (fzf-posframe-display buffer)))
                  (unless (frame-live-p frame)
                    (user-error "Could not display the fzf child frame"))
                  (with-current-buffer buffer
                    (setq fzf-posframe--frame frame))
                  (select-frame-set-input-focus frame)
                  (setq shown t)))
            (unless shown
              (when (buffer-live-p buffer)
                (kill-buffer buffer))
              (when (eq fzf-posframe--session buffer)
                (setq fzf-posframe--session nil))))))
      result)))

(defvar fzf-posframe-advice-alist
  '((fzf--start . fzf-posframe--start)
    (fzf/start . fzf-posframe--start))
  "Advice used for the supported fzf entry points.")

(defun fzf-posframe--setup ()
  "Install advice for the available fzf entry points."
  (pcase-dolist (`(,symbol . ,function) fzf-posframe-advice-alist)
    (when (fboundp symbol)
      (advice-add symbol :around function)))
  (add-hook 'delete-frame-functions #'fzf-posframe--frame-deleted))

(defun fzf-posframe--teardown ()
  "Remove fzf advice and close the active child frame."
  (pcase-dolist (`(,symbol . ,function) fzf-posframe-advice-alist)
    (advice-remove symbol function))
  (remove-hook 'delete-frame-functions #'fzf-posframe--frame-deleted)
  (fzf-posframe-cleanup))

;;;###autoload
(define-minor-mode fzf-posframe-mode
  "Display fzf sessions in a floating child frame."
  :global t
  :lighter " fzf-pf"
  (if fzf-posframe-mode
      (fzf-posframe--setup)
    (fzf-posframe--teardown)))

(provide 'fzf-posframe)

;;; fzf-posframe.el ends here
