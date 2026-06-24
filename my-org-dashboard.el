;;; my-org-dashboard.el --- Minibuffer-less fullscreen Org dashboard -*- lexical-binding: t; coding: utf-8; -*-

;; Version: 0.3.0
;; Package-Requires: ((emacs "27.1") (org "9.3"))
;; Keywords: calendar, convenience, frames, org

;;; Commentary:

;; GUI Emacs に専用の全画面 Frame を作り、上下に次を表示します。
;;
;;   上段: 大きな日時と、毎秒更新される時計
;;   下段: 当日1日分の Org Agenda
;;
;; Dashboard Frame 自体はミニバッファ／echo area を持ちません。
;; `M-x' などで入力が必要になった場合だけ、起動元の通常 Frame にある
;; ミニバッファを代理利用します。
;;
;; Agenda は Dashboard 専用バッファに生成し、mode line・header line・
;; tab line も表示しません。上段または下段で `q' を押すと専用 Frame
;; ごと閉じます。
;;
;; 設定例:
;;
;;   (add-to-list 'load-path "~/.emacs.d/lisp/")
;;   (require 'my-org-dashboard)
;;   (global-set-key (kbd "C-c d") #'my-org-dashboard-open)
;;
;;   (setq org-agenda-files '("~/org/agenda.org" "~/org/tasks.org"))
;;
;; 起動:
;;
;;   M-x my-org-dashboard-open
;;
;; 読み込まれている版とファイルの確認:
;;
;;   M-x my-org-dashboard-show-version
;;
;; 診断:
;;
;;   M-x my-org-dashboard-diagnose

;;; Code:

(require 'org)
(require 'org-agenda)
(require 'timer)
(require 'subr-x)

(defconst my-org-dashboard-version "0.3.0"
  "Version of `my-org-dashboard'.")

(defgroup my-org-dashboard nil
  "Minibuffer-less fullscreen clock and Org Agenda dashboard."
  :group 'org-agenda
  :prefix "my-org-dashboard-")

(defcustom my-org-dashboard-frame-parameters
  '((name . "Org Dashboard")
    (title . "Org Dashboard")
    (fullscreen . fullboth)
    (undecorated . t)
    (menu-bar-lines . 0)
    (tool-bar-lines . 0)
    (tab-bar-lines . 0)
    (vertical-scroll-bars . nil)
    (horizontal-scroll-bars . nil)
    (left-fringe . 0)
    (right-fringe . 0)
    (internal-border-width . 0)
    (border-width . 0)
    (right-divider-width . 0)
    (bottom-divider-width . 1)
    (no-other-frame . t))
  "専用 Dashboard Frame に渡す Frame parameter の alist。

`minibuffer'、`visibility'、`my-org-dashboard' は実行時に上書きする。"
  :type '(repeat (cons (symbol :tag "Parameter")
                       (sexp :tag "Value")))
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-top-height-ratio 0.35
  "Dashboard 全体に対する上段の高さの割合。"
  :type 'number
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-minimum-pane-height 8
  "上段・下段それぞれに確保する最小行数。"
  :type 'integer
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-date-format "%Y年%m月%d日"
  "上段に表示する日付の `format-time-string' 形式。"
  :type 'string
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-weekday-names
  '("日曜日" "月曜日" "火曜日" "水曜日" "木曜日" "金曜日" "土曜日")
  "日曜日から始まる曜日名のリスト。nil なら曜日を表示しない。"
  :type '(choice (const :tag "表示しない" nil)
                 (repeat :tag "曜日名" string))
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-time-format "%H:%M:%S"
  "上段に表示する時計の `format-time-string' 形式。"
  :type 'string
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-clock-update-interval 1
  "時計を更新する間隔（秒）。"
  :type 'number
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-agenda-update-interval 10
  "Agenda を自動更新する間隔（秒）。nil なら定期更新しない。"
  :type '(choice (const :tag "定期更新しない" nil)
                 number)
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-agenda-header "今日の予定"
  "標準の当日 Agenda の上部に表示する見出し。

nil なら Org 標準の見出しを使用する。"
  :type '(choice (const :tag "Org標準" nil)
                 string)
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-agenda-command-key nil
  "下段に使う `org-agenda-custom-commands' のキー。

nil なら当日1日分の標準 Agenda を表示する。文字列なら、そのキーに対応する
カスタム Agenda コマンドを実行する。"
  :type '(choice (const :tag "当日1日分の標準Agenda" nil)
                 string)
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-agenda-buffer-name
  "*Org Dashboard Agenda*"
  "Dashboard 専用 Agenda バッファ名のベース。"
  :type 'string
  :group 'my-org-dashboard)

(defcustom my-org-dashboard-help-text
  nil
  "時計領域に表示する操作案内。nil なら表示しない。"
  :type '(choice (const :tag "表示しない" nil)
                 string)
  :group 'my-org-dashboard)

(defface my-org-dashboard-date-face
  '((t (:height 1.65 :weight semi-bold)))
  "日付表示に使う face。"
  :group 'my-org-dashboard)

(defface my-org-dashboard-clock-face
  '((t (:height 6.2 :weight bold)))
  "時計表示に使う face。"
  :group 'my-org-dashboard)

(defface my-org-dashboard-help-face
  '((t (:height 0.7 :inherit shadow)))
  "操作案内に使う face。"
  :group 'my-org-dashboard)

(defconst my-org-dashboard--clock-buffer-base-name
  "*Org Dashboard Clock*")

(defvar my-org-dashboard--frame nil)
(defvar my-org-dashboard--origin-frame nil)
(defvar my-org-dashboard--clock-buffer nil)
(defvar my-org-dashboard--agenda-buffer nil)
(defvar my-org-dashboard--agenda-buffer-name nil)
(defvar my-org-dashboard--clock-window nil)
(defvar my-org-dashboard--agenda-window nil)
(defvar my-org-dashboard--clock-timer nil)
(defvar my-org-dashboard--agenda-timer nil)
(defvar my-org-dashboard--layout-timer nil)
(defvar my-org-dashboard--last-date-key nil)
(defvar my-org-dashboard--deleting-frame nil)

;; Version 0.1 系を再起動なしで読み替えるために残す。
(defvar my-org-dashboard--saved-window-configuration nil)

(defvar-local my-org-dashboard--owned-agenda-buffer nil)

(defvar my-org-dashboard-clock-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "q") #'my-org-dashboard-close)
    (define-key map (kbd "g") #'my-org-dashboard-refresh)
    (define-key map (kbd "TAB") #'my-org-dashboard-focus-agenda)
    (define-key map (kbd "<tab>") #'my-org-dashboard-focus-agenda)
    (define-key map (kbd "RET") #'my-org-dashboard-focus-agenda)
    (define-key map (kbd "o") #'my-org-dashboard-focus-agenda)
    map)
  "Keymap for `my-org-dashboard-clock-mode'.")

(define-derived-mode my-org-dashboard-clock-mode special-mode
  "Org-Dashboard-Clock"
  "Major mode for the clock pane of the Org dashboard."
  (setq-local cursor-type nil)
  (setq-local truncate-lines t)
  (setq-local display-line-numbers nil)
  (setq-local header-line-format nil)
  (setq-local tab-line-format nil)
  (setq-local mode-line-format nil))

(defvar my-org-dashboard-agenda-minor-mode-map
  (let ((map (make-sparse-keymap)))
    ;; Agenda 本来の q の代わりに Dashboard Frame 全体を閉じる。
    (define-key map (kbd "q") #'my-org-dashboard-close)
    (define-key map (kbd "g") #'my-org-dashboard-refresh)
    (define-key map (kbd "<backtab>") #'my-org-dashboard-focus-clock)
    map)
  "Keymap active in the Dashboard Agenda buffer.")

(define-minor-mode my-org-dashboard-agenda-minor-mode
  "Minor mode used while an Org Agenda buffer belongs to the Dashboard."
  :init-value nil
  :lighter nil
  :keymap my-org-dashboard-agenda-minor-mode-map)

(defun my-org-dashboard--dashboard-frame-p (frame)
  "Return non-nil when FRAME is this package's dedicated frame."
  (and (frame-live-p frame)
       (frame-parameter frame 'my-org-dashboard)))

(defun my-org-dashboard--active-p ()
  "Return non-nil when the dedicated Dashboard Frame is active."
  (and (my-org-dashboard--dashboard-frame-p my-org-dashboard--frame)
       (buffer-live-p my-org-dashboard--clock-buffer)
       (window-live-p my-org-dashboard--clock-window)
       (eq (window-frame my-org-dashboard--clock-window)
           my-org-dashboard--frame)
       (eq (window-buffer my-org-dashboard--clock-window)
           my-org-dashboard--clock-buffer)))

(defun my-org-dashboard--frame-owns-minibuffer-p (frame)
  "Return non-nil when FRAME owns its minibuffer/echo-area window."
  (when (frame-live-p frame)
    (let ((window (minibuffer-window frame)))
      (and (window-live-p window)
           (eq (window-frame window) frame)))))

(defun my-org-dashboard--verify-minibufferless-frame
    (frame surrogate-minibuffer)
  "Verify that FRAME borrows SURROGATE-MINIBUFFER."
  (unless (frame-live-p frame)
    (error "Dashboard Frameの作成に失敗しました"))
  (when (my-org-dashboard--frame-owns-minibuffer-p frame)
    (error "Dashboard Frameにローカルのミニバッファ領域が作成されました"))
  (let ((actual (minibuffer-window frame)))
    (unless (and (window-live-p actual)
                 (eq actual surrogate-minibuffer))
      (error "Dashboard Frameが起動元のミニバッファを使用していません"))))

(defun my-org-dashboard--cancel-timer (timer)
  "Cancel TIMER when it is live."
  (when (timerp timer)
    (cancel-timer timer)))

(defun my-org-dashboard--stop-timers ()
  "Stop all Dashboard timers."
  (my-org-dashboard--cancel-timer my-org-dashboard--clock-timer)
  (my-org-dashboard--cancel-timer my-org-dashboard--agenda-timer)
  (my-org-dashboard--cancel-timer my-org-dashboard--layout-timer)
  (setq my-org-dashboard--clock-timer nil
        my-org-dashboard--agenda-timer nil
        my-org-dashboard--layout-timer nil))

(defun my-org-dashboard--alist-put (key value alist)
  "Return ALIST with KEY set to VALUE."
  (cons (cons key value) (assq-delete-all key alist)))

(defun my-org-dashboard--make-frame-parameters (minibuffer-window)
  "Build Frame parameters using MINIBUFFER-WINDOW as surrogate."
  (let ((parameters (copy-tree my-org-dashboard-frame-parameters)))
    ;; Package のライフサイクルに必須なので、ユーザー値より優先する。
    (setq parameters
          (my-org-dashboard--alist-put
           'minibuffer minibuffer-window parameters))
    (setq parameters
          (my-org-dashboard--alist-put 'visibility nil parameters))
    (setq parameters
          (my-org-dashboard--alist-put 'my-org-dashboard t parameters))
    parameters))

(defun my-org-dashboard--weekday-string (&optional time)
  "Return the configured weekday name for TIME."
  (when my-org-dashboard-weekday-names
    (let ((weekday (nth 6 (decode-time time))))
      (or (nth weekday my-org-dashboard-weekday-names) ""))))

(defun my-org-dashboard--date-string (&optional time)
  "Return the Dashboard date string for TIME."
  (let ((date (format-time-string my-org-dashboard-date-format time))
        (weekday (my-org-dashboard--weekday-string time)))
    (if (and weekday (not (string-empty-p weekday)))
        (concat date " " weekday)
      date)))

(defun my-org-dashboard--face-columns (window face)
  "Return an estimated number of FACE-sized columns in WINDOW."
  (if (fboundp 'window-max-chars-per-line)
      (condition-case nil
          (window-max-chars-per-line window face)
        (error (window-body-width window)))
    (window-body-width window)))

(defun my-org-dashboard--face-string-width (text face)
  "Return the displayed width of TEXT using FACE."
  (if (and (display-graphic-p)
           (fboundp 'string-pixel-width))
      (condition-case nil
          (string-pixel-width (propertize text 'face face))
        (error (string-width text)))
    (string-width text)))

(defun my-org-dashboard--center-padding (text face window)
  "Return left padding count needed to center TEXT in WINDOW."
  (if (and (display-graphic-p)
           (fboundp 'string-pixel-width))
      (condition-case nil
          (with-selected-window window
            (let* ((available (window-body-width window t))
                   (text-width
                    (my-org-dashboard--face-string-width text face))
                   (space-width
                    (max 1 (my-org-dashboard--face-string-width " " face))))
              (max 0 (floor (/ (- available text-width)
                               2 space-width)))))
        (error
         (let ((columns
                (max 1 (my-org-dashboard--face-columns window face))))
           (max 0 (/ (- columns (string-width text)) 2)))))
    (let ((columns
           (max 1 (my-org-dashboard--face-columns window face))))
      (max 0 (/ (- columns (string-width text)) 2)))))

(defun my-org-dashboard--center-prefix (text face window)
  "Return a display prefix that centers TEXT in WINDOW."
  (if (and (display-graphic-p)
           (fboundp 'string-pixel-width))
      (condition-case nil
          (with-selected-window window
            (let* ((available (window-body-width window t))
                   (text-width
                    (my-org-dashboard--face-string-width text face)))
              (when (< text-width available)
                (propertize
                 " "
                 'face face
                 'display
                 `(space :align-to
                         (- center (,(floor (/ text-width 2.0)))))))))
        (error
         (make-string
          (my-org-dashboard--center-padding text face window) ?\s)))
    (make-string
     (my-org-dashboard--center-padding text face window) ?\s)))

(defun my-org-dashboard--insert-centered (text face window)
  "Insert TEXT centered in WINDOW using FACE."
  (let ((prefix
         (my-org-dashboard--center-prefix text face window)))
    (when prefix
      (insert prefix))
    (insert (propertize text 'face face))
    (insert "\n")))

(defun my-org-dashboard--vertical-padding (window)
  "Return a reasonable number of blank lines above the content in WINDOW."
  (let* ((height (window-body-height window))
         ;; help + clock 4.2 + date 1.65 + blank lines の概算。
         (estimated-content-height (if my-org-dashboard-help-text 9 7))
         (remaining (- height estimated-content-height)))
    (max 0 (floor (/ remaining 2.0)))))

(defun my-org-dashboard--render-clock ()
  "Redraw the date and clock pane."
  (when (and (buffer-live-p my-org-dashboard--clock-buffer)
             (window-live-p my-org-dashboard--clock-window))
    (let ((window my-org-dashboard--clock-window)
          (now (current-time)))
      (with-current-buffer my-org-dashboard--clock-buffer
        (let ((inhibit-read-only t)
              (inhibit-modification-hooks t))
          (with-silent-modifications
            (erase-buffer)
            (insert
             (make-string
              (my-org-dashboard--vertical-padding window) ?\n))
            (when my-org-dashboard-help-text
              (my-org-dashboard--insert-centered
               my-org-dashboard-help-text
               'my-org-dashboard-help-face window)
              (insert "\n"))
            (my-org-dashboard--insert-centered
             (format-time-string my-org-dashboard-time-format now)
             'my-org-dashboard-clock-face window)
            (insert "\n")
            (my-org-dashboard--insert-centered
             (my-org-dashboard--date-string now)
             'my-org-dashboard-date-face window)
            (goto-char (point-min))
            (set-buffer-modified-p nil))))
      (force-window-update my-org-dashboard--clock-buffer))))

(defun my-org-dashboard--configure-window (window)
  "Remove window-local chrome from WINDOW."
  (when (window-live-p window)
    ;; `none' は Buffer の値を変更せず、この Window だけ非表示にする。
    (set-window-parameter window 'mode-line-format 'none)
    (set-window-parameter window 'header-line-format 'none)
    (set-window-parameter window 'tab-line-format 'none)
    (set-window-margins window 0 0)))

(defun my-org-dashboard--agenda-context (function)
  "Call FUNCTION with settings for the Dashboard Agenda."
  (let ((org-agenda-window-setup 'current-window)
        (org-agenda-sticky nil)
        (org-agenda-buffer-name my-org-dashboard--agenda-buffer-name)
        (org-agenda-span 1)
        (org-agenda-start-day nil)
        (org-agenda-start-on-weekday nil)
        (org-agenda-show-all-dates t)
        (org-agenda-overriding-header
         (unless my-org-dashboard-agenda-command-key
           my-org-dashboard-agenda-header)))
    (funcall function)))

(defun my-org-dashboard--install-agenda-local-state (buffer window)
  "Install Dashboard behavior in Agenda BUFFER displayed by WINDOW."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (unless (derived-mode-p 'org-agenda-mode)
        (user-error "Org Agendaバッファの生成に失敗しました"))
      (setq-local my-org-dashboard--owned-agenda-buffer t)
      (my-org-dashboard-agenda-minor-mode 1)
      ;; 専用 Buffer なので Buffer 側でも chrome を消す。
      ;; `org-agenda-redo' 後にもこの関数を再実行する。
      (setq-local mode-line-format nil)
      (setq-local header-line-format nil)
      (setq-local tab-line-format nil)
      (setq-local display-line-numbers nil)
      (force-mode-line-update t)))
  (my-org-dashboard--configure-window window))

(defun my-org-dashboard--build-agenda ()
  "Build the Dashboard Agenda in the selected window."
  (unless my-org-dashboard--agenda-buffer-name
    (user-error "Dashboard Agendaバッファ名が未初期化です"))
  (let ((target-window (selected-window)))
    (my-org-dashboard--agenda-context
     (lambda ()
       (if my-org-dashboard-agenda-command-key
           (org-agenda nil my-org-dashboard-agenda-command-key)
         (org-agenda-list nil nil 1))))
    (let ((agenda-buffer (current-buffer)))
      (unless (window-live-p target-window)
        (user-error "Dashboard Agenda用Windowが失われました"))
      ;; Custom command 側の display 設定にかかわらず専用 Window へ戻す。
      (set-window-buffer target-window agenda-buffer)
      (select-window target-window)
      (setq my-org-dashboard--agenda-buffer agenda-buffer
            my-org-dashboard--agenda-window target-window)
      (my-org-dashboard--install-agenda-local-state
       agenda-buffer target-window)
      agenda-buffer)))

(defun my-org-dashboard--agenda-window ()
  "Return the live lower Dashboard window, or nil."
  (cond
   ((and (window-live-p my-org-dashboard--agenda-window)
         (eq (window-frame my-org-dashboard--agenda-window)
             my-org-dashboard--frame))
    my-org-dashboard--agenda-window)
   ((my-org-dashboard--dashboard-frame-p my-org-dashboard--frame)
    (let ((windows (window-list my-org-dashboard--frame nil)))
      (car (delq my-org-dashboard--clock-window windows))))))

(defun my-org-dashboard--top-lines-for-total (total)
  "Calculate upper pane height from TOTAL available lines."
  (let* ((minimum
          (max window-min-height
               my-org-dashboard-minimum-pane-height))
         (desired
          (round (* total my-org-dashboard-top-height-ratio)))
         (maximum (- total minimum)))
    (when (< total (* 2 minimum))
      (user-error
       "Dashboard Frameが小さすぎます。少なくとも%d行程度必要です"
       (* 2 minimum)))
    (max minimum (min desired maximum))))

(defun my-org-dashboard--setup-layout ()
  "Create the two-window Dashboard layout in the selected Frame."
  (delete-other-windows)
  (let* ((root-window (selected-window))
         (total-lines (window-total-height root-window))
         (top-lines
          (my-org-dashboard--top-lines-for-total total-lines))
         (clock-buffer
          (generate-new-buffer
           my-org-dashboard--clock-buffer-base-name)))
    (set-window-dedicated-p root-window nil)
    (setq my-org-dashboard--clock-buffer clock-buffer)
    (with-current-buffer clock-buffer
      (my-org-dashboard-clock-mode))
    (set-window-buffer root-window clock-buffer)
    (setq my-org-dashboard--clock-window root-window)
    (my-org-dashboard--configure-window root-window)
    (let ((agenda-window
           (split-window root-window top-lines 'below)))
      (set-window-dedicated-p root-window t)
      (setq my-org-dashboard--agenda-window agenda-window)
      (my-org-dashboard--configure-window agenda-window)
      (select-window agenda-window)
      (my-org-dashboard--build-agenda))))

(defun my-org-dashboard--rebalance-layout ()
  "Restore the configured upper/lower ratio after Frame size changes."
  (setq my-org-dashboard--layout-timer nil)
  (when (and (my-org-dashboard--active-p)
             (not (eq my-org-dashboard--deleting-frame
                      my-org-dashboard--frame)))
    (let ((agenda-window (my-org-dashboard--agenda-window)))
      (when (window-live-p agenda-window)
        (condition-case nil
            (let* ((total
                    (window-total-height
                     (frame-root-window
                      my-org-dashboard--frame)))
                   (desired
                    (my-org-dashboard--top-lines-for-total total))
                   (current
                    (window-total-height
                     my-org-dashboard--clock-window))
                   (delta (- desired current)))
              (unless (zerop delta)
                (window-resize
                 my-org-dashboard--clock-window delta))
              (my-org-dashboard--render-clock))
          (error nil))))))

(defun my-org-dashboard--schedule-layout ()
  "Schedule a layout rebalance after the current display change."
  (when (my-org-dashboard--active-p)
    (my-org-dashboard--cancel-timer
     my-org-dashboard--layout-timer)
    (setq my-org-dashboard--layout-timer
          (run-at-time
           0 nil #'my-org-dashboard--rebalance-layout))))

(defun my-org-dashboard--window-size-changed (frame)
  "Handle a size change of FRAME."
  (when (and (eq frame my-org-dashboard--frame)
             (not (eq frame my-org-dashboard--deleting-frame)))
    (my-org-dashboard--schedule-layout)))

(defun my-org-dashboard--start-timers ()
  "Start the clock and Agenda timers."
  (my-org-dashboard--stop-timers)
  (when (and (numberp my-org-dashboard-clock-update-interval)
             (> my-org-dashboard-clock-update-interval 0))
    (setq my-org-dashboard--clock-timer
          (run-at-time
           0 my-org-dashboard-clock-update-interval
           #'my-org-dashboard--clock-tick)))
  (when (and (numberp my-org-dashboard-agenda-update-interval)
             (> my-org-dashboard-agenda-update-interval 0))
    (setq my-org-dashboard--agenda-timer
          (run-at-time
           my-org-dashboard-agenda-update-interval
           my-org-dashboard-agenda-update-interval
           #'my-org-dashboard--agenda-tick))))

(defun my-org-dashboard--clock-tick ()
  "Timer callback that updates the clock and notices date changes."
  (if (not (my-org-dashboard--active-p))
      (my-org-dashboard--stop-timers)
    (condition-case err
        (let ((date-key (format-time-string "%Y-%m-%d")))
          (my-org-dashboard--render-clock)
          (unless (equal date-key
                         my-org-dashboard--last-date-key)
            ;; Minibuffer使用中なら次の tick で再試行する。
            (unless (active-minibuffer-window)
              (setq my-org-dashboard--last-date-key date-key)
              (my-org-dashboard-refresh-agenda t t))))
      (error
       (message
        "Org dashboard clock update failed: %s"
        (error-message-string err))))))

(defun my-org-dashboard--agenda-tick ()
  "Timer callback that refreshes the Agenda quietly."
  (when (and (my-org-dashboard--active-p)
             (not (active-minibuffer-window)))
    (condition-case err
        (my-org-dashboard-refresh-agenda t)
      (error
       (message
        "Org dashboard Agenda update failed: %s"
        (error-message-string err))))))

(defun my-org-dashboard--disable-agenda-state ()
  "Disable Dashboard minor mode in the current Agenda buffer."
  (when (buffer-live-p my-org-dashboard--agenda-buffer)
    (with-current-buffer my-org-dashboard--agenda-buffer
      (when my-org-dashboard-agenda-minor-mode
        (my-org-dashboard-agenda-minor-mode -1)))))

(defun my-org-dashboard--kill-owned-buffers
    (clock-buffer agenda-buffer agenda-buffer-name)
  "Kill owned CLOCK-BUFFER and AGENDA-BUFFER safely.

AGENDA-BUFFER-NAME identifies the unique Agenda buffer."
  (when (buffer-live-p clock-buffer)
    (with-current-buffer clock-buffer
      (set-buffer-modified-p nil))
    (kill-buffer clock-buffer))
  (when (buffer-live-p agenda-buffer)
    (when (or
           (equal (buffer-name agenda-buffer)
                  agenda-buffer-name)
           (buffer-local-value
            'my-org-dashboard--owned-agenda-buffer
            agenda-buffer))
      (with-current-buffer agenda-buffer
        (set-buffer-modified-p nil))
      (kill-buffer agenda-buffer))))

(defun my-org-dashboard--finalize-deletion (frame)
  "Clear Dashboard state after FRAME has been deleted."
  (when (or (eq frame my-org-dashboard--frame)
            (eq frame my-org-dashboard--deleting-frame))
    (let ((clock-buffer my-org-dashboard--clock-buffer)
          (agenda-buffer my-org-dashboard--agenda-buffer)
          (agenda-buffer-name
           my-org-dashboard--agenda-buffer-name))
      (my-org-dashboard--stop-timers)
      (my-org-dashboard--disable-agenda-state)
      (setq my-org-dashboard--frame nil
            my-org-dashboard--origin-frame nil
            my-org-dashboard--clock-buffer nil
            my-org-dashboard--agenda-buffer nil
            my-org-dashboard--agenda-buffer-name nil
            my-org-dashboard--clock-window nil
            my-org-dashboard--agenda-window nil
            my-org-dashboard--last-date-key nil
            my-org-dashboard--deleting-frame nil
            my-org-dashboard--saved-window-configuration nil)
      (my-org-dashboard--kill-owned-buffers
       clock-buffer agenda-buffer agenda-buffer-name))))

(defun my-org-dashboard--before-delete-frame (frame)
  "Stop Dashboard activity before FRAME is deleted."
  (when (eq frame my-org-dashboard--frame)
    (setq my-org-dashboard--deleting-frame frame)
    (my-org-dashboard--stop-timers)
    (my-org-dashboard--disable-agenda-state)))

(defun my-org-dashboard--after-delete-frame (frame)
  "Clean Dashboard state after FRAME is deleted."
  (when (eq frame my-org-dashboard--deleting-frame)
    (my-org-dashboard--finalize-deletion frame)))

(defun my-org-dashboard--close-legacy-dashboard (&optional quiet)
  "Safely close an active version 0.1 dashboard.

QUIET suppresses the completion message."
  (let ((configuration
         my-org-dashboard--saved-window-configuration)
        (clock-buffer my-org-dashboard--clock-buffer)
        (clock-window my-org-dashboard--clock-window)
        (agenda-buffer my-org-dashboard--agenda-buffer))
    (my-org-dashboard--stop-timers)
    (when (window-live-p clock-window)
      (set-window-dedicated-p clock-window nil))
    (when (buffer-live-p agenda-buffer)
      (with-current-buffer agenda-buffer
        (when my-org-dashboard-agenda-minor-mode
          (my-org-dashboard-agenda-minor-mode -1))))
    (setq my-org-dashboard--frame nil
          my-org-dashboard--origin-frame nil
          my-org-dashboard--saved-window-configuration nil
          my-org-dashboard--clock-buffer nil
          my-org-dashboard--agenda-buffer nil
          my-org-dashboard--agenda-buffer-name nil
          my-org-dashboard--clock-window nil
          my-org-dashboard--agenda-window nil
          my-org-dashboard--last-date-key nil
          my-org-dashboard--deleting-frame nil)
    (when (window-configuration-p configuration)
      (ignore-errors
        (set-window-configuration configuration)))
    (when (buffer-live-p clock-buffer)
      (with-current-buffer clock-buffer
        (set-buffer-modified-p nil))
      (kill-buffer clock-buffer))
    (unless quiet
      (message "旧Org dashboardを閉じました"))))

(defun my-org-dashboard--discard-stale-state ()
  "Discard stale state without deleting an unrelated normal Frame."
  (cond
   ((and (frame-live-p my-org-dashboard--frame)
         (not
          (my-org-dashboard--dashboard-frame-p
           my-org-dashboard--frame)))
    (my-org-dashboard--close-legacy-dashboard t))
   ((my-org-dashboard--dashboard-frame-p
     my-org-dashboard--frame)
    (delete-frame my-org-dashboard--frame t))
   (t
    (my-org-dashboard--finalize-deletion
     my-org-dashboard--frame))))

;;;###autoload
(defun my-org-dashboard-open ()
  "Create or focus the dedicated fullscreen Org Dashboard Frame."
  (interactive)
  (unless (display-graphic-p (selected-frame))
    (user-error "このダッシュボードはGUI Emacs用です"))
  (if (my-org-dashboard--active-p)
      (progn
        (make-frame-visible my-org-dashboard--frame)
        (raise-frame my-org-dashboard--frame)
        (select-frame-set-input-focus
         my-org-dashboard--frame)
        (my-org-dashboard-refresh))
    (when (or my-org-dashboard--frame
              my-org-dashboard--clock-timer
              my-org-dashboard--agenda-timer
              my-org-dashboard--layout-timer
              my-org-dashboard--clock-buffer
              my-org-dashboard--agenda-buffer)
      (my-org-dashboard--discard-stale-state))
    (let* ((origin-frame (selected-frame))
           (surrogate-minibuffer
            (minibuffer-window origin-frame))
           (parameters
            (my-org-dashboard--make-frame-parameters
             surrogate-minibuffer))
           (fullscreen
            (cdr (assq 'fullscreen parameters)))
           dashboard-frame)
      (unless (and (window-live-p surrogate-minibuffer)
                   (eq (window-frame surrogate-minibuffer)
                       origin-frame))
        (user-error
         "起動元Frameに代理利用できるミニバッファWindowがありません"))
      (setq my-org-dashboard--origin-frame origin-frame
            my-org-dashboard--agenda-buffer-name
            (generate-new-buffer-name
             my-org-dashboard-agenda-buffer-name)
            my-org-dashboard--last-date-key
            (format-time-string "%Y-%m-%d"))
      (condition-case err
          (progn
            (setq dashboard-frame (make-frame parameters)
                  my-org-dashboard--frame dashboard-frame)
            (my-org-dashboard--verify-minibufferless-frame
             dashboard-frame surrogate-minibuffer)
            (with-selected-frame dashboard-frame
              (my-org-dashboard--setup-layout)
              (my-org-dashboard--render-clock))
            ;; Window manager によっては可視化後の再指定が必要。
            (make-frame-visible dashboard-frame)
            (when fullscreen
              (set-frame-parameter
               dashboard-frame 'fullscreen fullscreen))
            (raise-frame dashboard-frame)
            (select-frame-set-input-focus dashboard-frame)
            (my-org-dashboard--start-timers)
            (my-org-dashboard--schedule-layout)
            (message
             "Org dashboard %sを開きました"
             my-org-dashboard-version))
        (error
         (if (frame-live-p dashboard-frame)
             (ignore-errors
               (delete-frame dashboard-frame t))
           (my-org-dashboard--finalize-deletion
            dashboard-frame))
         (signal (car err) (cdr err)))))))

;;;###autoload
(defun my-org-dashboard-close (&optional quiet)
  "Delete the dedicated Dashboard Frame.

QUIET suppresses the completion message."
  (interactive)
  (let ((frame my-org-dashboard--frame)
        (origin-frame my-org-dashboard--origin-frame))
    (cond
     ((my-org-dashboard--dashboard-frame-p frame)
      ;; Hooks がタイマーと専用 Buffer を後始末する。
      (delete-frame frame t)
      (when (frame-live-p origin-frame)
        (select-frame-set-input-focus origin-frame))
      (unless quiet
        (message "Org dashboard Frameを閉じました")))
     ((and (frame-live-p frame)
           (not
            (my-org-dashboard--dashboard-frame-p frame)))
      ;; Version 0.1 を再起動なしで読み替えた場合。
      (my-org-dashboard--close-legacy-dashboard quiet))
     (t
      (my-org-dashboard--finalize-deletion frame)
      (unless quiet
        (message "Org dashboardは開いていません"))))))

;;;###autoload
(defun my-org-dashboard-refresh-agenda
    (&optional quiet force-rebuild)
  "Refresh the Dashboard Agenda.

QUIET suppresses messages.  FORCE-REBUILD generates it again instead of
calling `org-agenda-redo'."
  (interactive)
  (let ((window (my-org-dashboard--agenda-window)))
    (unless (window-live-p window)
      (unless quiet
        (user-error
         "表示中のDashboard Agenda Windowがありません")))
    (when (window-live-p window)
      (save-selected-window
        (select-window window)
        (let ((inhibit-message quiet))
          (my-org-dashboard--agenda-context
           (lambda ()
             (if (and
                  (not force-rebuild)
                  (buffer-live-p
                   my-org-dashboard--agenda-buffer)
                  (eq (current-buffer)
                      my-org-dashboard--agenda-buffer)
                  (derived-mode-p 'org-agenda-mode))
                 (org-agenda-redo)
               (my-org-dashboard--build-agenda)))))
        (setq my-org-dashboard--agenda-buffer
              (window-buffer window)
              my-org-dashboard--agenda-window window)
        (my-org-dashboard--install-agenda-local-state
         my-org-dashboard--agenda-buffer window))
      (unless quiet
        (message "Dashboard Agendaを更新しました")))))

;;;###autoload
(defun my-org-dashboard-refresh ()
  "Refresh both the clock and the Agenda."
  (interactive)
  (unless (my-org-dashboard--active-p)
    (user-error "Org dashboardは開いていません"))
  (my-org-dashboard--render-clock)
  (my-org-dashboard-refresh-agenda t)
  (my-org-dashboard--schedule-layout)
  (message "Org dashboardを更新しました"))

;;;###autoload
(defun my-org-dashboard-focus-agenda ()
  "Move point to the Dashboard Agenda pane."
  (interactive)
  (let ((window (my-org-dashboard--agenda-window)))
    (if (window-live-p window)
        (select-window window)
      (user-error
       "表示中のDashboard Agenda Windowがありません"))))

;;;###autoload
(defun my-org-dashboard-focus-clock ()
  "Move point to the Dashboard clock pane."
  (interactive)
  (if (window-live-p my-org-dashboard--clock-window)
      (select-window my-org-dashboard--clock-window)
    (user-error
     "表示中のDashboard Clock Windowがありません")))

;;;###autoload
(defun my-org-dashboard-show-version ()
  "Display the loaded Dashboard version and its source file."
  (interactive)
  (message
   "my-org-dashboard %s — %s"
   my-org-dashboard-version
   (or (symbol-file 'my-org-dashboard-open 'defun)
       (locate-library "my-org-dashboard")
       "読み込み元不明")))

;;;###autoload
(defun my-org-dashboard-diagnose ()
  "Display a compact diagnostic report for the Dashboard."
  (interactive)
  (let* ((frame my-org-dashboard--frame)
         (mini
          (and (frame-live-p frame)
               (minibuffer-window frame)))
         (agenda-window
          (my-org-dashboard--agenda-window))
         (agenda-buffer
          (and (window-live-p agenda-window)
               (window-buffer agenda-window))))
    (message
     (concat
      "dashboard v%s | source=%s | active=%s | "
      "frame=%s | owns-minibuffer=%s | minibuffer-frame=%s | "
      "agenda=%s | mode-line-window=%S | mode-line-buffer=%S")
     my-org-dashboard-version
     (or
      (symbol-file 'my-org-dashboard-open 'defun)
      "不明")
     (if (my-org-dashboard--active-p) "yes" "no")
     (if (frame-live-p frame)
         (frame-parameter frame 'name)
       "なし")
     (if (my-org-dashboard--frame-owns-minibuffer-p frame)
         "yes"
       "no")
     (if (window-live-p mini)
         (frame-parameter
          (window-frame mini) 'name)
       "なし")
     (if (buffer-live-p agenda-buffer)
         (buffer-name agenda-buffer)
       "なし")
     (and
      (window-live-p agenda-window)
      (window-parameter
       agenda-window 'mode-line-format))
     (and
      (buffer-live-p agenda-buffer)
      (buffer-local-value
       'mode-line-format agenda-buffer)))))

(defun my-org-dashboard-unload-function ()
  "Unload function for `my-org-dashboard'."
  (cond
   ((my-org-dashboard--dashboard-frame-p
     my-org-dashboard--frame)
    (my-org-dashboard-close t))
   ((and (frame-live-p my-org-dashboard--frame)
         my-org-dashboard--saved-window-configuration)
    (my-org-dashboard--close-legacy-dashboard t)))
  (remove-hook
   'delete-frame-functions
   #'my-org-dashboard--before-delete-frame)
  (remove-hook
   'after-delete-frame-functions
   #'my-org-dashboard--after-delete-frame)
  (remove-hook
   'window-size-change-functions
   #'my-org-dashboard--window-size-changed)
  t)

(add-hook
 'delete-frame-functions
 #'my-org-dashboard--before-delete-frame)
(add-hook
 'after-delete-frame-functions
 #'my-org-dashboard--after-delete-frame)
(add-hook
 'window-size-change-functions
 #'my-org-dashboard--window-size-changed)

(provide 'my-org-dashboard)

;;; my-org-dashboard.el ends here
