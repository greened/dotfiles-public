; -*- lexical-binding: t -*-
;;

;; (require 'package)

;; (setq package-archive-priorities
;;       '(("org" . 200)
;; 	("melpa-stable" . 150)
;; 	("melpa" . 100)¯
;;         ("marmalade" . 75)
;;         ("gnu" . 50)))

;; (setq package-user-dir (concat emacs-root "/site-lisp/packages"))

;; (package-initialize)

;; ; fetch the list of packages available
;; (unless package-archive-contents
;;   (package-refresh-contents))

;; (eval-when-compile
;;   (add-to-list 'load-path  (concat emacs-root "/site-lisp/use-package"))
;;   (require 'use-package))

;; Build native modules (e.g. vterm) with Homebrew GCC rather than Apple clang.
;; Set before Elpaca bootstraps so its builds inherit it, and use a full path
;; because the GUI daemon does not get Homebrew on PATH (and Homebrew's `gcc'
;; ships only versioned binaries -- no bare `gcc'/`cc' -- so PATH alone would
;; still pick clang).  Auto-detect the newest gcc-NN so a Homebrew version bump
;; does not re-break the build the way a hardcoded gcc-15 did.
(when (eq system-type 'darwin)
  (when-let* ((gccs (file-expand-wildcards "/opt/homebrew/bin/gcc-[0-9]*"))
              (gcc (car (sort gccs
                              (lambda (a b)
                                (> (string-to-number (replace-regexp-in-string ".*/gcc-" "" a))
                                   (string-to-number (replace-regexp-in-string ".*/gcc-" "" b))))))))
    (setenv "CC" gcc)
    (let ((gxx (replace-regexp-in-string "/gcc-" "/g++-" gcc)))
      (when (file-executable-p gxx) (setenv "CXX" gxx)))))

;; elpaca package management
(defvar elpaca-installer-version 0.12)
(defvar elpaca-directory (expand-file-name "elpaca/" user-emacs-directory))
(defvar elpaca-builds-directory (expand-file-name "builds/" elpaca-directory))
(defvar elpaca-sources-directory (expand-file-name "sources/" elpaca-directory))
;; Pinned, so every fresh install builds the same elpaca. A pin needs the
;; full history, hence :depth nil. Tag v0.2.0 does not build on Emacs 29.
(defvar elpaca-order '(elpaca :repo "https://github.com/progfolio/elpaca.git"
                              :ref "7763ede8babd238b7a9a5835833ef4f4bdc4e53e"
                              :depth nil :inherit ignore
                              :files (:defaults "elpaca-test.el" (:exclude "extensions"))
                              :build (:not elpaca-activate)))
;; An install from the 0.7 bootstrap keeps its old build, and the build
;; shadows the new clone on load-path.
(defun elpaca-bootstrap--warn-old-layout (dir)
  "Warn when the elpaca directory DIR still holds the old installer's clone."
  (when (file-directory-p (expand-file-name "repos/elpaca/" dir))
    (display-warning
     'elpaca
     (format "%s holds an elpaca from the old installer, so its old build \
still loads. Move %s and %s aside and restart to rebuild from sources/."
             dir
             (expand-file-name "builds/elpaca/" dir)
             (expand-file-name "repos/" dir)))))
(elpaca-bootstrap--warn-old-layout elpaca-directory)
;; Neither the installer nor elpaca moves an existing clone to a new :ref.
(defun elpaca-bootstrap--warn-stale-pin (source ref)
  "Warn when the elpaca clone in SOURCE is not checked out at REF."
  (when (and ref (file-directory-p source))
    ;; A failure here must not stop the rest of init, so it only warns.
    (condition-case err
        (let* ((default-directory source)
               status
               (out (with-temp-buffer
                      ;; stderr stays out, so a git warning cannot pose as a hash.
                      (setq status (call-process "git" nil '(t nil) nil "rev-parse"
                                                 "HEAD" (concat ref "^{commit}")))
                      (split-string (buffer-string)))))
          (cond
           ((not (eql status 0))
            (display-warning
             'elpaca
             (format "%s is not a git checkout at the pinned %s (git exited \
%s). Run git fetch and git checkout %s there, then M-x elpaca-rebuild on \
elpaca." source ref status ref)))
           ((not (equal (car out) (cadr out)))
            (display-warning
             'elpaca
             (format "%s is not at the pinned %s. Run git fetch and git \
checkout %s there, then M-x elpaca-rebuild on elpaca." source ref ref)))))
      (file-error
       (display-warning
        'elpaca
        (format "Cannot check that %s is at the pinned %s: %s"
                source ref (error-message-string err)))))))
(let* ((repo  (expand-file-name "elpaca/" elpaca-sources-directory))
       (build (expand-file-name "elpaca/" elpaca-builds-directory))
       (order (cdr elpaca-order))
       (default-directory repo))
  (add-to-list 'load-path (if (file-exists-p build) build repo))
  (unless (file-exists-p repo)
    (make-directory repo t)
    (when (<= emacs-major-version 28) (require 'subr-x))
    (condition-case-unless-debug err
        (if-let* ((buffer (pop-to-buffer-same-window "*elpaca-bootstrap*"))
                  ((zerop (apply #'call-process `("git" nil ,buffer t "clone"
                                                  ,@(when-let* ((depth (plist-get order :depth)))
                                                      (list (format "--depth=%d" depth) "--no-single-branch"))
                                                  ,(plist-get order :repo) ,repo))))
                  ((zerop (call-process "git" nil buffer t "checkout"
                                        (or (plist-get order :ref) "--"))))
                  (emacs (concat invocation-directory invocation-name))
                  ((zerop (call-process emacs nil buffer nil "-Q" "-L" "." "--batch"
                                        "--eval" "(byte-recompile-directory \".\" 0 'force)")))
                  ((require 'elpaca))
                  ((elpaca-generate-autoloads "elpaca" repo)))
            (progn (message "%s" (buffer-string)) (kill-buffer buffer))
          (error "%s" (with-current-buffer buffer (buffer-string))))
      ((error) (warn "%s" err) (delete-directory repo 'recursive))))
  (unless (require 'elpaca-autoloads nil t)
    (require 'elpaca)
    (elpaca-generate-autoloads "elpaca" repo)
    (let ((load-source-file-function nil)) (load "./elpaca-autoloads"))))
(elpaca-bootstrap--warn-stale-pin
 (expand-file-name "elpaca/" elpaca-sources-directory)
 (plist-get (cdr elpaca-order) :ref))
(add-hook 'after-init-hook #'elpaca-process-queues)
(elpaca `(,@elpaca-order))
(setq package-enable-at-startup nil)

;; Install a package via the elpaca macro
;; See the "recipes" section of the manual for more details.

;; (elpaca example-package)

;; Remove builtin org - we use a downloaded package
;; (setq load-path (remove-if (lambda (x) (string-match-p "org$" x)) load-path))
;; (setq load-path (remove-if (lambda (x) (string-match-p "org-" x)) load-path))

(defvar local-repos-directory '("~/projects" "~/src")
  "Directories to search for local package checkouts, in priority order.
A single directory string is also accepted for backward compatibility.")

;; Get packages from local repositories first.
(defun elpaca-recipe-try-local--checkout (candidate name)
  "Return the checkout of package NAME at CANDIDATE, or nil.
A flat clone is CANDIDATE itself. An umbrella holds .NAME.git and its
worktrees, so use the main worktree, else master."
  (cond ((not (file-directory-p candidate)) nil)
        ((file-exists-p (expand-file-name (concat "." name ".git") candidate))
         (seq-some (lambda (worktree)
                     (let ((dir (expand-file-name worktree candidate)))
                       (and (file-directory-p dir) dir)))
                   '("main" "master")))
        (t candidate)))

;; Elpaca's repo name parser is private, and it was renamed once already.
(defun elpaca-recipe-try-local--repo-name (repo)
  "Return the repo name part of REPO, or nil with a warning if elpaca lacks it."
  ;; A recipe can be normalized before elpaca has loaded its git backend.
  (require 'elpaca-git nil t)
  (cond ((fboundp 'elpaca-git--repo-name) (elpaca-git--repo-name repo))
        ((fboundp 'elpaca--repo-name) (elpaca--repo-name repo))
        (t (display-warning
            'elpaca-try-local
            (format "elpaca has no repo name function, so %s is fetched, not \
taken from a local checkout. Update elpaca." repo))
           nil)))

(defun elpaca-recipe-try-local (recipe)
  "If RECIPE's :try-local keyword is non-nil, return :repo pointing at a
local checkout of the package found under `local-repos-directory'
\(searched in order); otherwise nil so elpaca fetches it normally."
  (when-let* (((plist-get recipe :try-local))
              (repo (plist-get recipe :repo))
              (name (elpaca-recipe-try-local--repo-name repo))
              (dirs (if (listp local-repos-directory)
                        local-repos-directory
                      (list local-repos-directory)))
              (local (seq-some (lambda (dir)
                                 (elpaca-recipe-try-local--checkout
                                  (expand-file-name name dir) name))
                               dirs)))
    (list :repo local)))

(setq elpaca-recipe-functions '(elpaca-recipe-try-local))

;; A local checkout moves under its build, so its .elc goes stale on every edit
;; or pull.  `load-prefer-newer' (top of ../emacsrc) keeps THIS session correct
;; by loading the newer source.  This refreshes the build after init, so the
;; next start is fast and native-comp compiles a unit that matches it.
(defun my/elpaca-rebuild-stale ()
  "Queue a rebuild for every elpaca package whose source outruns its build."
  (let (stale)
    (dolist (dir (and (file-directory-p elpaca-builds-directory)
                      (directory-files elpaca-builds-directory t "\\`[^.]")))
      (when (and (file-directory-p dir)
                 (seq-some (lambda (el)
                             (let ((elc (concat el "c")))
                               (and (file-exists-p elc)
                                    (file-newer-than-file-p el elc))))
                           (directory-files dir t "\\.el\\'")))
        (push (intern (file-name-nondirectory dir)) stale)))
    (when stale
      (message "elpaca: rebuilding %s" (mapconcat #'symbol-name stale " "))
      (mapc #'elpaca-rebuild stale)
      (elpaca-process-queues))))

(add-hook 'elpaca-after-init-hook #'my/elpaca-rebuild-stale)

;; Install use-package support
(elpaca elpaca-use-package
  ;; Enable use-package :ensure support for Elpaca.
  (elpaca-use-package-mode)
  (setq elpaca-use-package-always-ensure t))

;; straight package management
;; (defvar bootstrap-version)
;; (let ((bootstrap-file
;;        (expand-file-name "straight/repos/straight.el/bootstrap.el" user-emacs-directory))
;;       (bootstrap-version 5))
;;   (unless (file-exists-p bootstrap-file)
;;     (with-current-buffer
;;         (url-retrieve-synchronously
;;          "https://raw.githubusercontent.com/raxod502/straight.el/develop/install.el"
;;          'silent 'inhibit-cookies)
;;       (goto-char (point-max))
;;       (eval-print-last-sexp)))
;;   (load bootstrap-file nil 'nomessage))

;; (straight-use-package 'use-package)

;; Just for listing packages.  No package-initialize
(use-package package
  :ensure nil
  :demand t
  :config
  (setq package-archives '(("melpa" . "http://melpa.org/packages/")
                           ("melpa-stable" . "http://stable.melpa.org/packages/")
                           ("gnu" . "http://elpa.gnu.org/packages/")
                           ;;("marmalade" . "http://marmalade-repo.org/packages/")
                           ("org" . "http://orgmode.org/elpa/")))
  ;; Upgrade builtin packages.
  (setq package-install-upgrade-built-in t))

;; :defer t, so setting the level does not load warnings.el early.
(use-package warnings
  :ensure nil
  :defer t
  :init
  (setq warning-minimum-level :error))

;; Remove builtin org - we use a downloaded package
;;(setq load-path (remove-if (lambda (x) (string-match-p "org$" x)) load-path))
;;(setq load-path (remove-if (lambda (x) (string-match-p "org-" x)) load-path))

;; Update packages automatically.
(use-package auto-package-update
  :ensure t
  :config
  (setq auto-package-update-delete-old-versions t)
  (setq auto-package-update-hide-results t)
  (auto-package-update-maybe))

(use-package bind-key
  :ensure t
  :config
  (when (memq window-system '(mac ns x))
    (setq ns-control-modifier 'control
          ns-option-modifier 'super
          ns-command-modifier 'meta
          ns-right-option-modifier 'hyper)))

(use-package which-key
  :ensure t
  :config
  (which-key-mode +1))

;; Org's entry points live under a `C-c o' prefix map rather than taking three
;; letters of the user-reserved `C-c <letter>' space.  The second key keeps the
;; canonical letter, so `C-c o a' is `org-agenda'; with which-key, `C-c o' and a
;; pause lists them.  Defined OUTSIDE the `use-package org' :config below on
;; purpose: these commands are autoloaded, so binding them here makes them work
;; on a cold Emacs, where the old :config bindings did not exist until an org
;; file had been opened.
;;
;; To go back to the canonical top-level trio, drop this block and restore:
;;   (global-set-key (kbd "C-c l") 'org-store-link)
;;   (global-set-key (kbd "C-c a") 'org-agenda)
;;   (global-set-key (kbd "C-c c") 'org-capture)
(defvar my/org-command-map (make-sparse-keymap "org")
  "Keymap for org entry points, bound to the `C-c o' prefix.")
(define-key my/org-command-map (kbd "l") #'org-store-link)
(define-key my/org-command-map (kbd "a") #'org-agenda)
(define-key my/org-command-map (kbd "c") #'org-capture)
(global-set-key (kbd "C-c o") my/org-command-map)

(use-package org
  :ensure t
  :mode (("\\.org$" . org-mode))
  :config
  (require 'org-tempo)
;  (require 'org-protocol)
;  (require 'org)
;  (require 'ol-notmuch)
  (progn
    ;; Entry-point keys are bound above, under the `C-c o' prefix map.
    (setq org-src-fontify-natively 1)
    (setq org-catch-invisible-edits `smart)
    (setq org-modules '(org-bbdb
			org-gnus
			org-info
			org-habit))
    (org-load-modules-maybe t)
    ;; from the former notes.el
    (setq org-startup-indented t)
    (add-hook 'org-mode-hook 'turn-on-font-lock)
    ;;(setq org-export-backends '(org latex beamer icalendar html md ascii))

    ;; Allow previewing TikZ sources.
    (add-to-list 'org-latex-packages-alist
                 '("" "tikz" t))
    ;;(eval-after-load "preview"
    ;;  '(add-to-list 'preview-default-preamble "\\PreviewEnvironment{tikzpicture}" t))
    (setq org-latex-create-formula-image-program 'imagemagick)

    ;; Allow easy creation of links.  Overlays add employer-specific
    ;; abbreviations (e.g. issue trackers).
    (setq org-link-abbrev-alist
	  '(("phab" . "https://reviews.llvm.org/%s")))

    ;; TODO tracking
    (setq org-todo-keywords
	  `((sequence "TODO(t)" "IN PROGRESS(p!)" "WAIT(w@/!)" "|" "DELEGATED(l!)" "DONE(d!)")  ;; Jiras
	    ;(sequence "TODO(t)" "WAIT(w@/!)" "|" "DONE(d!)" "CANCELED(c@)") ;; Ordinary tasks
	    ))
    (setq org-hierarchical-todo-statistics t)

    ;; integrate emacs diary entries into org agenda
    (setq org-agenda-include-diary t)

    ;; Log DONE state in TODOs
    (setq org-log-done 'note)

    (setq org-log-into-drawer t)

    ;; Put notes in the body with the prefix.
    (defun with-no-drawer (func &rest args)
      (interactive "P")
      (let ((org-log-into-drawer (not (car args))))
	(funcall func)))

    (advice-add 'org-add-note :around #'with-no-drawer)

    ;; Refile with outline paths
    (setq org-refile-use-outline-path t)
    (setq org-outline-path-complete-in-steps nil)
    (setq org-refile-targets '((nil :maxlevel . 9)
			       (org-agenda-files :maxlevel . 9)))
    ;; Tags
    (setq org-tag-alist '(
			  ;(:startgroup)
			  ("work" . ?w)
			  ;(:grouptags)
			  ("okr" . ?o)
			  ;(:endgroup)
			  ;(:startgroup)
			  ("home" . ?h)
			  ("overhead" . ?v)
			  ("planning" . ?p)
			  ("upstream" . ?u)
			  ("testing" . ?t)
			  ("classic" . ?l)
			  ("master" . ?m)
			  ("release" . ?r)
			  ("rome" . ?R)
			  ("compiler" . ?c)
			  ("dragon" . ?d)
			  ("schedregfma" . ?s)
			  ("time" . ?e)
			  ;(:endgroup)
			  ))

    ;; Babel
    (setq org-src-fontify-natively t)

    ;; Clocking
    (setq org-lock-persist 'history)
    (org-clock-persistence-insinuate)
    (setq org-clock-idle-time 10)

    (defun clocktable-by-tag/shift-cell (n)
      (let ((str ""))
	(dotimes (i n)
	  (setq str (concat str "| ")))
	str))

    (defun clocktable-by-tag/insert-tag (params)
      (let ((tag (plist-get params :tags)))
	(insert "|--\n")
	(insert (format "| %s | *Tag time* |\n" tag))
	(let ((tagtotal 0))
	  (mapcar
	   (lambda (file)
	     (let ((filetotal 0)
		   (clock-data (with-current-buffer (find-file-noselect file)
				 (org-clock-get-table-data (buffer-name) params))))
	       (when (> (nth 1 clock-data) 0)
		 (setq filetotal (+ filetotal (nth 1 clock-data)))
		 (insert (format "| | File *%s* | %.2f |\n"
				 (file-name-nondirectory file)
				 (/ (nth 1 clock-data) 60.0)))
		 (dolist (entry (nth 2 clock-data))
		   (when (member tag (nth 2 entry))
		     (setq tagtotal (+ tagtotal (nth 4 entry)))
		     (insert (format "| | . %s%s %s | %s %.2f |\n"
				     (org-clocktable-indent-string (nth 0 entry))
				     (nth 1 entry)
				     (nth 2 entry)
				     (clocktable-by-tag/shift-cell (nth 0 entry))
				     (/ (nth 4 entry) 60.0))))))))
	   (org-agenda-files))
	  (save-excursion
	    (re-search-backward "*Tag time*")
	    (org-table-next-field)
	    (org-table-blank-field)
	    (insert (format "*%.2f*" (/ tagtotal 60.0)))))
	(org-table-align)))

    (defun org-dblock-write:clocktable-by-tag (params)
      (let ((block (plist-get params :block)))
	(when block
	  (insert (format "| %s\n" (nth 2
					(org-clock-special-range
					 block nil t
					 (plist-get params :wstart)
					 (plist-get params :mstart)))))))
      (insert "| Tag | Headline | Time (h) |\n")
      (insert "|     |          | <r>  |\n")
      (let ((tags (plist-get params :tags)))
	(mapcar (lambda (tag)
		  (setq params (plist-put params :tags tag))
		  (clocktable-by-tag/insert-tag params))
		tags)))


    ;; Agenda files.  Overlays define their own note files and append them
    ;; to `org-agenda-files'.  Start empty so the base loads cleanly with no
    ;; overlay present.
    (setq org-agenda-files nil)

    (defun weekly-status/get-week-days-from-today (inc)
	"Return a list of days for the past week suitable for
passing to `org-agenda-get-day-entries."
      (let* ((today (org-today))
	     (day-list (list today)))
	(dotimes (n (1- 7) day-list)
	  (push (+ inc (car day-list)) day-list))))

    (defun weekly-status/files ()
      org-agenda-files)

    (defun weekly-status/deconstruct-heading (file-and-entry)
      "Return a list containing the starting point of the entry
and a list of components if found, nil otherwise."
      (save-excursion
	(let ((file (nth 0 file-and-entry))
	      (entry (nth 1 file-and-entry)))
	  (with-current-buffer (find-file file)
	    (goto-char (point-min))
	    (let ((entry-no-tags (if (string-match org-tag-group-re entry)
				     (replace-match "" nil nil entry)
				   entry)))
	      (if (search-forward entry-no-tags nil t)
	      (progn
		(beginning-of-line)
		(list file (point) (org-heading-components)))
	      nil))))))

    (defun weekly-status/filter-and-deconstruct-headings (entries)
      "Process a list of heading strings and return a list
composed of the starting point of the heading and a list of
components as returned by `org-heading-components`.  And entries
that are not found in the buffer are discarded.  These are
typically duplicates returned by `org-agenda-get-day-entries`
containing state changes and other metadata."
      (save-excursion
	(let ((new-entries (mapcar 'weekly-status/deconstruct-heading entries)))
	  (remove 'nil new-entries))))

    (defun weekly-status/filter-entries (file-and-entries)
      "Sanitize entries and remove duplicates."
      (setq new-entries nil)
      (dolist (file-and-entry file-and-entries new-entries)
	(let ((file (nth 0 file-and-entry))
	      (entry (nth 1 file-and-entry)))
	  (setq sanitized-entry entry)
	  (dolist (pattern (list "^[[:space:]]*[[:alnum:]]+:[[:space:]]*"  ;; Leading category
				 "^[[:space:]]*Sched[^:]+:[[:space:]]*"    ;; Scheduled notes
				 "^[[:space:]]*[0-9]+:[0-9]+-[0-9]+:[0-9]+[[:space:]+Clocked:[[:space:]]+([0-9]+:[0-9]+)[[:space:]]*"  ;; Clocked notes
				 "^[[:space:]]*\.*[[:space:]]+Closed:[[:space:]]+"  ;; Closed notes
				 "^[[:space:]]*[0-9]+:[0-9]+\.*[[:space:]]+"  ;; Unannotated))
				 ;;org-tag-group-re))  ;; Tags at end of the heading
				 ))
	    (setq sanitized-entry (if (string-match pattern sanitized-entry)
				      (replace-match "" nil nil sanitized-entry)
				    sanitized-entry)))
	  (if (not (memq sanitized-entry new-entries))
	      (push (list file sanitized-entry) new-entries)))))

    (defun weekly-status/add-closed-timestamp (file-and-entry days)
      "Add a timestamp if the item was closed during DAYS, nil otherwise"
      ;;(message (format "Add closed: %s" file-and-entry))
      (save-excursion
	(let* ((file (nth 0 file-and-entry))
	       (entry-point (nth 1 file-and-entry))
	       (entry-components (nth 2 file-and-entry))
	       (entry-notes (nth 3 file-and-entry)))
	  (list file entry-point entry-components entry-notes
		(with-current-buffer (find-file file)
		  (goto-char entry-point)
		  (end-of-line)
		  (let* ((entry-search-end-point (re-search-forward "^\\*+" nil t))
			 (entry-end-point (if entry-search-end-point
					      entry-search-end-point
					    (point-max)))
			 (closed-regexp (concat "CLOSED: " org-ts-regexp-inactive)))
		    (goto-char entry-point)
		    (end-of-line)
		    (setq closed-timestamp nil)
		    ;; Only add notes from the logbook.
		    (let ((closed-start-point (re-search-forward closed-regexp entry-end-point t)))
		      (if closed-start-point
			  (progn
			    (let* ((closed-date (match-string 1))
				   (closed-day (org-time-string-to-absolute closed-date)))
			      (if (memq closed-day days)
				  closed-date
				nil)))
			nil))))))))

    (defun weekly-status/make-add-closed-timestamp (days)
      (let ((tdays days))
	(lambda (entry)
	  (weekly-status/add-closed-timestamp entry tdays))))

    (defun weekly-status/add-closed-timestamps (days file-and-entries)
      "Process a list of entries and return a list of (entry
closed) where closed will be nil if the entry was not closed in
days"
      (save-excursion
	(mapcar (weekly-status/make-add-closed-timestamp days) file-and-entries)))

    (defun weekly-status/add-entry-notes (file-and-entry days)
      "Add notes for each entry"
      (save-excursion
	(let* ((file (nth 0 file-and-entry))
	       (entry-point (nth 1 file-and-entry))
	       (entry-components (nth 2 file-and-entry))
	       (entry-level (nth 0 entry-components))
	       (entry-reduced-level (nth 1 entry-components))
	       (entry-todo (nth 2 entry-components))
	       (entry-priority (nth 3 entry-components))
	       (entry-headline (nth 4 entry-components))
	       (entry-tags (nth 5 entry-components)))
	  (with-current-buffer (find-file file)
	    (goto-char entry-point)
	    (end-of-line)
	    (let* ((entry-search-end-point (re-search-forward "^\\*+" nil t))
		   (entry-end-point (if entry-search-end-point
					entry-search-end-point
				      (point-max)))
		   (note-regexp (concat "Note taken on " org-ts-regexp-inactive)))
	      (goto-char entry-point)
	      (end-of-line)
	      (setq notes nil)
	      ;; Only add notes from the logbook.
	      (let ((logbook-start-point (re-search-forward ":LOGBOOK:" entry-end-point t)))
		(when logbook-start-point
		  (let ((logbook-end-point (re-search-forward ":END:" entry-end-point)))
                    (message (format "Looking at logbook %s %s" logbook-start-point logbook-end-point))
		    (goto-char logbook-start-point)
                    (message "Finding first note")
		    (setq found-note-point (re-search-forward note-regexp
							      logbook-end-point t))
		    (while found-note-point
		      (forward-line 0)
		      (forward-line)
                      (message (format "[1] At point %s" (point)))
		      (let* ((note-date (match-string 1))
			     (note-start-point (point))
			     (note-day (org-time-string-to-absolute note-date)))
			(when (memq note-day days)
			  (while (looking-at "[[:space:]]+")
			    (forward-line)
                            (message (format "[2] At point %s" (point))))

			  (let* ((note-end-point (point))
				 (note-text (buffer-substring note-start-point note-end-point)))
			    (push (list note-date note-text) notes))))
                      (message "Finding next note")
		      (setq found-note-point (re-search-forward note-regexp
								logbook-end-point t))))))
	      (list file entry-point entry-components notes))))))

    (defun weekly-status/make-add-entry-notes (days)
      (let ((tdays days))
	(lambda (entry)
	  (weekly-status/add-entry-notes entry tdays))))

    (defun weekly-status/add-notes (days file-and-entries)
      "Process a list of entries and return a list of (entry
notes) where notes may be nil.  Added notes are for one of the
days in days."
      (save-excursion
	(mapcar (weekly-status/make-add-entry-notes days) file-and-entries)))

    (defun weekly-status/flatten-file-and-entries (files-and-entries)
      "Transform a list of ((file, (entries))) to a list of ((file, entry))"
      (setq flattened nil)
      (dolist (file-and-entries files-and-entries flattened)
	(let ((file (nth 0 file-and-entries))
	      (entries (nth 1 file-and-entries)))
	  (dolist (entry entries)
	    (push (list file entry) flattened)))))

    (defun weekly-status/construct-this-week-items (days &rest args)
      (setq this-week-plan-items nil)
      (let ((this-week-entries
	     (dolist (day days this-week-plan-items)
	       (let ((date (calendar-gregorian-from-absolute day)))
		 (dolist (file (weekly-status/files))
		   (org-check-agenda-file file)
		   (let ((day-entries (apply 'org-agenda-get-day-entries file date args)))
		     (when day-entries
		       (setq this-week-plan-items
			     (push (list file day-entries) this-week-plan-items)))))))))
	(weekly-status/add-closed-timestamps days
	 (weekly-status/add-notes days
				  (weekly-status/filter-and-deconstruct-headings
				   (weekly-status/filter-entries
				    (weekly-status/flatten-file-and-entries this-week-entries)))))))

    (defun weekly-status/get-this-week-items (timeframe &rest args)
      "Get the items scheduled for the past week."
      (apply `weekly-status/construct-this-week-items
	     (weekly-status/get-week-days-from-today
	      (if (eq timeframe 'lastweek)
		  -1
		1))
	     args))

    (defun weekly-status/insert-entry (file-and-entry-plus-notes &optional add-notes add-closed)
      ;;(message (format "Inserting: %s" file-and-entry-plus-notes))
      (let* ((file (nth 0 file-and-entry-plus-notes))
	     (entry-point (nth 1 file-and-entry-plus-notes))
	     (entry-components (nth 2 file-and-entry-plus-notes))
	     (entry-notes (nth 3 file-and-entry-plus-notes))
	     (entry-closed (nth 4 file-and-entry-plus-notes))
	     (entry-level (nth 0 entry-components))
	     (entry-reduced-level (nth 1 entry-components))
	     (entry-todo (nth 2 entry-components))
	     (entry-priority (nth 3 entry-components))
	     (entry-headline (nth 4 entry-components))
	     (entry-tags (nth 5 entry-components)))
	(insert (format "| **%s** %s | **%s**\n" entry-todo entry-headline entry-tags))
	(when add-notes
	  (dolist (entry-note entry-notes)
	    (let ((entry-note-date (nth 0 entry-note))
		  (entry-note-text (nth 1 entry-note))
                  (notes-leader "| > :"))
	      (insert
               (format
                "| %s\n"
		(replace-regexp-in-string
                 "^\\(.*\\)" "\\1"
		 (replace-regexp-in-string "\n+" "" entry-note-text)))))))
	(when (and add-closed entry-closed)
	  (insert (format "| > **CLOSED**: [%s]\n" entry-closed)))))

    (defun weekly-status/insert-list (heading this-week-list &optional add-notes add-closed separator)
      (insert "|----\n")
      (insert "| ## " heading " |\n")
      (let ((processed nil))
	(dolist (entry (reverse this-week-list))
	  (unless (member entry processed)
	    (weekly-status/insert-entry entry add-notes add-closed)
	    (when separator
	      (insert separator "\n"))
	    (push entry processed))))
      (insert "|----\n"))

    (defun weekly-status/filter-for-done (entries)
      "Remove entries that were not closed"
      (setq new-entries nil)
      (dolist (entry entries new-entries)
	;;(message (format "Filtering: %s" entry))
	(let* ((entry-closed (nth 4 entry)))
	  (when entry-closed
	    (push entry new-entries)))))

    (defun org-dblock-write:weekly-status (params)
      (insert "|----\n")
      (let ((org-agenda-show-log-scoped nil))
	(insert (format "| # Weekly status report for [%s] |\n" (format-time-string "%Y/%m/%d")))
	(insert "|----\n")
	(weekly-status/insert-list "This week plans" (weekly-status/get-this-week-items 'lastweek :scheduled :timestamp))
	(weekly-status/insert-list "Accomplishments" (weekly-status/filter-for-done (weekly-status/get-this-week-items 'lastweek :closed)) nil t)
	(let ((org-agenda-show-log-scoped nil))
	  (weekly-status/insert-list "Work done"(weekly-status/get-this-week-items 'lastweek :closed) t nil "| |"))
	(weekly-status/insert-list "Next week plans" (weekly-status/get-this-week-items 'thisweek :scheduled :timestamp))))

    ;; Agenda commands
    (setq org-agenda-custom-commands nil)
    (defun air-org-skip-subtree-if-priority (priority)
      "Skip an agenda subtree if it has a priority of PRIORITY.

PRIORITY may be one of the characters ?A, ?B, or ?C."
      (let ((subtree-end (save-excursion (org-end-of-subtree t)))
            (pri-value (* 1000 (- org-lowest-priority priority)))
            (pri-current (org-get-priority (thing-at-point 'line t))))
	(if (= pri-value pri-current)
            subtree-end
	  nil)))

    (defun air-org-skip-subtree-if-habit ()
      "Skip an agenda entry if it has a STYLE property equal to \"habit\"."
      (let ((subtree-end (save-excursion (org-end-of-subtree t))))
	(if (string= (org-entry-get nil "STYLE") "habit")
            subtree-end
	  nil)))

    (add-to-list 'org-agenda-custom-commands
		 '("g" "Global view"
		   ((tags "PRIORITY=\"A\""
			  ((org-agenda-skip-function '(org-agenda-skip-entry-if 'todo 'done))
			   (org-agenda-overriding-header "High-priority unfinished tasks:")))
		    (agenda "" ((org-agenda-ndays 1)))
		    (alltodo ""
			     ((org-agenda-skip-function
			       '(or (air-org-skip-subtree-if-habit)
				    (org-agenda-skip-entry-if 'scheduled)))
			      (org-agenda-overriding-header "Unscheduled tasks:")))
		    (alltodo ""
			     ((org-agenda-skip-function
			       '(or (air-org-skip-subtree-if-habit)
				    (air-org-skip-subtree-if-priority ?A)
				    (org-agenda-skip-if nil '(scheduled deadline))))
			      (org-agenda-overriding-header "ALL normal priority tasks:")))))
		 t)

    ;; Capture templates are supplied by overlays, each of which knows its
    ;; own note files.  Start empty so the base loads cleanly with no overlay
    ;; present.
    (setq org-capture-templates nil)))

(use-package quarry
  ;; Atlassian client: JQL search, issue comments, Confluence read and write.
  ;; Fetching only, with no opinion about what the data is for, so more than one
  ;; thing can share it -- gazette's weekly report, the Jira agenda feed and the
  ;; gaffer PR hooks all want the same calls.  Credentials (site, email, token
  ;; provider) live in an overlay's `(with-eval-after-load 'quarry ...)'.
  ;;
  ;; `:demand t' rather than deferred: it is a library with no init-time cost
  ;; and no keymap to hang deferral off, and agenda-feeds requires it at top
  ;; level.  Deferring a package is exactly what forced the in-function require
  ;; that this replaces.
  ;;
  ;; KEEP THIS BEFORE `agenda-feeds' BELOW, AND KEEP THE `elpaca-wait'.
  ;; agenda-feeds is a LOCAL package (`:ensure nil' + `:load-path') with
  ;; `:demand t', so it loads from disk the moment its form is read and its
  ;; top-level `(require 'quarry)' runs there and then.  This block does not
  ;; load quarry, it only ENQUEUES it: elpaca installs and activates
  ;; asynchronously.  So being declared first is not enough on its own -- the
  ;; synchronous form below still runs before the queue is processed, and the
  ;; require fails with "Cannot open load file: quarry".
  ;;
  ;; That is not hypothetical.  It happened on 2026-09-02 with this block
  ;; already sitting above agenda-feeds: init logged
  ;;   Error (use-package): agenda-feeds/:catch: Cannot open load file ... quarry
  ;; and `agenda-feeds' was simply absent afterwards, while `(featurep 'quarry)'
  ;; read t because the queue had drained later.  A missing feed generator does
  ;; not announce itself, so this fails quietly rather than loudly.
  :ensure (:fetcher github :repo "greened/quarry" :try-local t)
  :demand t)

;; Drain the queue so quarry is really on `load-path' before the synchronous
;; form below requires it.  Cheap here: only a handful of packages are queued
;; this early, so the wait is short, which is why quarry is declared up here
;; rather than beside the other personal packages.
(elpaca-wait)

;; Generated agenda feeds: each source of work becomes an org file the agenda
;; reads, so "what am I working on today?" is one view rather than several tools.
(use-package agenda-feeds
  :ensure nil
  :load-path (lambda () (list (expand-file-name "lisp/agenda-feeds" emacs-root)))
  :demand t
  :preface
  (defun my/work-today ()
    "Refresh the generated agenda feeds, then show the day view.
Refreshing first is what makes the view trustworthy: the feeds are plain files,
and a stale one looks exactly like an accurate one."
    (interactive)
    (when (fboundp 'agenda-feeds-refresh) (agenda-feeds-refresh))
    (org-agenda nil "d"))
  :init
  ;; Deliberately NOT a notes directory.  A refresh rewrites each feed file
  ;; whole, so they must not share a directory with anything hand-written.
  (setq agenda-feeds-directory "~/lib/agenda-feeds")
  ;; In :init, not :config, so the key exists even when agenda-feeds fails to
  ;; load.
  (define-key my/org-command-map (kbd "t") #'my/work-today)
  :config
  ;; `org-agenda-files' and `org-agenda-custom-commands' belong to org, which
  ;; loads lazily, so touch them only once it is up.
  (with-eval-after-load 'org
    (dolist (entry agenda-feeds-alist)
      (add-to-list 'org-agenda-files
                   (agenda-feeds-file (plist-get (cdr entry) :file))
                   t))
    ;; Selecting by the feeds' `generated' filetag rather than by file name
    ;; keeps this static: every future feed joins the block automatically.
    (add-to-list 'org-agenda-custom-commands
                 '("d" "What am I working on today?"
                   ((agenda "" ((org-agenda-span 1)
                                (org-agenda-overriding-header "Today")))
                    (tags-todo "generated"
                               ((org-agenda-overriding-header
                                 "Work in flight")))))
                 t)))

(use-package exec-path-from-shell
  :ensure t
  :config
  ;; (add-to-list 'exec-path-from-shell-variables "MODULESHOME")
  ;; (add-to-list 'exec-path-from-shell-variables "MODULEPATH")
  ;; (add-to-list 'exec-path-from-shell-variables "LOADEDMODULES")

  ;; A daemon has no frame yet, so `window-system' is nil.  Test `daemonp' too,
  ;; or the daemon keeps launchd's bare PATH and never sees /opt/homebrew/bin.
  ;; That killed the daemon outright: copilot's node was not found, its server
  ;; exited 127, and the jsonrpc error during startup took the daemon with it.
  (when (or (daemonp) (memq window-system '(mac ns x)))
    (exec-path-from-shell-initialize)))

(use-package tramp
  :ensure (:repo "https://git.savannah.gnu.org/git/tramp.git"
                 :pre-build
                  (("autoconf")
                   ("./configure")
                   ("make")))
  ;; :straight (tramp :type git
  ;;                  :repo "https://git.savannah.gnu.org/git/tramp.git"
  ;;                  :host nil
  ;;                  :pre-build
  ;;                  (("autoconf")
  ;;                   ("./configure")
  ;;                   ("make")))
  :demand t
;  :init
;  (tramp #'autoload-register-crypt-file-name-handler "tramp-crypt")
  :config
  (setq tramp-verbose 1)
  ;; Tolerates ANSI escapes trailing the prompt. bash/lib/emacs.sh keeps
  ;; `vterm_prompt_end' out of TRAMP's TERM=dumb login shell, so this is not
  ;; load-bearing for that host. It stays because other hosts may still
  ;; produce a decorated prompt.
  ;;
  ;; Without it, TRAMP's DEFAULT pattern never matched such a prompt, so it
  ;; re-scanned a growing connection buffer and spun in re_match_2_internal at
  ;; 100% CPU indefinitely -- not a network hang, so no timeout rescued it.
  ;; `emacs -Q' hit it; a configured Emacs did not, which is exactly what made
  ;; it hard to see.  Note the trailing \(...\)* here is itself the
  ;; backtracking-prone shape, so widen it only with care.
  (setq tramp-shell-prompt-pattern "\\(?:^\\|\r\\)[^]#$%>\n]*#?[]#$%>].* *\\(^[\\[[0-9;]*[a-zA-Z] *\\)*")

  ;; The dev-VM link can be slow or mid-reconnect at startup; give the
  ;; connection handshake longer than the 60s default before it errors with
  ;; "Couldn't find exit status of `echo ...getconf PATH...'".
  (setq tramp-connection-timeout 120)

  ;; Bound `access-file' on a remote path, so a stalled link raises an error
  ;; there instead of waiting forever.
  ;;
  ;; Know the scope before relying on it: this bounds `access-file' and nothing
  ;; else.  So it covers `desktop', `recentf', directory reads and tramp's own,
  ;; but NOT `file-exists-p', `file-attributes' or `insert-file-contents'.  The
  ;; 20+ hour hang a dead ssh link once caused here is bounded by the host's
  ;; ssh keepalives, not by this.
  ;;
  ;; Why 30 and not a few seconds: tramp wraps the WHOLE access in this
  ;; timeout, connection setup included, and on expiry it tears the connection
  ;; down.  Anything near the handshake budget above would kill a cold
  ;; connection that is merely slow, which is the failure that budget exists to
  ;; avoid.  30s clears a normal handshake by a wide margin and still fails
  ;; fast enough to notice.
  (setq remote-file-name-access-timeout 30)

  (setq vc-ignore-dir-regexp
        (format "\\(%s\\)\\|\\(%s\\)"
	        vc-ignore-dir-regexp
	        tramp-file-name-regexp))

  ;; Honor remote PATH.  Overlays add site-specific bin directories.
  (add-to-list 'tramp-remote-path 'tramp-own-remote-path)

  ;; Cache remote file attributes to avoid repeated stat calls.
  (setq remote-file-name-inhibit-cache 20)

  ;; SSH connection reuse via ControlMaster/ControlPersist.  Left OFF: it
  ;; previously hung TRAMP here, and passwordless auth works fine via the
  ;; ssh-agent without it.  (This was set t and then silently overridden to nil
  ;; by emacsrc's custom-set-variables -- the confusing conflict; now nil in one
  ;; place.)  To try connection reuse, flip this to t; the options below are ready.
  (customize-set-variable 'tramp-use-ssh-controlmaster-options nil)
  (setq tramp-ssh-controlmaster-options
        (concat "-o ControlMaster=auto"
                " -o ControlPath=" (expand-file-name "~/.ssh/tramp-%%r@%%h:%%p")
                " -o ControlPersist=yes"))
  ;;(customize-set-variable 'tramp-use-ssh-controlmaster-options nil)

  ;;(setq tramp-verbose 6)

  ;; If TRAMP asks for passwords, try running these.
  ;;(setq session-file-alist ())
  ;;(setq file-name-history ())

  (setq tramp-default-method (if (eq window-system 'w32) "scp" "ssh"))

  ;;(tramp-change-syntax 'simplified)
  ;setq(setq tramp-verbose 10)
  ;(setq tramp-debug-buffer t)
  ;; (connection-local-set-profile-variables 'remote-bash
  ;;                                         '((shell-file-name . "/bin/bash")
  ;;                                           (shell-command-switch . "-c")))

  ;; ;; Always use bash as the remote shell.
  ;; (connection-local-set-profiles
  ;;  '(:application tramp nil)
  ;;  'remote-bash)
  )

;;(autoload #'tramp-register-crypt-file-name-handler "tramp-crypt")
;;(require 'tramp)

;; The block's `:config' sets this too, but it never runs if the tramp recipe
;; fails to build, and the default pattern can spin as described there.
(setq tramp-shell-prompt-pattern "\\(?:^\\|\r\\)[^]#$%>\n]*#?[]#$%>].* *\\(^[\\[[0-9;]*[a-zA-Z] *\\)*")

(use-package compile
  :ensure nil
  :config
  (require 'ansi-color)
  (defun my/ansi-colorize-buffer ()
    (let ((buffer-read-only nil))
      (ansi-color-apply-on-region (point-min) (point-max))))
  (add-hook 'compilation-filter-hook 'my/ansi-colorize-buffer)
  (setq compilation-search-path '(nil "./build/x86_64/devrel/llvm-project" "./build/x86_64/devdbg/llvm-project"))
  ;; from the former compilemode.el
  (setq compilation-error-regexp-alist '(clang-include gcc-include gnu))
  (defun notify-compilation-result (buffer msg)
    "Notify that the compilation is finished, and set the focus back to Emacs."
    (if (string-match "^finished" msg)
        (tooltip-show "\n Compilation Successful :-) \n ")
      (tooltip-show "\n Compilation Failed :-( \n "))
    (setq current-frame (car (car (cdr (current-frame-configuration)))))
    (select-frame-set-input-focus current-frame)))

;; Emacs server so a remote emacsclient can open files here.
(use-package server
  :ensure nil
  :demand t
  :config
  ;; The local (non-SSH) desktop Emacs hosts a server on a fixed unix socket,
  ;; ~/.ssh/emacs-server. An overlay's ssh config RemoteForwards that socket to
  ;; the dev hosts. There emacs/emacsclient.py connects to it and rewrites the
  ;; path to a /scp: TRAMP path so this Emacs opens the remote file. Guard on
  ;; SSH_CLIENT so a remote Emacs never clobbers the forwarded socket.
  ;; Starting second is SILENT, and that is the whole problem.  `server-start'
  ;; is skipped when another Emacs already holds the socket, so the second one
  ;; runs with no server at all: emacsclient cannot reach it, the forwarded
  ;; socket does not lead to it, and neither do the MCP tools.  Nothing says
  ;; so.  Measured the hard way -- a daemon held the socket while carrying only
  ;; a TTY frame, the Emacs actually on screen was a separate process, and so
  ;; every file opened for review rendered where nobody was looking, for hours.
  ;; Two frames of one Emacs share a menu bar; those two did not, which is what
  ;; finally gave it away.  A `message' scrolls past unread, so warn into a
  ;; buffer that stays.
  (unless (getenv "SSH_CLIENT")
    (setq server-use-tcp nil)
    (setq server-name "emacs-server")
    (setq server-socket-dir (expand-file-name "~/.ssh"))
    (ignore-errors
      (let ((sock (expand-file-name server-name server-socket-dir)))
        (cond
         ((not (server-running-p))
          (server-start))
         ;; `server-running-p' is NOT "someone else owns it": it probes the
         ;; socket, so it is also t in the Emacs that started the server.  Its
         ;; own docstring says to use `server-process' to ask whether THIS
         ;; process started one, and that is the difference that matters here --
         ;; without it, re-evaluating this file in the owner warns that the
         ;; owner has no server.  A reload is routine (push, pull, rebuild,
         ;; load), so the warning would be wrong more often than right, and a
         ;; warning that cries wolf is worse than the silence it replaced.
         ;; `daemonp' too: a daemon has no frame to show a warning buffer in.
         ((and (not (daemonp)) (not server-process))
          (display-warning
           'server
           (format "This Emacs has NO server: another process owns %s.

Frames here cannot be reached by emacsclient, by the forwarded socket,
or by the MCP tools.  Attach to the owner instead:

    emacsclient -s %s -c -a \"\"" sock sock)
           :warning))))))

  ;; Show a client's buffer WITHOUT taking the window being typed in.
  ;;
  ;; The terminal here is a vterm buffer inside this Emacs, not a separate
  ;; terminal application.  With `server-window' nil, `server-switch-buffer'
  ;; reaches its `switch-to-buffer' branch and displays the buffer in the
  ;; SELECTED window, which moves point out of that vterm.  Keystrokes then
  ;; land in the commit message instead of the shell.  A slow TRAMP read only
  ;; widens the window for it; the window stealing is the cause.
  ;;
  ;; A function `server-window' is funcalled with the buffer and REPLACES that
  ;; whole branch, so this is the one place that decides.  `display-buffer' does
  ;; not select a window; `switch-to-buffer' and `pop-to-buffer' both do.
  ;;
  ;; `server-raise-frame' goes to nil with it.  `server-switch-buffer' ends
  ;; with
  ;;
  ;;     (when server-raise-frame (select-frame-set-input-focus (window-frame)))
  ;;
  ;; which runs after the funcall.  That call reaches `x-focus-frame', which
  ;; takes keyboard focus for the whole APPLICATION -- so with Emacs not in
  ;; front, an `emacsclient' would pull focus away from whatever is.  It is the
  ;; same theft one level up, and it is the grab this setting guards.
  ;;
  ;; It has to be a WINDOW in the existing frame, not a new frame.  A pop-up
  ;; frame was tried first and measured on this macOS build: the new frame
  ;; becomes the selected one as soon as it is mapped, so point lands in the
  ;; gate anyway -- the very bug this is fixing.  Adding `no-focus-on-map' and
  ;; `no-accept-focus' to the frame parameters did not change that; the manual
  ;; only warns that a window manager may ignore them, and this one does.  So
  ;; split instead.
  ;;
  ;; Splitting also serves visibility better than a second frame did: the
  ;; buffer lands in the frame already in front of him.  `make-frame-visible'
  ;; then `raise-frame' covers the case where that frame is ICONIFIED, which
  ;; was the observed cause of three timed-out gates in one day.
  ;;
  ;; The window is dedicated so that killing the buffer deletes the window and
  ;; restores his layout.  `C-x #' kills it, because `server-kill-new-buffers'
  ;; is t; without this every commit would leave his frame split.
  ;;
  ;; Split explicitly rather than through `display-buffer'.  Measured here:
  ;; asked for a window other than the selected one, in a frame that had only
  ;; that one, `display-buffer' returned nil and displayed the buffer NOWHERE.
  ;; The gate then parked with a client attached and no window showing it, and
  ;; an invisible gate is the worse failure.  Which action function declined,
  ;; and why, was not established -- the frame was 91 lines against a
  ;; `split-height-threshold' of 80, so a height limit does not explain it.
  ;; `split-window' asks none of those questions, and neither it nor
  ;; `set-window-buffer' nor `set-window-dedicated-p' selects anything.
  ;;
  ;; If the split fails, fall back to plain `display-buffer' and accept that it
  ;; may take the selected window.  Between the two failures, visible-but-
  ;; stolen beats invisible: a stolen window inserts keystrokes he can undo,
  ;; while an unseen gate times out, commits nothing, and reports a hang.
  (setq server-raise-frame nil)
  (setq server-window
        (lambda (buffer)
          (let ((window
                 (or (get-buffer-window buffer 0)
                     (condition-case nil
                         (let ((new (split-window (frame-root-window)
                                                  nil 'below)))
                           (set-window-buffer new buffer)
                           (set-window-dedicated-p new t)
                           new)
                       (error (display-buffer buffer))))))
            (when (window-live-p window)
              (let ((frame (window-frame window)))
                (make-frame-visible frame)
                (raise-frame frame)))
            window)))

  ;; Sweep dead clients before the server parks a new one.
  ;;
  ;; Nothing cleans up a client whose process has stopped being live, and the
  ;; leak source is unknown.  Once enough accumulate the server stops PARKING a
  ;; new blocking client and completes it immediately instead: `emacsclient
  ;; FILE' prints "Waiting for Emacs...", exits 0, and never creates a buffer.
  ;; Every commit gate then reports success with nobody having read the
  ;; message, and that is indistinguishable from a fast `C-x #'.  Seen once at
  ;; 18 clients with 17 of them dead.
  ;;
  ;; `process-live-p' is a `process-status' test, the same primitive
  ;; server.el's own sentinel keys on, and it is STRUCTURAL rather than
  ;; latency-based: a busy single-threaded Emacs does not make a live client's
  ;; process read as closed.  Responsiveness is what
  ;; made the socket reaper unlink five LIVE sockets in one day, which is why
  ;; that reaper waits minutes.  Nothing here needs to wait.
  ;;
  ;; Two clients are deliberately left alone.  A LIVE one may be another
  ;; session's parked gate, and deleting it destroys an approval in flight.  A
  ;; DEAD one still holding buffers is the shape a dropped ssh forward leaves
  ;; behind; `server-kill-new-buffers' is t, so deleting it would kill those
  ;; buffers, and one of them can hold edits nobody has saved yet.

  (defun my/server-client-process (client)
    "Return the process for server CLIENT.
`server-clients' holds processes; older forms hold a list whose car
is the process."
    (if (processp client) client (car client)))

  (defun my/server-dead-clients ()
    "Return the `server-clients' processes that are no longer live."
    (seq-remove #'process-live-p
                (mapcar #'my/server-client-process server-clients)))

  (defun my/server-sweep-dead-clients ()
    "Delete dead server clients that hold no buffers.
Return a cons of the number swept and the number of dead clients
left in place.  Never deletes a live client."
    (interactive)
    (let* ((dead (my/server-dead-clients))
           (holding (seq-filter (lambda (p) (process-get p 'buffers)) dead))
           (sweepable (seq-remove (lambda (p) (process-get p 'buffers)) dead)))
      (dolist (proc sweepable)
        (ignore-errors (server-delete-client proc)))
      (when (called-interactively-p 'interactive)
        (message "Swept %d dead client(s), left %d holding buffers, %d remain"
                 (length sweepable) (length holding) (length server-clients)))
      (cons (length sweepable) (length holding))))

  (defun my/server-sweep-on-accept (&rest _)
    "Sweep dead clients before the server handles a client command.
Runs from `server-process-filter', which is the filter on the listening
socket, so this fires per client command rather than strictly on accept.
Either way a pile cannot survive to affect the next blocking client."
    (ignore-errors (my/server-sweep-dead-clients)))

  (advice-add 'server-process-filter :before #'my/server-sweep-on-accept)

  ;; The sweep above HIDES the leak it treats, so the cause is still open and
  ;; this records the evidence that settles it.
  ;;
  ;; `server-sentinel' ends with an unconditional `server-delete-client', read
  ;; from the running image's own server.el.  So the escape is inside that
  ;; function, before the line that actually forgets the client:
  ;;
  ;;     (or (eq noframe 'dont-kill-client)
  ;;         (setq server-clients (delq proc server-clients)))
  ;;
  ;; Anything that SIGNALS before that leaves the client listed forever.  The
  ;; frame loop is the candidate, because it calls `delete-frame', which
  ;; signals on "Attempt to delete the sole visible or iconified frame".  Two
  ;; hypotheses are already eliminated: the buffer loop cannot do it, since a
  ;; blocked `kill-buffer' returns nil rather than signalling and an
  ;; `unwind-protect' carries on; and a client killed mid-request does not do
  ;; it either, measured 3 of 3 on a throwaway daemon.
  ;;
  ;; Why looking afterwards cannot settle it: anything that finds a leaked
  ;; client later -- the sweep above, or an interactive look at
  ;; `server-clients' -- sees the aftermath rather than the cause, because
  ;; buffers and frames have moved on since the deletion ran.  So a leaked
  ;; client reading "no buffers, no frames" attributes nothing.  This records
  ;; the state ON ENTRY.  Note the frame loop clears the `client' frame
  ;; parameter BEFORE calling `delete-frame', so a signal there leaves zero
  ;; frames claiming the client -- exactly the signature observed, which is
  ;; why that signature does not exonerate the frame loop.
  ;;
  ;; What to look for: an entry with `:in-list t' AND `:still-listed t' is the
  ;; leak caught in the act, and `:error' names the signal.  Ordinary clients
  ;; arrive with `:in-list nil', because the request path has already removed
  ;; them by the time the sentinel calls in, so `server-delete-client' skips
  ;; its own body.  Leaks accumulating with no such entry would instead mean
  ;; the function never sees them listed, which moves the search elsewhere.

  (defvar my/sdc-journal nil
    "Entry state and outcome of each `server-delete-client' call.
Newest first.  Bounded by `my/sdc-journal-limit'.")

  (defvar my/sdc-journal-limit 200
    "How many `server-delete-client' calls `my/sdc-journal' keeps.
Zero turns the recording off.  A bound is required rather than
optional: the server handles a client per command, so an unbounded
list grows for as long as Emacs runs.")

  (defun my/sdc-entry (proc)
    "Describe PROC as `server-delete-client' sees it on entry."
    (list :at (format-time-string "%F %T")
          :name (process-name proc)
          :status (process-status proc)
          :buffers (length (process-get proc 'buffers))
          :terminal (and (process-get proc 'terminal) t)
          :frames (length (seq-filter
                           (lambda (f) (eq (frame-parameter f 'client) proc))
                           (frame-list)))
          :in-list (and (memq proc server-clients) t)))

  (defun my/sdc-instrument (orig proc &optional noframe)
    "Record how `server-delete-client' ORIG treats PROC and NOFRAME.
Logging never changes behaviour: each step is wrapped, and an
original signal is re-raised unchanged, because a fault here must
not break client disconnection."
    (let ((entry (and (> my/sdc-journal-limit 0)
                      (ignore-errors (my/sdc-entry proc)))))
      (condition-case err
          (prog1 (funcall orig proc noframe)
            (when entry
              (ignore-errors
                (push (append entry
                              (list :outcome 'returned
                                    :still-listed
                                    (and (memq proc server-clients) t)))
                      my/sdc-journal)
                (setq my/sdc-journal
                      (seq-take my/sdc-journal my/sdc-journal-limit)))))
        (error
         (when entry
           (ignore-errors
             (push (append entry
                           (list :outcome 'signalled
                                 :error (format "%S" err)
                                 :still-listed
                                 (and (memq proc server-clients) t)))
                   my/sdc-journal)
             ;; Trim here too, not only on the success path.  This is the
             ;; branch the instrumentation exists to record, and the condition
             ;; it is hunting can repeat: a frame that cannot be deleted stays
             ;; undeletable, so the signals arrive consecutively with no
             ;; ordinary call in between to apply the bound.
             (setq my/sdc-journal
                   (seq-take my/sdc-journal my/sdc-journal-limit))))
         (signal (car err) (cdr err))))))

  (defun my/sdc-leaks ()
    "Show the `server-delete-client' calls that left the client listed.
This is the leak; an empty result means it has not recurred since
Emacs started."
    (interactive)
    (let ((leaks (seq-filter (lambda (e) (plist-get e :still-listed))
                             my/sdc-journal)))
      (if (called-interactively-p 'interactive)
          (message "%d leak(s) of %d recorded call(s)%s"
                   (length leaks) (length my/sdc-journal)
                   (if leaks (format ": %S" (car leaks)) ""))
        leaks)))

  (advice-add 'server-delete-client :around #'my/sdc-instrument))

;; Tell an accepted commit message from a dismissed one.
;;
;; A commit agent parks a blocking `emacsclient' on a CLAUDE_COMMIT_MSG buffer
;; and waits. `C-x #' approves the message and `C-x k' does not. `C-x k' never
;; reaches `server-done', so this advice is the only record of an approval,
;; and without it an agent must either refuse every approval or accept every
;; dismissal.
;;
;; `:after server' rather than `:demand t', so `server-done' is defined before
;; anything advises it.  The package is armed once here and is never removed:
;; removing it disarms every future gate on this machine, and it fails
;; silently, because the next agent then refuses a real approval -- which looks
;; exactly like the gate working.
;; The scrub indicator is a second, independent job: a hook may rewrite a
;; commit message through an automated slop filter before the gate opens, and
;; the mode line is where that gets said. It lives in its own file so the
;; accept recorder stays about recording an approval alone, and it is armed
;; here because both halves are wanted on every gate this machine shows.
(use-package commit-gate
  :ensure nil
  :after server
  :load-path (lambda () (list (expand-file-name "lisp/commit-gate" emacs-root)))
  :config
  (commit-gate-arm)
  ;; The directory is added again here rather than trusted to `:load-path'.
  ;; In a running image this package's directory is the only vendored one
  ;; missing from `load-path', and the ones that are there differ from it only
  ;; in using `:demand t' where this uses `:after server'. Whatever drops it,
  ;; the sibling below has to load without it, and `add-to-list' is idempotent.
  (add-to-list 'load-path (expand-file-name "lisp/commit-gate" emacs-root))
  (require 'commit-gate-scrub)
  (commit-gate-scrub-install))

(use-package font-lock
  :ensure nil
  :config
  (setq font-lock-maximum-decoration t)
  (global-font-lock-mode t))

;; browse-url: open URLs in the mac browser (from the former web.el).
(use-package browse-url
  :ensure nil
  :init
(defun browse-url-mac-chrome (url &optional _new-window)
  "Open URL in Google Chrome.  I use AppleScript to do several things:
  1. I tell Chrome to come to the front. If Chrome wasn't launched, this will also launch it.
  2. If Chrome has no windows open, I tell it to create one.
  3. If Chrome has a tab showing URL, I tell it to reload the tab, make that tab the active tab in its window, and bring its window to the front.
  4. If Chrome has no tab showing URL, I tell Chrome to make a new tab (in the front window) showing URL."
  (when (symbolp url)
    ; User passed a symbol instead of a string.  Use the symbol name.
    (setq url (symbol-name url)))
  (do-applescript (format "
tell application \"Google Chrome\"
        activate
        set theUrl to %S

        if (count every window) = 0 then
                make new window
        end if

        set found to false
        set theTabIndex to -1
        repeat with theWindow in every window
                set theTabIndex to 0
                repeat with theTab in every tab of theWindow
                        set theTabIndex to theTabIndex + 1
                        if theTab's URL = theUrl then
                                set found to true
                                exit
                        end if
                end repeat

                if found then
                        exit repeat
                end if
        end repeat

        if found then
                tell theTab to reload
                set theWindow's active tab index to theTabIndex
                set index of theWindow to 1
        else
                tell window 1 to make new tab with properties {URL:theUrl}
        end if
end tell
  " url)))

;; (defun browse-url-mac-chrome (url &optional _new-window)
;;   "Browse URL in Chrome.

;; Chrome protocol URL such as chrome://newtab is supported,
;; unlike `browse-url-default-macosx-browser'."
;;   (interactive (browse-url-interactive-arg "URL: "))
;;   (do-applescript
;;    (mapconcat
;;     #'identity
;;     ;; https://apple.stackexchange.com/a/271709/132365
;;     `("set myLink to \"" ,url "\""
;;       "tell application \"Google Chrome\""
;;       "    activate"
;;       "    tell front window to make new tab at after (get active tab) with properties {URL:myLink}"
;;       "end tell")
;;     "\n")))

;; Pick on `system-type', not `window-system'. Under a daemon the init runs
;; before any frame exists, so `window-system' is nil whatever this machine
;; displays on, and the mac branch was skipped on every daemon start. That
;; left this set to a w3m entry point that is not defined here, so browsing
;; failed. `system-type' is fixed at build time and reads the same from a
;; daemon or a frame.
(cond
 ((eq system-type 'darwin)
  (setq browse-url-browser-function 'browse-url-mac-chrome))
 ((eq system-type 'gnu/linux)
  ;; `browse-url-chrome-program' picks the binary and defaults to "chromium".
  (setq browse-url-browser-function 'browse-url-chrome))
 (t
  (setq browse-url-browser-function 'w3m-browse-url))))

;; Fonts and monospace inspection (from the former face.el).
(use-package faces
  :ensure nil
  :config
;; macOS and Linux get their fonts from font-setup, below.
(when (eq window-system 'w32)
  (set-face-attribute 'default nil :font "-*-Consolas-medium-r-*-*-*-120-*-*-*-*-*-*"))

(setq-default line-spacing 0)


(defun font-is-mono-p (font-family)
  ;; with-selected-window
  (let ((wind (selected-window))
        m-width l-width)
   (with-output-to-temp-buffer "asdf"
     (set-window-buffer (selected-window) (current-buffer))
     (text-scale-set 4)
     (insert (propertize "l l l l l" 'face `((:family ,font-family))))
     (goto-char (line-end-position))
     (setq l-width (car (posn-x-y (posn-at-point))))
     (newline)
     (forward-line)
     (insert (propertize "m m m m m" 'face `((:family ,font-family) italic)))
     (goto-char (line-end-position))
     (setq m-width (car (posn-x-y (posn-at-point))))
     (eq l-width m-width))))

(defun compare-monospace-fonts ()
  "Display a list of all monospace font faces."
  (interactive)
  (pop-to-buffer "*Monospace Fonts*")

  (erase-buffer)
  (let ((str "The quick brown fox jumps over the lazy dog ´`''\"\"1lI|¦!Ø0Oo{[()]}.,:; ")
	(font-families (cl-remove-duplicates 
			(sort (font-family-list) 
			      (lambda(x y) (string< (upcase x) (upcase y))))
			:test 'string=)))
    (dolist (ff font-families)
      (when (font-is-mono-p ff)
	(insert
	 (propertize str 'font-lock-face `(:family ,ff))               ff "\n"
	 (propertize str 'font-lock-face `(:family ,ff :slant italic)) ff "\n"))))))

;; The same fonts on macOS and Linux, so tmux-powerline arrows and Nerd Font
;; icons line up in terminals inside Emacs. A local package under
;; lisp/font-setup/. See its README.
(use-package font-setup
  :ensure nil
  :load-path (lambda () (list (expand-file-name "lisp/font-setup" emacs-root)))
  :if (memq system-type '(darwin gnu/linux))
  :demand t
  :custom
  (font-setup-default-height (if (eq system-type 'darwin) 140 120))
  :config
  (font-setup-enable))

(use-package whitespace
  :ensure nil
  :preface
  (defun no-trailing-whitespace ()
    "Turn off display of trailing whitespace in this buffer."
    (setq show-trailing-whitespace nil)
    (whitespace-mode))
  :init
  ;; But don't show trailing whitespace in SQLi, inf-ruby etc.
  (dolist (hook '(artist-mode-hook
                  picture-mode-hook
                  special-mode-hook
                  Info-mode-hook
                  eww-mode-hook
                  term-mode-hook
                  vterm-mode-hook
                  comint-mode-hook
                  compilation-mode-hook
                  twittering-mode-hook
                  minibuffer-setup-hook
                  fundamental-mode))
    (add-hook hook (lambda() (setq show-trailing-whitespace nil))))
    ;;(add-hook hook #'no-trailing-whitespace)
  ;; Highlight questionable whitespace and 80+ columns (from the former face.el).
  (setq whitespace-style '(face empty lines-tail trailing))
  (setq whitespace-line-column 80)
  ;; Terminals are exempt from the GLOBAL mode.  `whitespace-global-modes' is
  ;; the only place this works: the global mode applies itself from
  ;; `after-change-major-mode-hook', which runs after a major mode's own hook,
  ;; so switching the mode off in `vterm-mode-hook' was undone a moment later.
  ;; (That hook also called `whitespace-mode' with no argument, which TOGGLES,
  ;; and the global path never sets the buffer-local flag -- so it turned
  ;; highlighting on rather than off.)
  ;;
  ;; Only vterm needs naming.  The enable predicate already exempts buffers
  ;; called `*...*', which is what spares every other terminal and special
  ;; buffer; vterm falls outside it because `vterm-buffer-name-string' below
  ;; drops the asterisks.  Matched with `derived-mode-p', so a derived terminal
  ;; mode is covered too.
  (setq whitespace-global-modes '(not vterm-mode))
  (global-whitespace-mode 1)
  :diminish whitespace-mode)

;;(require 'whitespace)

;;(require 'org-import-icalendar)

;; reduce the frequency of garbage collection by making it happen on
;; each 50MB of allocated data (the default is on every 0.76MB)
;;(setq gc-cons-threshold 50000000)

;; NOTE: global settings (scrolling, mode line, frame title, indentation,
;; hippie-expand, the M-/, C-x C-b, C-x \ keybindings, etc.) now live in the
;; `(use-package emacs ...)' block below, consolidated with the former
;; basic.el / editor.el / modes.el / expert.el.

;; Built-in packages

;; (use-package emms-setup
;;   :init
;;   (add-hook 'emms-player-started-hook 'emms-show)
;;   (setq emms-show-format "Playing: %s")
;;   :config
;;   (emms-all)
;;   (emms-default-players))

(use-package emms
  :ensure t
  :init
  (add-hook 'emms-player-started-hook 'emms-show)
  (setq emms-show-format "Playing: %s")
  :config
  (require 'emms-setup)
  (require 'emms-player-mpd)
  (emms-all)
  (setq emms-player-list '(emms-player-mpd))
  (add-to-list 'emms-info-functions 'emms-info-mpd)
  (add-to-list 'emms-player-list 'emms-player-mpd)

    ;; Socket is not supported
  (setq emms-player-mpd-server-name "localhost")
  (setq emms-player-mpd-server-port "6600")
  ;; Overlays set `emms-player-mpd-music-directory'.
  (add-hook 'emms-playlist-cleared-hook 'emms-player-mpd-clear)
  (emms-player-mpd-connect))

(use-package eudc
  :ensure nil
  :config
  (require 'eudcb-bbdb)
  ;;(use-package eudcb-bbdb
  ;;  :straight t)
  (setq message-expand-name-databases '(eudc))

  ;; Do email address expansion in email composition buffers.
  (eval-after-load
      "message"
    '(define-key message-mode-map [(control ?c) (tab)] 'eudc-expand-inline))
  (eval-after-load
      "sendmail"
    '(define-key mail-mode-map [(control ?c) (tab)] 'eudc-expand-inline))

  (setq eudc-default-return-attributes nil
        eudc-strict-return-matches nil)

  (setq ldap-ldapsearch-args (quote ("-tt" "-LLL" "-x")))
  (setq eudc-inline-query-format '((name)
                                   (firstname)
                                   (firstname name)
                                   (email)
                                   ))

  (setq ldap-host-parameters-alist
        (quote (("ldap.hp.com:389" base "o=hp.com"))))

  ;; Use BBDB first, then LDAP if at work.

  (eudc-set-server "localhost" 'bbdb t);;main server
  (setq eudc-inline-expansion-servers 'hotlist);;search in hotlist order
  (add-to-list 'eudc-server-hotlist '("localhost" . bbdb) t)
  (eudc-protocol-set 'eudc-inline-query-format
                     '((firstname)
                       (lastname)
                       (firstname lastname)
                       (net))
                     'bbdb)
  (eudc-protocol-set 'eudc-inline-expansion-format
                     '("%s %s <%s>" firstname lastname net)
                     'bbdb)

  (add-to-list 'eudc-server-hotlist '("localhost" . bbdb) t)

  ;; Add work LDAP
  (add-to-list 'eudc-server-hotlist '("ldap.hp.com:389" . ldap) t)
  (setq ldap-host-parameters-alist '(("ldap.hp.com:389" base "o=hp.com" auth simple 
                                      scope subtree))
        eudc-query-form-attributes '(uid name firstname email))
  (eudc-protocol-set 'eudc-inline-query-format
                     '(;(cn)
					;(cn cn)
					;(cn cn cn)
					;(sn)
					;(givenname)
					;(surname)
					;(givenname surname)
					;(fullname)
                       (firstname)
                       (name)
                       (email)
                       (firstname name)
					;(surname)
                       )
                     'ldap)
  (eudc-protocol-set 'eudc-inline-expansion-format
                     '("%s <%s>" cn mail)
                     'ldap)

  (defun enz-eudc-expand-inline()
    (interactive)
    (move-end-of-line 1)
    (insert "*")
    (unless (condition-case nil
                (eudc-expand-inline)
              (error nil))
      (backward-delete-char-untabify 1))
    ))

;; DISABLED 2026-09-21: bbdb cannot be installed under elpaca as it stands.
;;
;; It is an external package, neither built in nor vendored here, so it needs
;; fetching.  MELPA's recipe generates the file bbdb needs with a rename:
;;
;;     :files (:defaults (:rename "lisp/bbdb-site.el.in" "bbdb-site.el"))
;;
;; and `:rename' is not implemented in elpaca -- the keyword appears nowhere in
;; elpaca.el.  Measured: the source has `lisp/bbdb-site.el.in', the build gets
;; `bbdb.el' and no `bbdb-site.el', and `(require (quote bbdb))' then fails with
;; "Cannot open load file: bbdb-site".
;;
;; `:disabled t' rather than `:ensure nil', which is what it carried since the
;; initial import.  That marker means "already available -- do not fetch", which
;; is true for the built-in and vendored packages that use it and false here, so
;; nothing ever installed bbdb while the `:config' below called its functions
;; and errored at every startup.  Disabling keeps the mail wiring for whenever
;; this is fixed.
;;
;; Two routes if it is revisited.  Pin the GNU ELPA recipe instead
;; (emacsmirror/gnu_elpa, branch externals/bbdb, `:files ("*")') IF that branch
;; ships a generated `bbdb-site.el' -- unverified.  Or add a `:pre-build' that
;; makes the two substitutions the template wants, `@pkgdatadir@' and
;; `@PACKAGE_VERSION@', which is what autoconf would do.
(use-package bbdb
  :disabled t
  :config
  ;; Integrate sendmail and bbdb
  (add-hook 'mail-setup-hook 'bbdb-insinuate-sendmail)
  (add-hook 'message-setup-hook 'bbdb-mail-aliases)
  (bbdb-mua-auto-update-init)
  (setq bbdb-add-name 1)
  (bbdb-initialize 'gnus 'message))
;;(use-package 'bbdb-hooks)

(use-package gnus
  :ensure nil
  :preface
  ;; Gnus inbox / split configuration. Defined in :preface, which runs before
  ;; any overlay loads, so overlays can append entries and then rebuild the
  ;; select method via `my-gnus-rebuild-select-method'.
  (defvar my-gnus-nnimap-inbox '("INBOX")
    "List of IMAP inboxes to fetch.  Overlays add entries.")

  (defvar my-gnus-nnimap-split-fancy
    '(|
      (nil))
    "Fancy split rules for incoming mail.  Overlays add entries.")

  (defun my-gnus-rebuild-select-method ()
    "(Re)build `gnus-select-method' from the my-gnus-* variables."
    (setq gnus-select-method
          `(nnimap "Local"
                   (nnimap-address "localhost")
                   (nnimap-authenticator login)
                   (nnimap-stream network)
                   (nnimap-inbox ,my-gnus-nnimap-inbox)
                   (nnimap-split-fancy ,my-gnus-nnimap-split-fancy)
                   (nnimap-split-methods nnimap-split-fancy))))
  :config
  ;; Integrate gnus and bbdb
  (add-hook 'gnus-startup-hook 'bbdb-insinuate-gnus)

  ;; Turn on debugging
  (setq imap-log t)
  (setq nnimap-log-command t)
  (setq nnmail-split-tracing t)
  (setq nnimap-record-commands t)
  (setq nnmail-debug-splitting t)

  ;; Use the gnus registry
  (require 'gnus-registry)
  (gnus-registry-initialize)

  ;; Use gnus to read mail.
  (setq mail-user-agent 'gnus-user-agent)
  (setq read-mail-command 'gnus)

  ;; Setting the imap-ssl-program like this isn't strictly necessary, but
  ;; I do it anyway since I'm paranoid. (I think it will default to
  ;; `-ssl2' instead of `-tls1' if you don't do this.)
  (setq imap-ssl-program "openssl s_client -tls1 -connect %s:%p")

  ;; Keep read mail unless explicitly deleted
  (setq nnmail-expiry-wait 2)

  ;; Automatically log in.
  (setq nntp-authinfo-file "~/.authinfo")

  ;; Since I use gnus primarily for mail and not for reading News, I
  ;; make my IMAP setting the default method for gnus.  The set of
  ;; inboxes and the split rules are employer/identity specific, so
  ;; overlays populate `my-gnus-nnimap-inbox' and
  ;; `my-gnus-nnimap-split-fancy' (defined in :preface above) and
  ;; then call `my-gnus-rebuild-select-method'.
  (my-gnus-rebuild-select-method)

  ;; Fetch only part of the article if we can.  I saw this in someone
  ;; else's .gnus
  (setq gnus-read-active-file 'some)

  ;; Tree view for groups.  I like the organisational feel this has.
  (add-hook 'gnus-group-mode-hook 'gnus-topic-mode)

  ;; Threads!  I hate reading un-threaded email -- especially mailing
  ;; lists.  This helps a ton!
  (setq gnus-summary-thread-gathering-function
        'gnus-gather-threads-by-subject)

  ;; Also, I prefer to see only the top level message.  If a message has
  ;; several replies or is part of a thread, only show the first
  ;; message.  'gnus-thread-ignore-subject' will ignore the subject and
  ;; look at 'In-Reply-To:' and 'References:' headers.
  (setq gnus-thread-hide-subtree t)
  (setq gnus-thread-ignore-subject t)

  ;; Let Gnus change the "From:" line by looking at current group we
  ;; are in.  Overlays supply the generic name entry and the per-account
  ;; (address/gcc) entries; start empty so the base is identity-free.
  (setq gnus-posting-styles nil)
  ;; Run the function gnus-user-format-function-G to get the string to
  ;; put in the group-line instead of the string "%uG".
  (setq gnus-group-line-format "%M%S%5y/%-5t: %uG %D\n")
  (defun gnus-user-format-function-G (arg)
    (concat (car (cdr gnus-tmp-method)) ":"
            (or (gnus-group-find-parameter gnus-tmp-group 'display-name)
                (let ((prefix (assq 'remove-prefix (cddr gnus-tmp-method))))
                  (if (and prefix
                           (string-match (concat "^\\("
                                                 (regexp-quote (cadr prefix))
                                                 "\\)")
                                         gnus-tmp-qualified-group))
                      (substring gnus-tmp-qualified-group (match-end 1))
                    gnus-tmp-qualified-group)))))

  ;;(setq gnus-message-archive-group "nnimap:INBOX.Sent")
  ;;(setq gnus-message-archive-method
  ;;      '(nnfolder "archive"
  ;;		 (nnfolder-inhibit-expiry t)
  ;;		 (nnfolder-active-file "~/Mail/sent-mail/active")
  ;;		 (nnfolder-directory "~/Mail/sent-mail/")))

  ;;(setq gnus-message-archive-group
  ;;      '((if (message-news-p)
  ;;	    "sent-news"
  ;;	  "sent-mail")))

  ;; Handle MIME types

  ;; Inline images?
  (setq mm-attachment-override-types '("image/.*"))
  (setq mm-enable-external "ask")

  ;;(mailcap-add-mailcap-entry "application" "x-mspowerpoint" `((viewer . "/opt/cpkg/v6/openoffice/2.0.2/program/soffice %s")
  ;;							    (type . "application/x-mspowerpoint")
  ;;							    ("copiousoutput" . t)))
  ;; BBDB Integration
  ;;(autoload 'bbdb/send-hook "moy-bbdb"
  ;;  "Function to be added to `message-send-hook' to notice records when sending messages" t)
  ;;(add-hook 'message-send-hook 'bbdb/send-hook) ; If you use Gnus
  ;;(add-hook 'mail-send-hook 'bbdb/send-hook) ; For other mailers
  ;; (VM, Rmail)
  ;;(bbdb-insinuate-gnus)
  ;;(setq bbdb-always-add-addresses t)
  ;;(setq bbdb/news-auto-create-p t)
  ;;(setq bbdb-dwim-net-address-allow-redundancy t)
  ;;(setq bbdb-complete-name-allow-cycling t)


   ;; configure nnfolder to save sent messages and drafts
   ;; in this case it uses folders named ``sent.YEAR'' which
   ;; are created and rotated automatically
  ;;   (setq nnfolder-active-file (expand-file-name "~/News/archive/active"))
  ;;    (setq nnnfolder-directory (expand-file-name "~/News/archive/"))
  ;;   (setq gnus-message-archive-method
  ;;       '(nnfolder "archive"
  ;;           (nnfolder-inhibit-expiry t)))
  ;;   (setq gnus-message-archive-group (concat "sent." (format-time-string "%Y")))
  ;;   (setq nndraft-directory (expand-file-name "~/News/drafts"))

  (defun gnus-browse-imaps-server (server)
    "Browse a mail server in Gnus via IMAP-SSL."
    (interactive "sServer name: ")
    (gnus-group-browse-foreign-server
     (list 'nnimap server
           (list 'nnimap-address server)
           '(nnimap-stream ssl)
           '(nnimap-list-pattern ("INBOX" "mail/*" "Mail/*" "INBOX.*"))
           '(nnimap-expunge-on-close ask))))


  ;; Print the article number, author, date and subject.
  (setq gnus-summary-line-format "%U%R%z%I%(%[%4L: %-24,24&user-date; | %-23,23f%]%) %s\n")

  ;; Auto-wash articles
  (setq gnus-treat-body-boundary (quote head))
  (setq gnus-treat-buttonize t)
  (setq gnus-treat-buttonize-head (quote head))
  (setq gnus-treat-display-x-face (quote head))
  (setq gnus-treat-emphasize t)
  (setq gnus-treat-fill-long-lines (quote (typep "text/plain")))
  (setq gnus-treat-fold-headers (quote head))
  (setq gnus-treat-from-gravatar (quote head))
  (setq gnus-treat-from-picon (quote head))
  (setq gnus-treat-hide-boring-headers (quote head))
  (setq gnus-treat-mail-gravatar (quote head))
  (setq gnus-treat-mail-picon (quote head))
  (setq gnus-treat-newsgroups-picon (quote head))
  (setq gnus-treat-unsplit-urls t)

  ;; Sort threads
  ;; (setq gnus-thread-sort-functions
  ;;       '(gnus-thread-sort-by-number gnus-thread-sort-by-most-recent-date))

  ;; (setq gnus-subthread-sort-functions
  ;;       '(gnus-thread-sort-by-number gnus-thread-sort-by-date))

  (setq gnus-sort-gathered-threads-function 'gnus-thread-sort-by-date)

  ;; Scoring
  (setq gnus-save-score t)
  (setq gnus-use-adaptive-scoring '(word line))
  (setq gnus-adaptive-word-length-limit 5)
  (setq gnus-adaptive-word-no-group-words t)

  ;; Be Windows friendly and don't create files with characters Windows
  ;; doesn't like.
  ;; (setq nnheader-file-name-translation-alist '((?: . ?_) (?[ . ?_) (?] . ?_)) )

  (setq gnus-default-adaptive-score-alist
        '((gnus-unread-mark)
          (gnus-ticked-mark (from 4))
          (gnus-dormant-mark (from 5))
          (gnus-del-mark (from -4) (subject -1))
          (gnus-read-mark (from 4) (subject 2))
          (gnus-expirable-mark (from -1) (subject -1))
          (gnus-killed-mark (from -1) (subject -3))
          (gnus-kill-file-mark)
          (gnus-ancient-mark)
          (gnus-low-score-mark)
          (gnus-catchup-mark (from -1) (subject -1))))

  ;; Prioritize mail from people we know about.
  (setq bbdb/gnus-score-default 2000)
  (setq gnus-score-find-score-files-function '(gnus-score-find-bnews.span class=compcode>bbdb/gnus-score)) 

  ;; Score up replies to our messages.
  (add-hook 'message­sent­hook 'gnus­score­followup­article)

  ;; Don't render HTML by default.
  ;;(setq mm-automatic-display (remove "text/html" mm-automatic-display))

  ;; But allow rendering with W H.
  ;; (setq mm-text-html-renderer nil)
  ;; (defun wicked/gnus-article-show-html ()
  ;;  "Show the current message as HTML mail."
  ;;  (interactive)
  ;;  (let ((mm-automatic-display (cons "text/html" mm-automatic-display)))
  ;;    (gnus-summary-show-article)))
  ;; (define-key gnus-article-mode-map "WH" 'wicked/gnus-article-show-html)

  ;; Splitting
  ;; (setq nnimap­split­inbox "INBOX")
  ;; (setq nnimap­split­predicate "UNDELETED")
  ;;  (setq nnmail­split­fancy
  ;;       '(|
  ;;         (: gnus­registry­split­fancy­with­parent)
  ;;          ;; splitting rules go here
  ;;         (from mail "INBOX.errors")   ;;
  ;;         (any "you@work.example.com" "INBOX.work")
  ;;         (any "you@personal.example.com" "INBOX.personal") ;;
  ;;         ("subject" "emacs" "INBOX.emacs")
  ;;         "INBOX"    ;; or "mail.misc" for nnml/POP3
  ;;        ))
  ;;  (setq nnimap­split­rule 'nnmail­split­fancy)
  ;;  (setq nnmail­split­methods 'nnimap­split­fancy)

  ;; Update mail every two minutes.
  (setq gnus-demon-timestep 60)
  (gnus-demon-add-handler 'gnus-group-get-new-news 2 t)
  (gnus-demon-init)

  ;;(use-package 'gnus-desktop-notify)
  ;;(gnus-desktop-notify-mode)
  ;;(gnus-demon-add-scanmail)
  ;;(setq gnus-desktop-notify-groups 'gnus-desktop-notify-explicit)

  ;; View all the MIME parts in current article
  (setq gnus-mime-view-all-parts t)

  )

(use-package eterm-256color
  :ensure t
  :config
  (add-hook 'term-mode-hook #'eterm-256color-mode))

(use-package vterm
  :ensure t
  :config
  (setq vterm-term-environment-variable "xterm-256color")
  (setq vterm-buffer-name-string "vterm %s")
  (add-hook 'vterm-mode-hook
            (lambda ()
              (set (make-local-variable 'buffer-face-mode-face) 'fixed-pitch)
              (buffer-face-mode t)
              ;; Claude Code puts a no-break space after its prompt, which
              ;; Emacs would underline. Show what the terminal drew.
              (setq-local nobreak-char-display nil)
              ;; The default sizes the pty to the smallest window showing
              ;; the buffer, and that can be the daemon's hidden F1 frame.
              (setq-local window-adjust-process-window-size-function
                          #'window-adjust-process-window-size-largest))))

;; Respawn a stale ssh vterm in one command (C-c R).  A "local but shareable"
;; package: a self-contained, publishable package that still lives inside
;; dotfiles.  `terminal.el' requires it for `vterm-ssh'; this block owns its
;; load-path + the C-c R binding.  See lisp/vterm-reconnect/README.md.
;; To extract it to its own repo later, replace the `:ensure nil' + `:load-path'
;; lines with:  :ensure (vterm-reconnect :host github :repo "USER/vterm-reconnect")
(use-package vterm-reconnect
  :ensure nil                           ; local package; do not let elpaca fetch
  :load-path (lambda () (list (expand-file-name "lisp/vterm-reconnect" emacs-root)))
  :bind ("C-c R" . vterm-reconnect-default))

;; Read-only tail of a Claude Code session transcript, for viewing beside
;; the vterm running the session. Local package, autoloaded on its command.
(use-package claude-transcript
  :ensure nil                           ; local package; do not let elpaca fetch
  :load-path (lambda () (list (expand-file-name "lisp/claude-transcript" emacs-root)))
  :commands claude-transcript-open)

;; (use-package multi-vterm
;;   :straight (:host github :repo "suonlight/multi-vterm" :branch "master"))

;; (use-package vterm-toggle
;;   :straight (:host github :repo "jixiuf/vterm-toggle" :branch "master"))

(use-package notmuch
  ;; Load notmuch's elisp from the system site-lisp (it must version-match the
  ;; notmuch CLI); fall back to the elpaca copy on hosts without it.
  :ensure t
  :load-path "/usr/local/share/emacs/site-lisp/notmuch"
  :config
  (defun notmuch-mail-sync ()
    "Synchronize mail"
    (interactive)
    (set-process-sentinel
     (let ((compile-buffer
	    (compile "${HOME}/bin/sync-mail.sh" t)))
       (with-current-buffer compile-buffer
         (rename-buffer "*mail-sync*")
	 (display-buffer (current-buffer))))
     '(lambda (process event)
        (notmuch-refresh-all-buffers)
        (let ((w (get-buffer-window "*mail-sync*")))
          (when w
            (with-selected-window w (recenter (window-end))))))))

  (define-key ctl-x-map "M" #'notmuch-mail-sync)
  (define-key ctl-x-map "N" #'notmuch)

  ;; Per-address Fcc directories are identity specific; overlays add
  ;; entries to `notmuch-fcc-dirs'.
  (setq notmuch-fcc-dirs nil)

  (defvar notmuch-hello-refresh-count 0)

  (defun notmuch-hello-refresh-status-message ()
    (unless no-display
      (let* ((new-count
              (string-to-number
               (car (process-lines notmuch-command "count"))))
             (diff-count (- new-count notmuch-hello-refresh-count)))
        (cond
         ((= notmuch-hello-refresh-count 0)
          (message "You have %s messages."
                   (notmuch-hello-nice-number new-count)))
         ((> diff-count 0)
          (message "You have %s more messages since last refresh."
                   (notmuch-hello-nice-number diff-count)))
         ((< diff-count 0)
          (message "You have %s fewer messages since last refresh."
                   (notmuch-hello-nice-number (- diff-count)))))
        (setq notmuch-hello-refresh-count new-count))))

  (add-hook 'notmuch-hello-refresh-hook 'notmuch-hello-refresh-status-message)

  (defun notmuch-show-subject-tabs-to-spaces ()
    "Replace tabs with spaces in subject line."
    (goto-char (point-min))
    (when (re-search-forward "^Subject:" nil t)
      (while (re-search-forward "\t" (line-end-position) t)
        (replace-match " " nil nil))))

  (add-hook 'notmuch-show-markup-headers-hook 'notmuch-show-subject-tabs-to-spaces)

  (defun notmuch-show-header-tabs-to-spaces ()
    "Replace tabs with spaces in header line."
    (setq header-line-format
          (notmuch-show-strip-re
           (replace-regexp-in-string "\t" " " (notmuch-show-get-subject)))))

  (add-hook 'notmuch-show-hook 'notmuch-show-header-tabs-to-spaces)

  ;; View diffs in notmuch
  (defun my-notmuch-show-view-as-patch ()
    "View the the current message as a patch."
    (interactive)
    (let* ((id (notmuch-show-get-message-id))
           (msg (notmuch-show-get-message-properties))
           (part (notmuch-show-get-part-properties))
           (subject (concat "Subject: " (notmuch-show-get-subject) "\n"))
           (diff-default-read-only t)
           (buf (get-buffer-create (concat "*notmuch-patch-" id "*")))
           (map (make-sparse-keymap)))
      (define-key map "q" 'notmuch-bury-or-kill-this-buffer)
      (switch-to-buffer buf)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert subject)
        (insert (notmuch-get-bodypart-text msg part nil)))
      (set-buffer-modified-p nil)
      (diff-mode)
      (let ((new-ro-bind (cons 'buffer-read-only map)))
        (add-to-list 'minor-mode-overriding-map-alist new-ro-bind))
      (goto-char (point-min))))

  (defun my-notmuch-add-search (name key search type)
    "Add a saved search NAME invokable with KEY using SEARCH as the
query presenting results according to TYPE."
    (set (intern (concat "notmuch-" name "-search")) search)
    (set (intern (concat "notmuch-" name "-search-key")) key)
    (add-to-list 'notmuch-saved-searches `(:name ,name :query ,(symbol-value (intern (concat "notmuch-" name "-search"))) :key  ,(symbol-value (intern (concat "notmuch-" name "-search-key"))) :search-type ,type))
    (define-key notmuch-hello-mode-map (symbol-value (intern (concat "notmuch-" name "-search-key")))
      (lambda ()
        (concat "Search for all " name " mail")
        (interactive)
        (notmuch-search (symbol-value (intern (concat "notmuch-" name "-search")))))))

  (define-key 'notmuch-show-part-map "d" 'my-notmuch-show-view-as-patch)

  (my-notmuch-add-search "unread" "u" "tag:unread" 'tree)
  (my-notmuch-add-search "unprocessed" "U" "tag:unprocessed" 'tree)
  (my-notmuch-add-search "inbox" "i" "tag:inbox and tag:unread" 'tree)
  ;; Employer-, mailing-list-, and personal-specific saved searches are
  ;; added by overlays.
  (my-notmuch-add-search "trash" "T" "tag:trash" 'tree)


  (define-key notmuch-show-mode-map "\C-c\C-o" 'browse-url-at-point)

  (define-key notmuch-search-mode-map "g"
    'notmuch-poll-and-refresh-this-buffer)
  (define-key notmuch-hello-mode-map "g"
    'notmuch-poll-and-refresh-this-buffer)

  (setq notmuch-view-delete-key "d"
        notmuch-view-trash-key "T"
        notmuch-view-unread-key "!"
        notmuch-view-unprocessed-key "U"
        notmuch-view-archive-key "a")

  (defun notmuch-define-view-key (map key action)
    "Define KEY in MAP for ACTION"
    (define-key map key action))

  (defun notmuch-define-toggle-key-in-map
      (map key tag search-func update-func &rest extra-actions)
    "Define KEY in MAP to toggle TAG using SEARCH-FUNC and
UPDATE-FUNC.  Remove the unread and unprocessed tags and perform
any EXTRA-ACTIONS."
    (notmuch-define-view-key map key
                             (let ((captured-key key)
                                           (captured-tag tag)
                                           (captured-search-func search-func)
                                           (captured-update-func update-func)
                                           (captured-extra-actions extra-actions))
                               (lambda ()
                                 (interactive)
                                 (let* ((delete-tag
                                         `(,(concat "-" captured-tag)))
                                        (delete-tag-actions delete-tag)
                                        (set-tag `(,(concat "+" captured-tag)
                                                   "-unprocessed"))
                                        (set-tag-actions
                                         (append set-tag captured-extra-actions)))
                                   (message (format "delete-tag: %s" delete-tag))
                                   (message (format "set-tag: %s" set-tag))
                                   (message (format "captured-extra-actions: %s" captured-extra-actions))
                                   (message (format "delete-tag-actions: %s" delete-tag-actions))
                                   (message (format "set-tag-actions: %s" set-tag-actions))
                                   (if
                                       (member captured-tag
                                               (funcall captured-search-func))
                                       (funcall captured-update-func
                                                delete-tag-actions)
                                     (funcall captured-update-func
                                              set-tag-actions)))))))

  (defun notmuch-define-toggle-key (key tag &rest extra-actions)
    "Define KEY to toggle TAG in show, search and tree modes"
    (apply #'notmuch-define-toggle-key-in-map
           notmuch-search-mode-map
           key
           tag
           'notmuch-search-get-tags
           'notmuch-search-tag
           extra-actions)
    (apply #'notmuch-define-toggle-key-in-map
           notmuch-tree-mode-map
           key
           tag
           'notmuch-tree-get-tags
           'notmuch-tree-tag
           extra-actions)
    (apply #'notmuch-define-toggle-key-in-map
           notmuch-show-mode-map
           key
           tag
           'notmuch-show-get-tags
           'notmuch-show-tag
           extra-actions))

  (notmuch-define-toggle-key notmuch-view-delete-key
                             "deleted"
                             "-unread"
                             "-inbox")

  (notmuch-define-toggle-key notmuch-view-trash-key
                             "trash"
                             "-unread"
                             "-inbox")

  (notmuch-define-toggle-key notmuch-view-unread-key
                             "unread")

  (notmuch-define-toggle-key notmuch-view-unprocessed-key
                             "unprocessed")

  (notmuch-define-toggle-key notmuch-view-archive-key
                             "archive"
                             "-unread"
                             "-inbox"))

(use-package paren
  :ensure nil
  :config
  (show-paren-mode +1))

(use-package elec-pair
  :ensure nil
  :config
  (electric-pair-mode +1))

(use-package abbrev
  :ensure nil
  :config
  (setq save-abbrevs 'silently)
  (setq-default abbrev-mode t))

(use-package uniquify
  :ensure nil
  :config
  (setq uniquify-buffer-name-style 'forward)
  (setq uniquify-separator "/")
  ;; rename after killing uniquified
  (setq uniquify-after-kill-buffer-p t)
  ;; don't muck with special buffers
  (setq uniquify-ignore-buffers-re "^\\*"))

;; ;; saveplace remembers your location in a file when saving files
;; (use-package saveplace
;;   :config
;;   (setq save-place-file (expand-file-name "saveplace" bozhidar-savefile-dir))
;;   ;; activate it for all buffers
;;   (setq-default save-place t))

;; (use-package recentf
;;   :config
;; (defconst bozhidar-savefile-dir (expand-file-name "savefile" user-emacs-directory))

;; create the savefile dir if it doesn't exist
;;
;; (unless (file-exists-p bozhidar-savefile-dir)
;;   (make-directory bozhidar-savefile-dir))

;;   (setq recentf-save-file (expand-file-name "recentf" bozhidar-savefile-dir)
;;         recentf-max-saved-items 500
;;         recentf-max-menu-items 15
;;         ;; disable recentf-cleanup on Emacs start, because it can cause
;;         ;; problems with remote files
;;         recentf-auto-cleanup 'never)
;;   (recentf-mode +1))

;; (use-package windmove
;;   :config
;;   ;; use shift + arrow keys to switch between visible buffers
;;   (windmove-default-keybindings))

(use-package dired
  :ensure nil
  :config
  ;; dired - reuse current buffer by pressing 'a'
  (put 'dired-find-alternate-file 'disabled nil)

  ;; always delete and copy recursively
  ;;(setq dired-recursive-deletes 'always)
  ;;(setq dired-recursive-copies 'always)

  ;; if there is a dired buffer displayed in the next window, use its
  ;; current subdir, instead of the current subdir of this dired buffer
  (setq dired-dwim-target t)

  ;; enable some really cool extensions like C-x C-j(dired-jump)
  (require 'dired-x))

;; (use-package rainbow-delimiters
;;   :straight t
;;   :hook (prog-mode . rainbow-delimiters-mode))

;; (use-package rainbow-mode
;;   :straight t
;;   :hook (prog-mode . rainbow-mode))

(use-package lisp-mode
  :ensure nil
  :config
  (defun bozhidar-visit-ielm ()
    "Switch to default `ielm' buffer.
Start `ielm' if it's not already running."
    (interactive)
    (crux-start-or-switch-to 'ielm "*ielm*"))

  (add-hook 'emacs-lisp-mode-hook #'eldoc-mode)
  ;;(add-hook 'emacs-lisp-mode-hook #'rainbow-delimiters-mode)
  (define-key emacs-lisp-mode-map (kbd "C-c C-z") #'bozhidar-visit-ielm)
  (define-key emacs-lisp-mode-map (kbd "C-c C-c") #'eval-defun)
  (define-key emacs-lisp-mode-map (kbd "C-c C-b") #'eval-buffer)
  (add-hook 'lisp-interaction-mode-hook #'eldoc-mode)
  (add-hook 'eval-expression-minibuffer-setup-hook #'eldoc-mode))

(use-package ielm
  :ensure nil
  :config
  (add-hook 'ielm-mode-hook #'eldoc-mode)
  ;;(add-hook 'ielm-mode-hook #'rainbow-delimiters-mode)
  )

(use-package auth-source
  :ensure nil
  :demand t
  :config
  (setq auth-sources '(password-store)))

;; Third-party packages

;; (use-package crux
;;   :straight t
;;   :bind (("C-c o" . crux-open-with)
;;          ("M-o" . crux-smart-open-line)
;;          ("C-c n" . crux-cleanup-buffer-or-region)
;;          ("C-c f" . crux-recentf-find-file)
;;          ("C-M-z" . crux-indent-defun)
;;          ("C-c u" . crux-view-url)
;;          ("C-c e" . crux-eval-and-replace)
;;          ("C-c w" . crux-swap-windows)
;;          ("C-c D" . crux-delete-file-and-buffer)
;;          ("C-c r" . crux-rename-buffer-and-file)
;;          ("C-c t" . crux-visit-term-buffer)
;;          ("C-c k" . crux-kill-other-buffers)
;;          ("C-c TAB" . crux-indent-rigidly-and-copy-to-clipboard)
;;          ("C-c I" . crux-find-user-init-file)
;;          ("C-c S" . crux-find-shell-init-file)
;;          ("s-r" . crux-recentf-find-file)
;;          ("s-j" . crux-top-join-line)
;;          ("C-^" . crux-top-join-line)
;;          ("s-k" . crux-kill-whole-line)
;;          ("C-<backspace>" . crux-kill-line-backwards)
;;          ("s-o" . crux-smart-open-line-above)
;;          ([remap move-beginning-of-line] . crux-move-beginning-of-line)
;;          ([(shift return)] . crux-smart-open-line)
;;          ([(control shift return)] . crux-smart-open-line-above)
;;          ([remap kill-whole-line] . crux-kill-whole-line)
;;          ("C-c s" . crux-ispell-word-then-abbrev)))

;; ; The Silver Searcher
;; (use-package ag
;;   :straight t)

;; ; The Platinum Searcher
;; (use-package pt
;;   :straight t)

;; (use-package expand-region
;;   :straight t
;;   :bind ("C-=" . er/expand-region))

(use-package elisp-slime-nav
  :ensure t
  :config
  (dolist (hook '(emacs-lisp-mode-hook ielm-mode-hook))
    (add-hook hook #'elisp-slime-nav-mode)))

; Display current match and total matches in mode-line
;; (use-package anzu
;;   :straight t
;;   :bind (("M-%" . anzu-query-replace)
;;          ("C-M-%" . anzu-query-replace-regexp)))

;; (use-package easy-kill
;;   :straight t
;;   :config
;;   (global-set-key [remap kill-ring-save] 'easy-kill)
;;   (global-set-key [remap mark-sexp] 'easy-mark))

;; (use-package move-text
;;   :straight t
;;   :bind
;;   (([(meta shift up)] . move-text-up)
;;    ([(meta shift down)] . move-text-down)))

(use-package markdown-mode
  :ensure t
  :mode (("\\.md\\'" . gfm-mode)
         ("\\.markdown\\'" . gfm-mode))
  :config
  (setq markdown-fontify-code-blocks-natively t)
  :preface
  (defun jekyll-insert-image-url ()
    (interactive)
    (let* ((files (directory-files "../assets/images"))
           (selected-file (completing-read "Select image: " files nil t)))
      (insert (format "![%s](/assets/images/%s)" selected-file selected-file))))

  (defun jekyll-insert-post-url ()
    (interactive)
    (let* ((files (remove "." (mapcar #'file-name-sans-extension (directory-files "."))))
           (selected-file (completing-read "Select article: " files nil t)))
      (insert (format "{%% post_url %s %%}" selected-file)))))

;; (use-package adoc-mode
;;   :straight t
;;   :mode "\\.adoc\\'")

(use-package hl-todo
  :ensure t
  :config
  (setq hl-todo-highlight-punctuation ":")
  (global-hl-todo-mode))

;; (use-package zop-to-char
;;   :straight t
;;   :bind (("M-z" . zop-up-to-char)
;;          ("M-Z" . zop-to-char)))

;; (use-package imenu-anywhere
;;   :straight t
;;   :bind (("s-i" . imenu-anywhere)))

;;(use-package diff-hl
;;  :straight t
;;  :config
;;  (global-diff-hl-mode +1)
;;  (add-hook 'dired-mode-hook 'diff-hl-dired-mode)
;;  (add-hook 'magit-post-refresh-hook 'diff-hl-magit-post-refresh))

;; (use-package undo-tree
;;   :straight t
;;   :config
;;   ;; autosave the undo-tree history
;;   (setq undo-tree-history-directory-alist
;;         `((".*" . ,temporary-file-directory)))
;;   (setq undo-tree-auto-save-history t))

;; (use-package ace-window
;;   :straight t
;;   :config
;;   (global-set-key (kbd "s-w") 'ace-window)
;; ;  (global-set-key [remap other-window] 'ace-window)
;;   )

;; temporarily highlight changes from yanking, etc
(use-package volatile-highlights
  :ensure t
  :config
  (volatile-highlights-mode +1))

(use-package treemacs
  :ensure t
  :defer t
  :config
  (progn
    ;; The default width and height of the icons is 22 pixels. If you are
    ;; using a Hi-DPI display, uncomment this to double the icon size.
    ;;(treemacs-resize-icons 44)

    (treemacs-follow-mode t)
    (treemacs-filewatch-mode t)
    (treemacs-fringe-indicator-mode t)))

;; (use-package treemacs-evil
;;   :after treemacs evil
;;   :ensure t)

;; (use-package projectile
;;  :straight t
;;  :bind (:map projectile-mode-map
;;              ("s-p" . projectile-command-map))
;;  :init
;;  (projectile-mode +1)
;;  :config
;;  (setq projectile-completion-system 'ivy))

;; (use-package treemacs-projectile
;;   :straight t
;;   :ensure t)

;; (use-package counsel-projectile
;;   :straight t
;;   :config
;;   (counsel-projectile-mode))

;; (use-package helm-projectile
;;   :requires (helm projectile)
;;   :straight t
;;   :config
;;   (setq projectile-completion-system 'helm)
;;   (helm-projectile-on))

(use-package ag
  :ensure t)

;; (use-package treemacs-icons-dired
;;   :after treemacs dired
;;   :straight t
;;   :config (treemacs-icons-dired-mode))

;; (use-package treemacs-magit
;;   :after treemacs magit
;;   :straight t)

;; (use-package aggressive-indent
;;   :straight t
;;   :hook (prog-mode . aggressive-indent-mode))

;; (require 'tramp-sh)
(use-package tramp-term
  :ensure t
  )

;; ;;(require 'psvn)

;; elpaca error
;; (use-package ldap
;; ;;  :straight t
;;   )

;; elpaca error, also a duplicate
;; (use-package eudc
;; ;;  :straight t
;;   )

(use-package cmake-mode
  :ensure t
  )

(use-package cmake-font-lock
  :ensure t
  :hook cmake-mode)

(use-package password-store-otp
  :ensure (:fetcher github :repo "volrath/password-store-otp.el" :tag "0.1.5")
  )

(use-package password-store
  :ensure t
  )

(use-package pass
  :ensure t
  )

(use-package auth-source-pass
  ;;  :straight t
  :ensure nil
  )

(use-package boxquote
  :ensure t)

;; -------------------------------------------------------------------------
;; Vendored third-party modes with no standalone upstream package.  The .el
;; files live in site-lisp/vendored/; refresh the LLVM ones from upstream with
;; site-lisp/vendored/update-from-upstream.sh.  See that dir's README.
;; -------------------------------------------------------------------------

;; Google C/C++ style.  Loaded eagerly (:demand) so the "Google" style is
;; registered before overlays add styles that inherit from it (an overlay
;; defines a work C style that does).  On MELPA, but kept vendored because
;; elpaca loads async
;; (after-init) -- too late for that overlay style inheritance.
(use-package google-c-style
  :ensure nil
  :load-path (lambda () (list (expand-file-name "site-lisp/vendored" emacs-root)))
  :demand t)

;; LLVM IR + TableGen + MLIR modes (vendored from llvm-project's
;; llvm/utils/emacs/ and mlir/utils/emacs/; no MELPA pkg).
(use-package llvm-mode
  :ensure nil
  :load-path (lambda () (list (expand-file-name "site-lisp/vendored" emacs-root)))
  :mode (("\\.ll\\'" . llvm-mode) ("\\.llx\\'" . llvm-mode)))

(use-package tablegen-mode
  :ensure nil
  :load-path (lambda () (list (expand-file-name "site-lisp/vendored" emacs-root)))
  :mode ("\\.td\\'" . tablegen-mode))

(use-package mlir-mode
  :ensure nil
  :load-path (lambda () (list (expand-file-name "site-lisp/vendored" emacs-root)))
  :mode ("\\.mlir\\'" . mlir-mode))

;; (use-package rmsbolt
;;   :straight t)

;; (use-package all-the-icons
;;   :straight t
;;   :init
;;   (unless (member "all-the-icons" (font-family-list))
;;     (all-the-icons-install-fonts t)))

;; (use-package pdf-tools
;;   :straight t
;;   :config (pdf-loader-install))

;; ---------------------------------------------------------------------
;; C indent mode
;;
(use-package cc-styles
  :ensure nil
  :init
  (defconst llvm-c-style
    '((c-tab-always-indent        . t)
      (c-comment-only-line-offset . 4)
      (c-basic-offset . 2)
      (c-hanging-braces-alist . ((brace-list-open after)
				 (brace-entry-open after)
                                 (defun-open after)
				 (class-open after)
				 (inline-open after)
				 (statement-cont)
				 (substatement-open after)
				 (block-open after)
				 (block-close . c-snug-do-while)
				 (statement-case-open after)
				 (substatement-open after)
				 (namespace-open after)
				 (extern-lang-open after)
				 (inexpr-class-open after)
				 (inexpr-class-close before)))
      (c-hanging-colons-alist . ((case-label after)
				 (access-label after)
				 (label after)
				 (member-init-intro before)
				 (inher-intro before)))
      (c-cleanup-list . (empty-defun-braces
			 defun-close-semi
			 list-close-comma
			 compact-empty-funcall
			 scope-operator))
      (c-offsets-alist . ((string . -1000)
			  (c . c-lineup-C-comments)
			  (defun-open . 0)
			  (defun-close . 0)
			  (defun-block-intro . +)
			  (class-open . 0)
			  (class-close . 0)
			  (inline-open . 0)
			  (inline-close . 0)
			  (func-decl-cont . +)
			  (knr-argdecl-intro . +)
			  (knr-argdecl . 0)
			  (topmost-intro . 0)
			  (topmost-intro-cont . 0)
			  (member-init-intro . ++)
			  (member-init-cont . +)
			  (inher-intro . ++)
			  (inher-cont . +)
			  (block-open . 0)
			  (block-close . 0)
			  (brace-list-open . 0)
			  (brace-list-close . 0)
			  (brace-list-intro . +)
			  (brace-list-entry . 0)
			  (brace-entry-open . +)
			  (statement . 0)
			  (statement-cont . +)
			  (statement-block-intro . +)
			  (statement-case-intro . +)
			  (statement-case-open . 0)
			  (substatement . +)
			  (substatement-open . 0)
			  (case-label . 0)
			  (access-label . -)
			  (label . -1000)
			  (do-while-closure . 0)
			  (else-clause . 0)
			  (catch-clause . 0)
			  (comment-intro . 0)
			  ;;			(arglist-intro . c-lineup-arglist)
			  ;;			(arglist-cont . c-lineup-arglist)
			  (arglist-intro . +)
			  (arglist-cont . 0)
			  (arglist-cont-nonempty . c-lineup-arglist)
			  (arglist-close . c-lineup-arglist)
			  (stream-op . +)
			  (inclass . +)
			  (cpp-macro . -1000)
			  (cpp-macro-cont . 0)
			  (friend . 0)
			  (objc-method-intro . +)
			  (objc-method-args-cont . 0)
			  (objc-method-call-cont . +)
			  (extern-lang-open . 0)
			  (extern-lang-close . 0)
			  (inextern-lang . +)
			  (namespace-open . 0)
			  (namespace-close . 0)
			  (innamespace . +)
					;			(module-open . 0)
					;			(module-close . 0)
					;			(inmodule . +)
					;			(composition-open . 0)
					;			(composition-close . 0)
					;			(incomposition . +)
			  (template-args-cont . +)
			  (inlambda . +)
			  (lambda-intro-cont . +)
			  (inexpr-statement . +)
			  (inexpr-class . +))))
    "Default LLVM C Style")

					;			(substatement-label . /)
					;			(cpp-define-intro . +)

  ;; git's coding style is essentially the Linux kernel style: 8-column
  ;; indentation with tabs.  Base it on the built-in "linux" style so the
  ;; public config is self-contained.
  (defconst git-c-style
    '("linux"
      (c-basic-offset . 8)
      (indent-tabs-mode . t))
    "git C Style")

					;			(cpp-define-intro . +)
					;			(substatement-label . /)

                                        ; Who knew the defaults didn't ensure tabs were set correctly.  From
                                        ; Documentation/CodingStyle Chapter 9

  (defun c-lineup-arglist-tabs-only (ignored)
    "Line up argument lists by tabs, not spaces"
    (let* ((anchor (c-langelem-pos c-syntactic-element))
	   (column (c-langelem-2nd-pos c-syntactic-element))
	   (offset (- (1+ column) anchor))
	   (steps (floor offset c-basic-offset)))
      (* (max steps 1)
	 c-basic-offset)))

  (defconst linux-tabs-style
    '("linux"
      (indent-tabs-mode . t)
      (c-offsets-alist
       (arglist-cont-nonempty
	c-lineup-gcc-asm-reg
	c-lineup-arglist-tabs-only))))

  :config
  (progn
    ;; Personal styles (e.g. my-c-style) are registered by overlays.
    (c-add-style "git-c-style" git-c-style)
    (c-add-style "linux-tabs-style" linux-tabs-style)))

(use-package bison-mode
  :ensure t
  :mode "\\(\\.yy\\|\\.y\\)\\'")

(use-package sphinx-doc
  :ensure t
  :config
  (add-hook 'python-mode-hook (lambda ()
                                (require 'sphinx-doc)
                                (sphinx-doc-mode t))))

(use-package cc-mode
  :ensure nil
  :init
  (defconst my-c-lineup-maximum-indent 30)

  ;; For short function names, use standard indent.  For long function
  ;; names, do something intelligent.

  (defun my-c-lineup-arglist (langelem)
    (let ((ret (c-lineup-arglist langelem)))
      (if (< (elt ret 0) my-c-lineup-maximum-indent)
	  ret
	(save-excursion
	  (goto-char (cdr langelem))
	  (vector (+ (current-column) 8))))))

  ;;(defun my-indent-setup ()
  ;;  (setcdr (assoc 'arglist-cont-nonempty c-offsets-alist)
  ;;	  '(c-lineup-gcc-asm-reg my-c-lineup-arglist)))


  ;;
  ;; cc-styles
  ;;
  ;; Add the style definitions on demand when we load it
  ;; my-c-style-guesser
					;  
  (defvar my-c-styles-alist
    (mapc
     (lambda (elt)
       (cons (purecopy (car elt)) (cdr elt)))
     '(
       (".*/linux.*/.*\\.[ch]$" . "linux")  
       (".*/.*kernel.*/.*\\.[ch]$" . "linux")
       (".*/.*linux/.*\\.[ch]$" . "linux")
       ;;(".*/.*llvm/.*\\.[ch]$" . "llvm-c-style")
       (".*binutils.*\\.[ch]$"  . "gnu")
       (".*git.*\\.[ch]$"  . "git-c-style")
       (".*gtk-gnutella.*"      . "gtkg-style")
       (".*rockbox.*\\.[ch]$"   . "rockbox-c-style")
       (".*mysrc.*\\.[ch]$"     . "my-c-style")
       (".*easytag.*/src/.*\\.[ch]$". "easytag-c-style")))
    "A list of reg-ex to styles for my-c-style-guesser")

  ; You can add to the alist with something like:
  ; (setq my-c-styles-alist (cons '(".*mysrc.*$" . my-c-style) my-c-styles-alist))
  ; (setq my-c-styles-alist (cons '(".*easytag.*/src/.*\\.[ch]$". "easytag-c-style") my-c-styles-alist))

  (defun my-c-style-guesser(filename)
    "Guess the C style we should use based on the path of the buffer"
    (message (concat "my-c-style-guesser " filename))
    (assoc-default filename my-c-styles-alist 'string-match))

  ; examples
  ; (my-c-style-guesser "/home/alex/src/kernel/linux-2.6/drivers/ide/ide-cd.c")
  ; (my-c-style-guesser "/home/alex/mysrc/mysrc.old/c/binmerge/binmerge.c")

  ;;  (setq c++-friend-offset 0))

  ;; put 'em in
  ;;(add-hook 'text-mode-hook 'my/text-mode-hook)

  (defun my/c-mode-hook () "Startup options for C mode"
	 (c-toggle-auto-hungry-state 1)	; Auto-newline mode
	 (setq indent-tabs-mode nil)		; Use spaces instead of tabs
	 (setq c-echo-syntactic-information-p t)
	 (setq c-auto-align-backslashes t)
	 '(lambda ()
	    (gtags-mode 1)
	    )
         ; Set the c-style if we can. I think mmm-mode gets in the way
         ; of buffer-file-name for setting sub-modes, so check we have
         ; one first
	 (when buffer-file-name
	   (message (format "looking for style for buffer %s" (buffer-file-name)))
	   (let ((style (my-c-style-guesser (buffer-file-name))))
	     (when style
	       (message (format "my-c-mode-hook: found style %s" style))
	       (c-set-style style))))

	 ;; (cwarn-mode) ; Warns too much for C++.
	 )

  (defun my/c++-mode-hook () "Startup options for C++ mode"
	 (run-hooks 'my/c-mode-hook))
  :config
  (progn
    (add-hook 'c-mode-common-hook 'my/c-mode-hook)
    (add-hook 'c-mode-common-hook 'subword-mode)
    (add-hook 'c++-mode-common-hook 'my/c++-mode-hook)
    (add-hook 'c++-mode-common-hook 'subword-mode)
    (define-key c-mode-map (kbd "C-c f") 'find-tag)
    ))

;; elpaca error
;; (use-package etags-select
;;   :ensure nil
;;   :init (define-key c-mode-map (kbd "C-c f") 'etags-select-find-tag))

(use-package cc-mode
  :ensure nil
  :init
;; LLVM coding style guidelines in emacs
;; Maintainer: LLVM Team, http://llvm.org/

(defun llvm-lineup-statement (langelem)
  (let ((in-assign (c-lineup-assignments langelem)))
    (if (not in-assign)
        '++
      (aset in-assign 0
            (+ (aref in-assign 0)
               (* 2 c-basic-offset)))
      in-assign)))

;; Add a cc-mode style for editing LLVM C and C++ code
(c-add-style "llvm.org"
             '("gnu"
	       (fill-column . 80)
	       (c++-indent-level . 2)
	       (c-basic-offset . 2)
	       (indent-tabs-mode . nil)
	       (c-offsets-alist . ((arglist-intro . ++)
				   (innamespace . 0)
				   (member-init-intro . ++)
				   (statement-cont . llvm-lineup-statement)))))

;; Files with "llvm" in their names will automatically be set to the
;; llvm.org coding style.
(add-hook 'c-mode-common-hook
          (lambda ()
            (when (and buffer-file-name (string-match "llvm" buffer-file-name))
              (c-set-style "llvm.org")))))

(use-package paredit
  :ensure t
  :preface
  (defun dag/paredit-eval-expression ()
    "Turn on paredit in `M-:', but leave RET to evaluate.
Paredit binds RET to `paredit-RET', which inserts a newline there."
    (paredit-mode 1)
    (let ((map (make-sparse-keymap)))
      (set-keymap-parent map paredit-mode-map)
      (define-key map (kbd "RET") (lookup-key read-expression-map (kbd "RET")))
      (setq-local minor-mode-overriding-map-alist
                  (cons (cons 'paredit-mode map) minor-mode-overriding-map-alist))))
  :config
  (add-hook 'emacs-lisp-mode-hook #'paredit-mode)
  ;; enable in the *scratch* buffer
  (add-hook 'lisp-interaction-mode-hook #'paredit-mode)
  (add-hook 'ielm-mode-hook #'paredit-mode)
  (add-hook 'lisp-mode-hook #'paredit-mode)
  (add-hook 'eval-expression-minibuffer-setup-hook #'dag/paredit-eval-expression))

;; (use-package flyspell
;;   :straight t
;;   :config
;;   (setq ispell-program-name "aspell" ; use aspell instead of ispell
;;         ispell-extra-args '("--sug-mode=ultra"))
;;   (add-hook 'text-mode-hook #'flyspell-mode)
;;   (add-hook 'prog-mode-hook #'flyspell-prog-mode))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; lsp infrastructure
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(use-package lsp-mode
  :ensure t
  :commands (lsp lsp-deferred)
  ;; Auto-start on C/C++ buffers.  Two clients cover the cases:
  ;;   * remote work-monorepo files (TRAMP) -> the work overlay's remote
  ;;     clangd client, which uses the shared remote index (see that
  ;;     overlay's emacs config).
  ;;   * everything else (local hobby projects) -> lsp's built-in clangd
  ;;     client, which runs a local clangd and builds its OWN background index.
  ;;     Give the project a compile_commands.json (cmake
  ;;     -DCMAKE_EXPORT_COMPILE_COMMANDS=ON, or `bear -- make') so clangd
  ;;     indexes across files; `M-x lsp-install-server RET clangd' fetches a
  ;;     clangd if none is on PATH.
  ;; A local C/C++ file with no clangd/project just gets a harmless message.
  :hook ((c-mode c++-mode c-ts-mode c++-ts-mode) . lsp-deferred)
  :preface
  ;; Run one deferred lsp start at a time. `lsp-deferred' starts each buffer
  ;; from an idle timer, and TRAMP's wait loop calls `sit-for' outside its
  ;; connection lock. A second buffer's start can therefore run inside the
  ;; first one's remote command. The inner call takes the outer call's reply,
  ;; and the outer waits for it forever. Two buffers on one host, as in an
  ;; ediff, hang Emacs this way until C-g.
  (defvar my/lsp-init-running nil
    "Non-nil while `lsp--init-if-visible' runs.")

  (defun my/lsp-init-one-at-a-time (fn)
    "Call FN, `lsp--init-if-visible', unless another call is in progress.
A nested call retries from a fresh idle timer instead."
    (if (not my/lsp-init-running)
        (let ((my/lsp-init-running t))
          (funcall fn))
      (let ((buffer (current-buffer)))
        (run-with-idle-timer
         0.2 nil
         (lambda ()
           (when (buffer-live-p buffer)
             (with-current-buffer buffer
               (unless (lsp--init-if-visible)
                 (add-hook 'window-configuration-change-hook
                           #'lsp--init-if-visible nil t)))))))
      ;; Keep `lsp-deferred' from installing its hook. The retry does that.
      t))
  :init
  (setq lsp-keymap-prefix "C-c l")
  :custom
  ;; Adopt the detected VC root without prompting.  Each monorepo git worktree
  ;; is its own root, so with the default (nil) lsp asks to import the root once
  ;; per new worktree; the guess (project.el/vc -> the worktree's own toplevel)
  ;; is exactly the root the remote clangd client uses for
  ;; --project-root, so auto-adopting it is correct for both clangd clients.
  (lsp-auto-guess-root t)
  ;; Remote (TRAMP) trees like a work monorepo are huge: never inotify-watch them.
  (lsp-enable-file-watchers nil)
  ;; Use the built-in flymake backend so we don't need flycheck.
  (lsp-diagnostics-provider :flymake)
  ;; Don't let lsp-mode auto-wire company; corfu consumes lsp-completion-at-point.
  (lsp-completion-provider :none)
  (lsp-idle-delay 0.5)
  (lsp-headerline-breadcrumb-enable nil)
  :config
  (advice-add 'lsp--init-if-visible :around #'my/lsp-init-one-at-a-time)

  ;; Never let the trunk client probe a TRAMP path.  It froze Emacs for 90
  ;; seconds of CPU, repeatedly, and it can never succeed here.
  ;;
  ;; `lsp-auto-register-remote-clients' (default t) clones every client as
  ;; `<id>-tramp' carrying the SAME :activation-fn, so a remote buffer matches
  ;; the clone.  `lsp-trunk-check-for-init' then calls `locate-dominating-file'
  ;; for .trunk/trunk.yaml, and on a remote name that is one `test -d' per
  ;; directory level, over ssh, in series, up to the root.  It runs from
  ;; `lsp--init-if-visible' on a timer, so it repeats with no action from me.
  ;;
  ;; Disabling the client does NOT stop this.  `lsp--supports-buffer?' is one
  ;; `and' whose clauses run in order: the :activation-fn is clause 2, while
  ;; `lsp-enabled-clients' and `lsp--client-disabled-p' are clauses 3 and 4.
  ;; The probe has already run by the time the disable check is consulted.
  ;;
  ;; Refused for REMOTE names only, which keeps remote clangd working --
  ;; `clangd-tramp' activates on a plain language test against ("c" "cpp"
  ;; "objective-c" "cuda") and touches no files, so it costs nothing.  The
  ;; blunt alternative, setting `lsp-auto-register-remote-clients' to nil,
  ;; would have killed remote clangd along with the probe.
  ;;
  ;; `file-remote-p' is string parsing, not I/O, so the guard is free.  Local
  ;; trunk is untouched, though trunk is not installed here and no repo has a
  ;; .trunk/trunk.yaml, so this walk could never have found anything.
  (with-eval-after-load 'lsp-trunk
    (advice-add 'lsp-trunk-check-for-init :before-while
                (lambda (filename &optional _)
                  (not (file-remote-p filename)))))

  ;; No web clients are used here. The tailwindcss activation check runs for
  ;; every buffer and tests whether each lsp session folder exists. A folder
  ;; on a TRAMP connection that is not open makes it log in synchronously,
  ;; which froze Emacs on opening C++ files. Semgrep is not installed, but
  ;; its client still searches the remote PATH, one round trip per
  ;; directory, on every lsp start in a remote buffer. lsp-copilot is not
  ;; signed in, so every request fails with NotSignedIn.
  (setq lsp-client-packages
        (seq-difference lsp-client-packages
                        '(lsp-angular lsp-astro lsp-copilot lsp-css lsp-emmet
                          lsp-eslint lsp-graphql lsp-semgrep lsp-svelte
                          lsp-tailwindcss lsp-vetur lsp-volar))))

(use-package lsp-ui
  :ensure t
  :commands lsp-ui-mode
  :custom
  ;; Off by default; toggle per-buffer with M-x lsp-ui-doc-mode / -sideline-mode.
  (lsp-ui-doc-enable nil)
  (lsp-ui-sideline-enable nil))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Tree-sitter
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Emacs 30 ships the *-ts-mode major modes; treesit-auto installs the missing
;; grammars and remaps the classic modes to them (c++-mode -> c++-ts-mode, and
;; likewise for the other supported languages).  `treesit-auto-install':
;;   'prompt  ask before compiling a grammar the first time (needs a C
;;            compiler + network to github);
;;   t        install silently;  nil  never auto-install.
;; NOTE: *-ts-mode modes do NOT run cc-mode's `c-mode-common-hook', so the
;; cc-mode tweaks in `my/c-mode-hook' won't apply under c++-ts-mode -- port
;; those to `c-ts-mode-hook' / `c++-ts-mode-hook' if you want them there.
;; `treesit-auto-langs' holds only the installed grammars, because every file
;; visit probes each listed language and a missing one is slow to probe. A
;; grammar installed later takes effect at the next start.
(defun my/treesit-installed-langs ()
  "Return the languages whose grammar library is in a tree-sitter directory.
This reads the directories rather than calling `treesit-language-available-p',
which is slow for a grammar that is not installed."
  (let (langs)
    (dolist (dir (cons (expand-file-name "tree-sitter" user-emacs-directory)
                       treesit-extra-load-path))
      (dolist (file (ignore-errors
                      (directory-files
                       dir nil "\\`libtree-sitter-.+\\.\\(?:so\\|dylib\\|dll\\)\\'")))
        (push (intern (file-name-base
                       (string-remove-prefix "libtree-sitter-" file)))
              langs)))
    (delete-dups langs)))

(use-package treesit-auto
  :ensure t
  :custom
  (treesit-auto-install 'prompt)
  :config
  (setq treesit-auto-langs (my/treesit-installed-langs))
  (global-treesit-auto-mode))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Ivy infrastructure
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; (use-package ivy
;;   :straight t
;;   :diminish
;;   :bind (("C-c C-r" . ivy-resume)
;;          ("C-x B" . ivy-switch-buffer-other-window))
;;   :config
;;   (ivy-mode 1)
;;   (setq ivy-use-virtual-buffers t)
;;   (setq enable-recursive-minibuffers t))

;; (use-package swiper
;;   :straight t
;;   ;;:after ivy
;;   :bind (("C-s" . swiper)
;;          ("C-r" . swiper)))

;; Slows down TRAMP tremendously
;;
;; (use-package all-the-icons-ivy
;;   :straight t
;;   :config
;;   (all-the-icons-ivy-setup))

;; (use-package ivy-pass
;;   :straight t)

;; (use-package ivy-rich
;;   :straight t
;;   :after ivy
;;   :custom
;;   (ivy-virtual-abbreviate 'full
;;                           ivy-rich-switch-buffer-align-virtual-buffer t
;;                           ivy-rich-path-style 'abbrev)
;;   :config
;;   (ivy-set-display-transformer 'ivy-switch-buffer
;;                                'ivy-rich-switch-buffer-transformer))

;; (use-package counsel
;;   :straight t
;;   ;;:after ivy
;;   :config
;;   (counsel-mode)
;;   (global-set-key (kbd "M-x") 'counsel-M-x)
;;   (global-set-key (kbd "C-x C-f") 'counsel-find-file)
;;   (global-set-key (kbd "<f1> f") 'counsel-describe-function)
;;   (global-set-key (kbd "<f1> v") 'counsel-describe-variable)
;;   (global-set-key (kbd "<f1> l") 'counsel-find-library)
;;   (global-set-key (kbd "<f2> i") 'counsel-info-lookup-symbol)
;;   (global-set-key (kbd "<f2> u") 'counsel-unicode-char)
;;   (global-set-key (kbd "C-c g") 'counsel-git)
;;   (global-set-key (kbd "C-c j") 'counsel-git-grep)
;;   (global-set-key (kbd "C-c a") 'counsel-ag)
;;   (global-set-key (kbd "C-x l") 'counsel-locate)
;;   (define-key minibuffer-local-map (kbd "C-r") 'counsel-minibuffer-history))

;; (use-package flx
;;   :straight t
;;   :config
;;   ;; (setq ivy-re-builders-alist
;;   ;;       '((t . ivy--regex-fuzzy)))
;;   (setq ivy-re-builders-alist
;;         '((t . ivy--regex-plus)))
;;   (setq ivy-initial-alist-inputs nil))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Vertico infrastructure
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(use-package vertico
  :ensure t
  :init
  (vertico-mode)

  ;; Different scroll margin
  ;; (setq vertico-scroll-margin 0)

  ;; Show more candidates
  ;; (setq vertico-count 20)

  ;; Grow and shrink the Vertico minibuffer
  ;; (setq vertico-resize t)

  ;; Optionally enable cycling for `vertico-next' and `vertico-previous'.
  ;; (setq vertico-cycle t)

  ;; Option 1: Additional bindings
  (keymap-set vertico-map "?" #'minibuffer-completion-help)
  (keymap-set vertico-map "M-RET" #'minibuffer-force-complete-and-exit)
  (keymap-set vertico-map "M-TAB" #'minibuffer-complete)

  ;; Option 2: Replace `vertico-insert' to enable TAB prefix expansion.
  ;; (keymap-set vertico-map "TAB" #'minibuffer-complete)
  )

;; Persist history over Emacs restarts. Vertico sorts by history position.
(use-package savehist
  :ensure nil
  :init
  (savehist-mode))

;; (use-package savehist
;;   :config
;;   (setq savehist-additional-variables
;;         ;; search entries
;;         '(search-ring regexp-search-ring)
;;         ;; save every minute
;;         savehist-autosave-interval 60
;;         ;; keep the home clean
;;         savehist-file (expand-file-name "savehist" bozhidar-savefile-dir))
;;   (savehist-mode +1))

;; Optionally use the `orderless' completion style.
(use-package orderless
  :ensure t
  :init
  ;; Configure a custom style dispatcher (see the Consult wiki)
  ;; (setq orderless-style-dispatchers '(+orderless-consult-dispatch orderless-affix-dispatch)
  ;;       orderless-component-separator #'orderless-escapable-split-on-space)
  (setq completion-styles '(orderless basic)
        completion-category-defaults nil
        completion-category-overrides '((file (styles partial-completion)))))

;; Enable rich annotations using the Marginalia package
(use-package marginalia
  :ensure t

  ;; Bind `marginalia-cycle' locally in the minibuffer.  To make the binding
  ;; available in the *Completions* buffer, add it to the
  ;; `completion-list-mode-map'.
  :bind (:map minibuffer-local-map
              ("M-A" . marginalia-cycle))

  ;; The :init section is always executed.
  :init

  ;; Marginalia must be activated in the :init section of use-package such that
  ;; the mode gets enabled right away. Note that this forces loading the
  ;; package.
  (marginalia-mode))

;; (use-package all-the-icons-completion
;;   :straight t
;;   :config
;;   (add-hook 'marginalia-mode-hook #'all-the-icons-completion-marginalia-setup)
;;   (all-the-icons-completion-mode))

;; (use-package nerd-icons-completion
;;   :straight t
;;   :config
;;   (add-hook 'marginalia-mode-hook #'nerd-icons-completion-marginalia-setup)
;;   (nerd-icons-completion-mode))

;; Example configuration for Consult
(use-package consult
  :ensure t
  ;; Replace bindings. Lazily loaded due by `use-package'.
  :bind (;; C-c bindings in `mode-specific-map'
         ("C-c M-x" . consult-mode-command)
         ("C-c h" . consult-history)
         ("C-c k" . consult-kmacro)
         ;;("C-c m" . consult-man)
         ("C-c i" . consult-info)
         ([remap Info-search] . consult-info)
         ;; C-x bindings in `ctl-x-map'
         ("C-x M-:" . consult-complex-command) ;; orig. repeat-complex-command
         ("C-x b" . consult-buffer)            ;; orig. switch-to-buffer
         ("C-x 4 b" . consult-buffer-other-window) ;; orig. switch-to-buffer-other-window
         ("C-x 5 b" . consult-buffer-other-frame) ;; orig. switch-to-buffer-other-frame
         ("C-x t b" . consult-buffer-other-tab) ;; orig. switch-to-buffer-other-tab
         ("C-x r b" . consult-bookmark)         ;; orig. bookmark-jump
         ("C-x p b" . consult-project-buffer) ;; orig. project-switch-to-buffer
         ;; Custom M-# bindings for fast register access
         ("M-#" . consult-register-load)
         ("M-'" . consult-register-store) ;; orig. abbrev-prefix-mark (unrelated)
         ("C-M-#" . consult-register)
         ;; Other custom bindings
         ("M-y" . consult-yank-pop) ;; orig. yank-pop
         ;; M-g bindings in `goto-map'
         ("M-g e" . consult-compile-error)
         ("M-g f" . consult-flymake)     ;; Alternative: consult-flycheck
         ("M-g g" . consult-goto-line)   ;; orig. goto-line
         ("M-g M-g" . consult-goto-line) ;; orig. goto-line
         ("M-g o" . consult-outline)     ;; Alternative: consult-org-heading
         ("M-g m" . consult-mark)
         ("M-g k" . consult-global-mark)
         ("M-g i" . consult-imenu)
         ("M-g I" . consult-imenu-multi)
         ;; M-s bindings in `search-map'
         ("M-s d" . consult-find) ;; Alternative: consult-fd
         ("M-s c" . consult-locate)
         ("M-s g" . consult-grep)
         ("M-s G" . consult-git-grep)
         ("M-s r" . consult-ripgrep)
         ("M-s l" . consult-line)
         ("M-s L" . consult-line-multi)
         ("M-s k" . consult-keep-lines)
         ("M-s u" . consult-focus-lines)
         ;; Isearch integration
         ("M-s e" . consult-isearch-history)
         :map isearch-mode-map
         ("M-e" . consult-isearch-history)   ;; orig. isearch-edit-string
         ("M-s e" . consult-isearch-history) ;; orig. isearch-edit-string
         ("M-s l" . consult-line) ;; needed by consult-line to detect isearch
         ("M-s L" . consult-line-multi) ;; needed by consult-line to detect isearch
         ;; Minibuffer history
         :map minibuffer-local-map
         ("M-s" . consult-history)  ;; orig. next-matching-history-element
         ("M-r" . consult-history)) ;; orig. previous-matching-history-element

  ;; Enable automatic preview at point in the *Completions* buffer. This is
  ;; relevant when you use the default completion UI.
  :hook (completion-list-mode . consult-preview-at-point-mode)

  ;; The :init configuration is always executed (Not lazy)
  :init

  ;; Optionally configure the register formatting. This improves the register
  ;; preview for `consult-register', `consult-register-load',
  ;; `consult-register-store' and the Emacs built-ins.
  (setq register-preview-delay 0.5
        register-preview-function #'consult-register-format)

  ;; Optionally tweak the register preview window.
  ;; This adds thin lines, sorting and hides the mode line of the window.
  (advice-add #'register-preview :override #'consult-register-window)

  ;; Use Consult to select xref locations with preview
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref)

  ;; Configure other variables and modes in the :config section,
  ;; after lazily loading the package.
  :config

  ;; Optionally configure preview. The default value
  ;; is 'any, such that any key triggers the preview.
  ;; (setq consult-preview-key 'any)
  ;; (setq consult-preview-key "M-.")
  ;; (setq consult-preview-key '("S-<down>" "S-<up>"))
  ;; For some commands and buffer sources it is useful to configure the
  ;; :preview-key on a per-command basis using the `consult-customize' macro.
  (consult-customize
   consult-theme :preview-key '(:debounce 0.2 any)
   consult-ripgrep consult-git-grep consult-grep
   consult-bookmark consult-recent-file consult-xref
   consult-source-bookmark consult-source-file-register
   consult-source-recent-file consult-source-project-recent-file
   ;; :preview-key "M-."
   :preview-key '(:debounce 0.4 any))

  ;; Optionally configure the narrowing key.
  ;; Both < and C-+ work reasonably well.
  (setq consult-narrow-key "<") ;; "C-+"

  ;; Optionally make narrowing help available in the minibuffer.
  ;; You may want to use `embark-prefix-help-command' or which-key instead.
  ;; (define-key consult-narrow-map (vconcat consult-narrow-key "?") #'consult-narrow-help)

  ;; By default `consult-project-function' uses `project-root' from project.el.
  ;; Optionally configure a different project root function.
;;;; 1. project.el (the default)
  ;; (setq consult-project-function #'consult--default-project--function)
;;;; 2. vc.el (vc-root-dir)
  ;; (setq consult-project-function (lambda (_) (vc-root-dir)))
;;;; 3. locate-dominating-file
  ;; (setq consult-project-function (lambda (_) (locate-dominating-file "." ".git")))
;;;; 4. projectile.el (projectile-project-root)
  ;; (autoload 'projectile-project-root "projectile")
  ;; (setq consult-project-function (lambda (_) (projectile-project-root)))
;;;; 5. No project support
  ;; (setq consult-project-function nil)
  )

(use-package consult-lsp
  :ensure t
  :config
  (define-key lsp-mode-map [remap xref-find-apropos] #'consult-lsp-symbols))

;; fzfa runs alongside consult, so it gets its own prefix and leaves consult's
;; bindings alone. It pulls in fzf-native, whose prebuilt module loads on the
;; first fzfa command.
(use-package fzfa
  :ensure t
  :bind (:prefix-map my/fzfa-map
         :prefix "C-c F"
         ("a" . fzfa-find-any)
         ("s" . fzfa-find-some)
         ("b" . fzfa-buffer)
         ("e" . fzfa-recent-file)
         ("f" . fzfa-project-find-file)
         ("d" . fzfa-fd)
         ("r" . fzfa-rg)
         ("g" . fzfa-git-grep)
         ("G" . fzfa-git-ls-files)
         ("l" . fzfa-swiper)
         ("L" . fzfa-swiper-all)
         ("x" . fzfa-M-x)
         ("y" . fzfa-yank-pop)))

(use-package embark
  :ensure t

  :bind
  (("C-." . embark-act)         ;; pick some comfortable binding
   ("C-;" . embark-dwim)        ;; good alternative: M-.
   ("C-h B" . embark-bindings)) ;; alternative for `describe-bindings'

  :init

  ;; Optionally replace the key help with a completing-read interface
  (setq prefix-help-command #'embark-prefix-help-command)

  ;; Show the Embark target at point via Eldoc. You may adjust the
  ;; Eldoc strategy, if you want to see the documentation from
  ;; multiple providers. Beware that using this can be a little
  ;; jarring since the message shown in the minibuffer can be more
  ;; than one line, causing the modeline to move up and down:

  ;; (add-hook 'eldoc-documentation-functions #'embark-eldoc-first-target)
  ;; (setq eldoc-documentation-strategy #'eldoc-documentation-compose-eagerly)

  :config

  ;; Hide the mode line of the Embark live/completions buffers
  (add-to-list 'display-buffer-alist
               '("\\`\\*Embark Collect \\(Live\\|Completions\\)\\*"
                 nil
                 (window-parameters (mode-line-format . none)))))

;; Consult users will also want the embark-consult package.
(use-package embark-consult
;;  :straight t
  :ensure t ; only need to install it, embark loads it after consult if found
  :hook
  (embark-collect-mode . consult-preview-at-point-mode))

;; A few more useful configurations...
(use-package emacs
  :ensure nil
  :preface
  (defvar my/mode-line-flash-timer nil
    "The timer of the mode-line flash in progress, or nil.")

  (defun my/flash-mode-line (&optional times)
    "Flash the mode line TIMES times, by default three, as a silent bell.
Toggling `:inverse-video' leaves the theme's colors alone. One flash is
easily missed."
    (unless my/mode-line-flash-timer
      (let* ((orig (face-attribute 'mode-line :inverse-video))
             (flipped (not (eq orig t)))
             (steps (* 2 (or times 3))))
        (setq my/mode-line-flash-timer
              (run-with-timer
               0 0.15
               (lambda ()
                 (setq steps (1- steps))
                 (set-face-attribute 'mode-line nil :inverse-video
                                     (if (= (% steps 2) 1) flipped orig))
                 (when (zerop steps)
                   (cancel-timer my/mode-line-flash-timer)
                   (setq my/mode-line-flash-timer nil))))))))
  :init
  ;; Add prompt indicator to `completing-read-multiple'.
  ;; We display [CRM<separator>], e.g., [CRM,] if the separator is a comma.
  (defun crm-indicator (args)
    (cons (format "[CRM%s] %s"
                  (replace-regexp-in-string
                   "\\`\\[.*?]\\*\\|\\[.*?]\\*\\'" ""
                   crm-separator)
                  (car args))
          (cdr args)))
  (advice-add #'completing-read-multiple :filter-args #'crm-indicator)

  ;; Do not allow the cursor in the minibuffer prompt
  (setq minibuffer-prompt-properties
        '(read-only t cursor-intangible t face minibuffer-prompt))
  (add-hook 'minibuffer-setup-hook #'cursor-intangible-mode)

  ;; Support opening new minibuffers from inside existing minibuffers.
  (setq enable-recursive-minibuffers t)

  ;; Emacs 28 and newer: Hide commands in M-x which do not work in the current
  ;; mode.  Vertico commands are hidden in normal buffers. This setting is
  ;; useful beyond Vertico.
  (setq read-extended-command-predicate #'command-completion-default-include-p)

  ;; Support prefix completion in orderless
  (setq completion-styles '(basic substring partial-completion flex orderless))

  ;; Use `consult-completion-in-region' if Vertico is enabled.
  ;; Otherwise use the default `completion--in-region' function.
  (setq completion-in-region-function
        (lambda (&rest args)
          (apply (if vertico-mode
                     #'consult-completion-in-region
                   #'completion--in-region)
                 args)))

  ;; --------------------------------------------------------------------------
  ;; Global settings, consolidated here from the former basic.el / editor.el /
  ;; modes.el / expert.el and the loose block that used to live earlier in this
  ;; file.  Dropped in the move: obsolete/no-op settings (`default-major-mode',
  ;; `w32-get-true-file-attributes') and old emacs-version guards.
  ;; --------------------------------------------------------------------------

  ;; Nice scrolling.
  (setq scroll-margin 0
        scroll-conservatively 100000
        scroll-preserve-screen-position 1)

  ;; Mode line.
  (line-number-mode t)
  (column-number-mode t)
  (size-indication-mode t)
  (setq display-time-24hr-format nil
        display-time-day-and-date 1)
  (display-time)

  ;; Answer prompts with y/n; stop policing "expert" commands.
  (fset 'yes-or-no-p 'y-or-n-p)
  (setq disabled-command-function nil)
  (dolist (cmd '(upcase-region downcase-region eval-expression erase-buffer
                 narrow-to-region narrow-to-page set-goal-column))
    (put cmd 'disabled nil))
  (define-key query-replace-map [return] 'act)
  (define-key query-replace-map "\C-m" 'act)
  (setq dired-no-confirm
        '(byte-compile chgrp chmod chown compress copy delete hardlink
                       load move print shell symlink uncompress))

  ;; No menu/tool/tooltip bars.
  (menu-bar-mode 0)
  (tool-bar-mode 0)
  (tooltip-mode 0)

  ;; Frame title: abbreviated file path, or buffer name if not visiting a file.
  (setq frame-title-format
        '((:eval (if (buffer-file-name)
                     (abbreviate-file-name (buffer-file-name))
                   "%b"))))

  ;; Indentation: spaces, 8-wide display, wrap at 80, left justification.
  (setq-default indent-tabs-mode nil)
  (setq-default tab-width 8)
  (setq-default fill-column 80)
  (setq-default default-justification 'left)
  (setq require-final-newline t)
  (setq tab-always-indent 'complete)

  ;; hippie-expand instead of dabbrev.
  (setq hippie-expand-try-functions-list '(try-expand-dabbrev
                                           try-expand-dabbrev-all-buffers
                                           try-expand-dabbrev-from-kill
                                           try-complete-file-name-partially
                                           try-complete-file-name
                                           try-expand-all-abbrevs
                                           try-expand-list
                                           try-expand-line
                                           try-complete-lisp-symbol-partially
                                           try-complete-lisp-symbol))
  (global-set-key (kbd "M-/") #'hippie-expand)
  (global-set-key (kbd "s-/") #'hippie-expand)
  (global-set-key (kbd "C-x \\") #'align-regexp)

  ;; Misc behavior.
  ;; The macOS visible bell is too faint to notice.
  (setq visible-bell t)
  (setq ring-bell-function #'my/flash-mode-line)
  (setq auto-save-default nil)
  (setq find-file-existing-other-name t)
  (setq search-highlight t)
  (setq query-replace-highlight t)
  (setq track-eol t)
  (setq sentence-end-double-space t)
  (auto-compression-mode 1)
  (transient-mark-mode 1)
  (setq server-temp-file-regexp
        "\\(.*/tmp/.*\\|\\(.*/\\)?\.\\(article\\|letter\\)\\)$")
  (setq mm-automatic-display
        '("text/plain" "text/enriched" "text/richtext"
          "image/.*" "message/delivery-status" "multipart/.*" "message/rfc822"
          "text/x-patch" "application/pgp-signature" "application/emacs-lisp"))

  ;; Editor: force left-to-right, and speed up buffers with very long lines.
  (setq bidi-paragraph-direction 'left-to-right)
  (setq bidi-inhibit-bpa t)
  (global-so-long-mode 1)

  ;; Save everything with desktop-mode; the default excludes tramp paths, which
  ;; breaks saving tramp dired/files (from the former terminal.el).
  (setq desktop-files-not-to-save "^$")

  ;; Keybindings (from the former keybindings.el).
  ;; Translate modified keypad up/down to plain arrows.
  (define-key function-key-map [M-kp-up] [M-up])
  (define-key function-key-map [M-kp-down] [M-down])
  (define-key function-key-map [C-kp-up] [C-up])
  (define-key function-key-map [C-kp-down] [C-down])
  ;; C-x C-b -> buffer-menu (lists AND selects the buffer list).  This is the
  ;; long-standing effective binding; it shadowed the `ibuffer' binding that
  ;; used to sit in the loose globals block, so that dead line was dropped.
  (define-key ctl-x-map "\C-b" 'buffer-menu)
  (define-key ctl-x-map "\C-x" 'view-file)
  (define-key esc-map "r" 'query-replace)
  ;; Sane modifier keys on macOS.
  (setq ns-function-modifier 'control)
  (setq ns-control-modifier 'control)
  (setq ns-option-modifier 'meta)
  (setq ns-command-modifier 'meta)

  ;; File associations (from the former modeselect.el).
  (dolist (entry '(("\\.C\\'"    . c++-mode)
                   ("\\.cc\\'"   . c++-mode)
                   ("\\.cpp\\'"  . c++-mode)
                   ("\\.hh\\'"   . c++-mode)
                   ("\\.c\\'"    . c-mode)
                   ("\\.h\\'"    . c-mode)
                   ("\\.m\\'"    . objc-mode)
                   ("\\.html\\'" . html-helper-mode)
                   ("\\.mak\\'"  . makefile-mode)
                   ("\\.java\\'" . java-mode)
                   ("Makefile"   . makefile-mode)
                   ("makefile"   . makefile-mode)))
    (add-to-list 'auto-mode-alist entry))
  (add-to-list 'interpreter-mode-alist '("sh"  . sh-mode))
  (add-to-list 'interpreter-mode-alist '("csh" . csh-mode))
  (autoload 'sh-mode "sh-script" "Generic Shell script editing mode" t)

  ;; Color theme (from the former colors.el).  Loaded after the face settings
  ;; above; if a package's face definitions ever clobber it, move this
  ;; `load-theme' to `elpaca-after-init-hook'.
  (add-to-list 'custom-theme-load-path
               (expand-file-name "site-lisp/themes/hober2-theme" emacs-root))
  (load-theme 'hober2 t))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; In-buffer completion (Corfu + Cape)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Corfu is the in-buffer sibling of vertico: a popup driven purely by the
;; native `completion-at-point-functions' + `completion-styles', so the same
;; orderless matching used in the minibuffer applies here too.  It replaces
;; company's separate backend protocol.  lsp-mode's `lsp-completion-at-point'
;; feeds it (see `lsp-completion-provider' :none in the lsp-mode block); cape
;; supplies the non-LSP capfs the old `company-backends' provided.
(use-package corfu
  :ensure t
  :custom
  (corfu-cycle t)                       ; cycle through candidates
  (corfu-auto t)                        ; pop up as you type
  (corfu-auto-delay 0.3)                ; matches the old company-idle-delay
  (corfu-auto-prefix 2)
  (corfu-quit-no-match 'separator)
  :init
  (global-corfu-mode)
  :config
  ;; Keep the muscle memory: C-<tab> triggers completion (was company-complete).
  ;; When the popup is showing, TAB completes; when it is not, TAB still runs
  ;; yas-expand as before.
  (global-set-key (kbd "C-<tab>") #'completion-at-point))

;; Cape supplies the capfs that stand in for the old `company-backends': dabbrev
;; (was company-dabbrev/-dabbrev-code), file (company-files), and keyword
;; (company-keywords).  The native capf -- including lsp -- is already on the
;; list.  The niche company backends (bbdb, semantic, cmake, gtags, etags,
;; oddmuse) are dropped; add their cape/capf equivalents if you miss one.
(use-package cape
  :ensure t
  :init
  (add-to-list 'completion-at-point-functions #'cape-dabbrev)
  (add-to-list 'completion-at-point-functions #'cape-file)
  (add-to-list 'completion-at-point-functions #'cape-keyword))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; AI completion (Copilot ghost text)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Complements corfu+lsp above, it does not replace it: lsp/corfu is the
;; always-on dropdown of REAL project symbols; Copilot is generative, multi-line
;; ghost text predicting the next span.  Copilot's accept keys live in
;; `copilot-completion-map', which is only live while a suggestion is on screen,
;; so they don't clash globally, and the display predicate hides the ghost text
;; whenever the corfu popup is up, so TAB is never ambiguous (C-<tab> triggers
;; `completion-at-point').
;;
;; One-time setup: Node >= 18 on PATH, then M-x copilot-install-server and
;; M-x copilot-login (needs a GitHub Copilot subscription).
;;
;; TO MOVE COMPLETION TO A LOCAL MODEL LATER (hobby GPU box, no cloud/subscription):
;; disable this block (so two completers don't run at once) and use minuet against
;; a local Ollama server, which speaks the OpenAI FIM API:
;;   (use-package minuet
;;     :ensure t
;;     ;; ghost text as you type, or bind minuet-complete-with-minibuffer for on-demand:
;;     :hook (prog-mode . minuet-auto-suggestion-mode)
;;     :bind (:map minuet-active-mode-map
;;                 ("M-<return>" . minuet-accept-suggestion)
;;                 ("M-e"        . minuet-accept-suggestion-line))
;;     :config
;;     (setq minuet-provider 'openai-fim-compatible)
;;     (plist-put minuet-openai-fim-compatible-options :end-point
;;                "http://<gpu-box>:11434/v1/completions")   ; the home Ollama box
;;     (plist-put minuet-openai-fim-compatible-options :name "Ollama")
;;     (plist-put minuet-openai-fim-compatible-options :api-key "TERM") ; Ollama ignores it
;;     (plist-put minuet-openai-fim-compatible-options :model "qwen2.5-coder:7b"))
;; minuet is provider-agnostic, so the same block can point at Claude instead
;; (:provider 'claude, key via (llm-api-key "anthropic.com")).  Copilot is the
;; better default until the local box is up: it is flat-rate and FIM-tuned,
;; whereas a chat model billed per token on every keystroke-trigger gets costly.

;; copilot needs track-changes >= 1.4, but Emacs 30 bundles only 1.2.  Pull the
;; GNU ELPA release explicitly so Elpaca's build shadows the built-in and copilot
;; below resolves its dependency.
(use-package track-changes
  :ensure t)

(use-package copilot
  :ensure t
  :hook (prog-mode . copilot-mode)
  :bind (:map copilot-completion-map
              ("<tab>"      . copilot-accept-completion)
              ("TAB"        . copilot-accept-completion)
              ("C-<return>" . copilot-accept-completion-by-word)
              ("M-<return>" . copilot-accept-completion-by-line))
  :config
  ;; corfu owns TAB while its popup is open; hide Copilot's ghost text then so
  ;; TAB accepts Copilot only when no corfu popup is showing.
  (add-to-list 'copilot-disable-display-predicates
               (lambda () (bound-and-true-p completion-in-region-mode))))

;; ;(require 'cedet)
;; ;(require 'cedet-global)
;; ;(require 'ede)
;; ;; (use-package semantic
;; ;;   :straight t)

(use-package yasnippet                  ; Snippets
  :ensure t
  :config
  (setq
   yas-verbosity 1                      ; No need to be so verbose
   yas-wrap-around-region t)
  (yas-reload-all)
  (yas-global-mode))

(use-package yasnippet-snippets         ; Collection of snippets
  :ensure t
  :config
  (yasnippet-snippets-initialize))

;; Surface snippet expansions in the corfu popup so they are never shadowed by
;; TAB.  In plain buffers yasnippet-capf rides along as a global capf; in lsp
;; buffers lsp's capf is exclusive and would hide snippets, so cape-capf-super
;; merges yasnippet INTO it -- snippet and LSP candidates then share one popup.
(use-package yasnippet-capf
  :ensure t
  :after (cape yasnippet)
  :init
  (add-to-list 'completion-at-point-functions #'yasnippet-capf t)
  :config
  (with-eval-after-load 'lsp-mode
    (defun my/lsp-completion-merge-yasnippet ()
      "Fold `yasnippet-capf' into lsp's exclusive capf via `cape-capf-super'."
      (when (memq #'lsp-completion-at-point completion-at-point-functions)
        (setq-local completion-at-point-functions
                    (cons (cape-capf-super #'lsp-completion-at-point
                                           #'yasnippet-capf)
                          (remq #'lsp-completion-at-point
                                completion-at-point-functions)))))
    (add-hook 'lsp-completion-mode-hook #'my/lsp-completion-merge-yasnippet)))

;; (use-package company-lsp
;;   :requires company
;;   :straight t
;;   :commands company-lsp
;;   :config
;;   (push 'company-lsp company-backends))

(use-package hydra
  :ensure t
  )

;; Multi-host terminal launcher (vterm/ansi-term + a C-c t hydra).  A local
;; package under lisp/term-launcher/.  Placed after hydra/vterm-reconnect so
;; those are on load-path when it eagerly requires them.  Overlays add hosts via
;; `(with-eval-after-load 'term-launcher ...)'.  See its README.
;; To extract to its own repo later, replace :ensure nil + :load-path with:
;;   :ensure (term-launcher :host github :repo "USER/term-launcher")
(use-package term-launcher
  :ensure nil
  :load-path (lambda () (list (expand-file-name "lisp/term-launcher" emacs-root)))
  :demand t)

;; (use-package helm
;;   :straight t
;;   :config
;;   (progn
;;     (global-set-key (kbd "M-x") 'helm-M-x)

;;     (global-set-key (kbd "C-c h") 'helm-command-prefix)
;;     (global-unset-key (kbd "C-x c"))

;;     (define-key helm-map (kbd "<tab>") 'helm-execute-persistent-action) ; rebind tab to run persistent action
;;     (define-key helm-map (kbd "C-i") 'helm-execute-persistent-action) ; make TAB work in terminal
;;     (define-key helm-map (kbd "C-z")  'helm-select-action) ; list actions using C-z

;;     (global-set-key (kbd "M-y") 'helm-show-kill-ring)
;;     (global-set-key (kbd "C-x b") 'helm-mini)
;;     (global-set-key (kbd "C-x C-f") 'helm-find-files)
;;     (setq helm-split-window-in-side-p           t ; open helm buffer inside current window, not occupy whole other window
;; 	  helm-move-to-line-cycle-in-source     t ; move to end or beginning of source when reaching top or bottom of source.
;; 	  helm-ff-search-library-in-sexp        t ; search for library in `require' and `declare-function' sexp.
;; 	  helm-scroll-amount                    8 ; scroll 8 lines other window using M-<next>/M-<prior>
;; 	  helm-ff-file-name-history-use-recentf t
;; 	  helm-echo-input-in-header-line t)

;;     (setq helm-autoresize-max-height 0)
;;     (setq helm-autoresize-min-height 20)
;;     (helm-autoresize-mode 1)

;;     (setq helm-M-x-fuzzy-match t)
;;     (setq helm-buffers-fuzzy-matching t
;; 	  helm-recentf-fuzzy-match    t)
;;     (setq helm-apropos-fuzzy-match t)
;;     (setq helm-semantic-fuzzy-match t
;; 	  helm-imenu-fuzzy-match    t)
;;     (when (executable-find "curl")
;;       (setq helm-google-suggest-use-curl-p t))
;;     (helm-mode 1)))

;; (use-package helm-ls-git
;;   :straight t)

;; (use-package helm-descbinds
;;   :straight t)

;; (use-package helm-lsp
;;   :straight t
;;   :commands helm-lsp-workspace-symbol)

;; (use-package graphviz-dot-mode
;;   :straight t
;;   :config
;;   (setq graphviz-dot-indent-width 2))

;; (use-package company-graphviz-dot)

(use-package transient
  :ensure t)

(use-package magit
  :ensure t
  :bind (("C-x g" . magit-status))
  :config
  ;; Remove sections that make remote network calls when in a TRAMP buffer.
  ;; These sections query the remote git server on every magit-status refresh
  ;; and are a major source of hangs over TRAMP.
  (defun my-magit-remove-remote-sections ()
    (when (and default-directory (file-remote-p default-directory))
      (remove-hook 'magit-status-sections-hook 'magit-insert-unpushed-to-pushremote t)
      (remove-hook 'magit-status-sections-hook 'magit-insert-unpulled-from-pushremote t)
      (remove-hook 'magit-status-sections-hook 'magit-insert-unpulled-from-upstream t)
      (remove-hook 'magit-status-sections-hook 'magit-insert-unpushed-to-upstream-or-recent t)))
  (add-hook 'magit-status-mode-hook #'my-magit-remove-remote-sections)
  (defun my-magit-auto-revert-mode-advice (orig-fun &rest args)
    (unless (and buffer-file-name (file-remote-p buffer-file-name))
      (apply orig-fun args)))
  (advice-add 'magit-turn-on-auto-revert-mode-if-desired
	      :around
	      #'my-magit-auto-revert-mode-advice))

(use-package magit-git-project
  ;; git-project's command tree as a Magit transient, on & in Magit.
  :after magit
  :ensure (:fetcher github :repo "greened/magit-git-project" :try-local t))

;; (use-package forge
;;   :straight t
;;   :after magit)

(use-package magit-todos
  :ensure t
  :after magit
  :config
  ;; magit-todos scans all tracked files for TODO/FIXME markers.
  ;; Over TRAMP this causes many remote file reads; disable it there.
  (defun my-magit-todos-inhibit-remote (orig-fun &rest args)
    (unless (and default-directory (file-remote-p default-directory))
      (apply orig-fun args)))
  (advice-add 'magit-todos-mode :around #'my-magit-todos-inhibit-remote))

(use-package github-review
  :ensure t
  )

(use-package magit-imerge
  :ensure t
  :after magit
  :config
  (define-key magit-mode-map (kbd "C-c C-i") 'magit-gitignore)
  (define-key magit-mode-map "i" 'magit-imerge))

(use-package gud
  :ensure nil
  :preface
  ;; Overlay-settable path to a project-specific gdb.  Overlays set this.
  (defvar my-gud-gdb-executable "gdb"
    "Path to the gdb executable used by `gud'.  Overlays override this.")
  :config
  ;; Use the (overlay-settable) project gdb with the GDB/MI interface.  This was
  ;; previously a no-op: it set a typo'd `gud-gud-gdb-command-name' and never
  ;; applied `my-gud-gdb-executable', so M-x gdb ran the system gdb regardless.
  (setq gud-gdb-command-name (concat my-gud-gdb-executable " -i=mi")))

(use-package vlf-setup
  :ensure vlf
  )

;; Added for windows support.
(when (eq window-system 'w32)
  (use-package bbdb-mua
    :ensure t
    )
  (use-package bbdb-gnus
    :ensure t
    ))

(use-package cl-lib
  :ensure nil
  )
(use-package smtpmail
  :ensure nil
  )
(use-package icalendar
  :ensure nil
  )

(use-package mm-decode
  :ensure nil
  :config
;; Support Outlook .ics attachments
;; From http://permalink.gmane.org/gmane.emacs.gnus.general/82734

(setq mm-inlined-types '())
(setq mm-inline-media-tests '())

;; Outline sometimes makes the message body an attachment.
(add-to-list 'mm-inlined-types "text/plain")
(add-to-list 'mm-inline-media-tests '("text/plain" mm-inline-text identity))
(add-to-list 'mm-automatic-display "text/plain")

(add-to-list 'mm-inlined-types "text/html")
(add-to-list 'mm-inline-media-tests '("text/html" mm-inline-text-html identity))
(add-to-list 'mm-automatic-display "text/html")

(add-to-list 'mm-inlined-types "text/calendar")
(add-to-list 'mm-inline-media-tests '("text/calendar" mm-inline-text-calendar identity))
(add-to-list 'mm-automatic-display "text/calendar")

;; (add-to-list 'mm-attachment-override-types "image/.*")

(defun format-text-calendar-for-display (element)
  "Format a text/calendar element parsed by icalendar--read-element into text"
  (let ((fields '(LOCATION ORGANIZER DESCRIPTION))
        (fieldformat "%-11s %s\n")
        (content "")
        (first-date "")
        (last-date "")
        (title ""))
    (dolist (event (icalendar--all-events element))
      (let* ((zone-map (icalendar--convert-all-timezones element))
             (dtstart-zone (icalendar--find-time-zone (icalendar--get-event-property-attributes event
'DTSTART) zone-map))
             (dtstart (icalendar--decode-isodatetime (icalendar--get-event-property event 'DTSTART) nil dtstart-zone))
             (dtend-zone (icalendar--find-time-zone (icalendar--get-event-property-attributes event 'DTEND) zone-map))
             (dtend   (icalendar--decode-isodatetime (icalendar--get-event-property event 'DTEND) nil dtend-zone))
             (datestring (concat (icalendar--datetime-to-iso-date dtstart "-") " "
                                 (icalendar--datetime-to-colontime dtstart) "-"
                                 (icalendar--datetime-to-colontime dtend))))
        (when (string-equal first-date "")
          (setq first-date datestring))
        (setq last-date datestring)
        (dolist (field fields)
          (let ((propertyvalue (mapconcat (lambda (property)
                                            (icalendar--convert-string-for-import property)
                                            (replace-regexp-in-string "\\\\n" "\n"
                                                                      (replace-regexp-in-string "^MAILTO:" "" property)))
                                          (icalendar--get-event-properties event field) " ")))
            (when (not (string-equal propertyvalue ""))
              (setq content (concat content (format fieldformat field (replace-regexp-in-string "\\\\ " "" propertyvalue)))))))))
    (setq content (replace-regexp-in-string "\n\n$" "" content))
    (setq title (if (string-equal first-date last-date) first-date (concat first-date " ... " last-date)))
    (list content title)))

(defun mm-inline-text-calendar (handle)
  (let ((text ""))
    (with-temp-buffer
      (mm-insert-part handle)
      (save-window-excursion
        (setq info (mapcar (lambda (s) (mm-decode-string s "utf-8"))
                           (format-text-calendar-for-display (icalendar--read-element nil nil))))))
    (let ((start (point)))
      (mm-insert-inline handle "\n")
      (mm-insert-inline handle (car info))
      (mm-insert-inline handle "\n")
      (goto-char start)
      (when (search-forward "DESCRIPTION " nil t)
        (replace-match "" nil t)
        (beginning-of-line)
        (fill-region (point) (point-max)))
      (boxquote-region start (point-max)))
    (boxquote-title (car (cdr info)))
    (mm-insert-inline handle "\n")))

  ;; Make sure HTML e-mail is readable on a dark background.
  (setq shr-color-visible-luminance-min 80))

(use-package smtpmail-multi
  :ensure t
  :init
;; Available SMTP accounts.  Populated by private overlays.
;;
;; Each component of smtp-accounts has the form
;;
;;  (protocol  "adres_matched_in_From_field@foo.com"  "protocol.foo.com"  "port"  "user@foo.com" "password" "key" "cert")
;;
;; where KEY and CERT are optional. Setting PASSWORD to NIL will make
;; SMTPMAIL-SEND-IT prompt for a password before sending every
;; message. (More secure, more bugging.)
(defvar smtp-accounts nil
  "SMTP accounts used by `change-smtp'.  Overlays populate this.")

;; Accounts and associations for smtpmail-multi.  Populated by overlays.
(defvar smtpmail-multi-accounts nil)
(defvar smtpmail-multi-associations nil)

;; Set up TLS for mail.
(setq starttls-use-gnutls t
      starttls-gnutls-program "gnutls-cli"
      starttls-extra-arguments `("--tofu"))

;; Default smtpmail.el configurations.  Identity (name/address) is set by
;; a private overlay.

;; (setq send-mail-function 'smtpmail-send-it
;;      message-send-mail-function 'smtpmail-send-it
(setq send-mail-function 'smtpmail-multi-send-it
      message-send-mail-function 'smtpmail-multi-send-it
      mail-from-style `angles
      smtpmail-debug-info t
      smtpmail-debug-verb t)

(defun set-smtp (mech address server port user password)
  "Set related SMTP variables for supplied parameters."
  (setq smtpmail-smtp-server server
	;smtp-server server
	smtpmail-smtp-service port
	smtpmail-auth-credentials (list (list server port user password))
;	smtpmail-auth-credentials (expand-file-name "~/.authinfo.gpg")
	smtpmail-auth-supported (list mech)
	smtpmail-starttls-credentials nil
        smtpmail-mail-address address)
  (message "Setting SMTP server to `%s:%s' as `%s' for user `%s'."
	   server port address user))

(defun set-smtp-ssl (address server port type user password  &optional key cert)
  "Set related SMTP and SSL variables for supplied parameters."
  (setq starttls-use-gnutls t
	starttls-gnutls-program "gnutls-cli"
	smtpmail-smtp-server server
	;smtp-server server
	smtpmail-smtp-service port
        smtpmail-debug-verb t
        smtpmail-debug-info t
        smtpmail-local-domain nil
        ;smtpmail-stream-type type
	smtpmail-auth-credentials (list (list server port user password))
;	smtpmail-auth-credentials (expand-file-name "~/.authinfo.gpg")
	smtpmail-starttls-credentials (list (list server port key cert))
;	smtpmail-starttls-credentials (expand-file-name "~/.authinfo.gpg")
        smtpmail-mail-address address)
  (message
   "Setting SMTP server to `%s:%s' as `%s' for user `%s'. (SSL enabled.)"
   server port address user))

(defun change-smtp ()
  "Change the SMTP server according to the current from line."
  (save-excursion
    (loop with from = (save-restriction
			(message-narrow-to-headers)
			(message-fetch-field "from"))
	  for (auth-mech address . auth-spec) in smtp-accounts
	  when (string-match address from)
	  do (cond
	      ((memq auth-mech '(cram-md5 plain login))
	       (return (apply 'set-smtp (cons auth-mech (cons address auth-spec)))))
	      ((eql auth-mech 'ssl)
	       (return (apply 'set-smtp-ssl (cons address auth-spec))))
	      (t (error "Unrecognized SMTP auth. mechanism: `%s'." auth-mech)))
	  finally (error "Cannot infer SMTP information."))))

  ;; Overlays extend mail config via `(with-eval-after-load 'mail ...)'.
  ;; The former mail.el satisfied that by being a file named mail.el; now
  ;; that it is gone, provide the `mail' marker explicitly (before overlays
  ;; load) so those hooks still fire.
  (provide 'mail))

;; (use-package doremi
;;   :straight t)
;; (use-package doremi-cmd
;;   :straight t)
;; (use-package doremi-frm
;;   :straight t)

;; (use-package icicle
;;   :straight t)

;; (use-package w3m
;;   :straight t
;;   :config
;;   ;;(require 'w3m)
;;   (autoload 'w3m-browse-url "w3m" "Ask a WWW browser to show a URL." t)
;;   ;; optional keyboard short-cut
;;   (global-set-key "\C-xm" 'browse-url-at-point)
;;   (setq w3m-use-cookies t))

(use-package alert
  :ensure t
  :config
  ;; Key on the OS, not `window-system', which is nil while a daemon starts.
  (cond
   ((eq system-type 'darwin)
    (setq my-alert-notifier 'osx-notifier))
   (t
    (setq my-alert-notifier 'notifications)))
  (setq alert-default-style my-alert-notifier))

(use-package epg
  :ensure nil
  :config
  ;; Prompt for GPG passphrases in the minibuffer via loopback when no external
  ;; pinentry can reach us (GUI emacs, or auth-source-pass decrypting a `pass'
  ;; entry).  Requires `allow-loopback-pinentry' in gpg-agent.conf.  External gpg
  ;; (pass/auth-source) uses pinentry-mac via `pinentry-program' there; we no
  ;; longer run the emacs-pinentry server, which could hang on a deleted buffer.
  ;;
  ;; A daemon is the one place loopback cannot work, because it asks `read-passwd'
  ;; for the passphrase and a frameless daemon has no minibuffer to ask in.  The
  ;; gpg child then waits on a `--command-fd' that never answers, and because the
  ;; server filter is single-threaded that one eval wedges every later client.
  ;; Leave the mode nil there so gpg falls back to `pinentry-program', which is
  ;; pinentry-mac and can put the prompt on screen itself.
  (setq epg-pinentry-mode (if (daemonp) nil 'loopback)))

;; Notify on mail.
;; (use-package gnus-desktop-notify
;;   :straight t)

;; (use-package org-alert
;;   :straight t
;;   :requires (org)
;;   :config
;;   (progn
;;     (org-alert-enable)))

;; (use-package org-super-agenda
;;   :straight t
;;   :requires (org))

;; (use-package ts
;;   :straight (ts :type git :repo "https://github.com/alphapapa/ts.el.git"))

;(use-package org-ql
;  :straight (org-ql :type git :repo "https://github.com/alphapapa/org-ql.git")
;  :requires (org))

;(use-package org-sidebar
;  :straight (org-ql :type git :repo "https://github.com/alphapapa/org-sidebar.git")
;  :requires (org))

;; (use-package calfw-gcal
;;   :straight t
;;   :config
;;   (require 'calfw-gcal))

;; (use-package calfw-org
;;   :straight t
;;   :requires (org)
;;   :config
;;   (require 'calfw-org))

;; (use-package calfw-cal
;;   :straight t
;;   :config
;;   (require 'calfw-cal))

;; (use-package calfw
;;   :straight t
;;   :config
;;   (require 'calfw)
;;   (require 'calfw-org)
;;   (setq cfw:org-overwrite-default-keybinding t)
;;   (require 'calfw-ical)  ;; For Google
;;   (require 'calfw-cal)   ;; For the defun

;;   (diary mycalendar ()
;;     (interactive)
;;     (cfw:open-calendar-buffer
;;      :contents-sources
;;      (list
;;       (cfw:org-create-source "Green")  ;; org schedule
;;       (cfw:cal-create-source "Orange") ;; diary
;;       )))
;;   (setq cfw:org-overwrite-default-keybinding t))

;; (use-package tex
;;   :straight auctex
;;   :defer t
;;   :config
;;   (setq TeX-auto-save t)
;;   (setq TeX-parse-self t))

;; (use-package excorporate
;;   :straight t
;;   :config
;;   (require 'excorporate)
;;   (progn
;;     (setq excorporate-configuration
;; 	  (quote
;; 	   ("user@example.com" . "https://outlook.office365.com/ews/exchange.asmx")))
;;     ;;enable the diary integration (i.e. write exchange calendar to
;;     ;;emacs diary file -> ~/.emacs.d/diary must exist)
;;     (excorporate-diary-enable)
;;     (defun ab/agenda-update-diary ()
;;       "call excorporate to update the diary for today"
;;       (exco-diary-diary-advice (calendar-current-date) (calendar-current-date) #'message "diary updated"))
;;     ;;update the diary every time the org agenda is refreshed
;;     (add-hook 'org-agenda-cleanup-fancy-diary-hook 'ab/agenda-update-diary)))

;; (use-package slime
;;   :straight t
;;   :config
;;   (progn
;;     (setq inferior-lisp-program "/usr/local/bin/sbcl")
;;     (setq slime-contribs '(slime-fancy))))

(use-package cask-mode
  :ensure t
  )

(use-package cask-package-toolset
  :ensure t
  )

(use-package buttercup
  :ensure t
  )

;; MAKES TRAMP HANG
;;
;; (use-package remote-emacsclient
;;   :straight (remote-emacsclient
;;              :type git :repo "https://github.com/habnabit/remote-emacsclient"))

;; Resolve LLM provider API keys from the Unix `pass' store.  A "local but
;; shareable" package (see lisp/llm-api-key/README.md): overlays populate
;; `llm-api-key-accounts' / `llm-api-key-default-account', and the gptel and
;; aidermacs blocks below call `llm-api-key'.  Demanded so those vars exist
;; before overlays `add-to-list' into them.
;; To extract it to its own repo later, replace the `:ensure nil' + `:load-path'
;; lines with:  :ensure (llm-api-key :host github :repo "USER/llm-api-key")
(use-package llm-api-key
  :ensure nil                           ; local package; do not let elpaca fetch
  :load-path (lambda () (list (expand-file-name "lisp/llm-api-key" emacs-root)))
  :demand t)

(use-package gptel
  :ensure t
  :bind
  ("C-c G l" . gptel)
  ("C-c G r" . gptel-rewrite)
  ("C-c G s" . my/gptel-model-switch)
  ("C-c G m" . gptel-menu)
  ;; Conversational send from inside the chat buffer: C-<return> sends the
  ;; prompt (like hitting Enter in the CLI), leaving RET for normal newlines.
  (:map gptel-mode-map ("C-<return>" . gptel-send))
  :config
  (setq gptel-api-key (llm-api-key "openai.com"))

  (setq my/gptel-gemini-backend
        (gptel-make-gemini
         "Gemini"
         :key (llm-api-key "google.com")
         :request-params '(:tools [(:google_search ())]
                                  :generationConfig (:thinkingConfig (:includeThoughts "false")))
         :stream t))

  (setq my/gptel-mistral-backend
        (gptel-make-openai
         "Mistral"
         :host "api.mistral.ai"
         :endpoint "/v1/chat/completions"
         :protocol "https"
         :stream t
         :models '("mistral-small")
         :key (llm-api-key "mistral.ai")))

  ;; Anthropic / Claude.  The account + pass entry for "anthropic.com" lives in
  ;; the private overlay alongside the other providers' `llm-api-key-accounts'.
  (setq my/gptel-claude-backend
        (gptel-make-anthropic
         "Claude"
         :key (llm-api-key "anthropic.com")
         :stream t))

  ;; Additional models offered by `my/gptel-model-switch'.  Overlays add
  ;; their provider's model symbols here.
  (defvar my/gptel-extra-models nil
    "Extra model symbols added to the `my/gptel-model-switch' menu.")

  ;; Alist mapping a model-name prefix to the gptel backend to use.
  ;; Overlays add (PREFIX . BACKEND) entries.
  (defvar my/gptel-backend-alist nil
    "Alist mapping a model-name prefix string to a gptel backend.")

  (defun my/gptel-model-switch ()
    "Switch the LLM provider."
    (interactive)
    (let ((selected (consult--read
                     (append
                      (list 'gemini-2.5-flash-preview-05-20
                            'gemini-2.5-pro-preview-06-05
                            'gpt-4o
                            'mistral-small)
                      my/gptel-extra-models)
                     :prompt "Switch gptel-model: "
                     :require-match t
                     :history 'my/gptel-model-switch)))
      (message "Switched gptel-model to '%s'" (intern selected))
      (setq gptel-model (intern selected))
      (setq gptel-backend
            (or (cdr (seq-find (lambda (pair)
                                 (string-prefix-p (car pair) selected))
                               my/gptel-backend-alist))
                (cond
                 ((string-prefix-p "gemini" selected) my/gptel-gemini-backend)
                 ((string-prefix-p "mistral" selected) my/gptel-mistral-backend)
                 (t gptel--openai))))))

  ;; Wire Claude into the model-switch via the extension points above: the
  ;; "claude" prefix routes to the Anthropic backend, and these model ids show
  ;; up in the picker.  Update the ids as new Claude models ship.
  (setq my/gptel-extra-models
        (append my/gptel-extra-models
                '(claude-sonnet-4-5-20250929 claude-opus-4-1-20250805)))
  (add-to-list 'my/gptel-backend-alist
               (cons "claude" my/gptel-claude-backend))

  ;; (setq gptel-model 'gemini-2.5-flash-preview-04-17)
  ;; (setq gptel-backend my/gptel-gemini-backend)

  (setq gptel-default-mode 'org-mode)
  (setq gptel-prompt-prefix-alist '((org-mode . "* ")))

  (setq gptel-log-level 'info))

(use-package aidermacs
  :ensure t
  :bind (("C-c e" . aidermacs-transient-menu))
  :config
  (setenv "OPENAI_API_KEY" (llm-api-key "openai.com"))
  (setenv "MISTRAL_API_KEY" (llm-api-key "mistral.ai"))
  (setenv "GEMINI_API_KEY" (llm-api-key "google.com"))
  ;; The default aider models (and any provider-specific API-key env vars)
  ;; are set by a private overlay.
  (setq aidermacs-backend 'vterm)
  (setq aidermacs-vterm-multiline-newline-key "C-<return>")
  (setq aidermacs-watch-files t)
  ;; Always add these files as read-only to all Aidermacs sessions
  ;; For files that exists outside the project directory
  (setq aidermacs-global-read-only-files '("~/.aider/AI_RULES.md"))
  ;; For files that exists within the project directory
  (setq aidermacs-project-read-only-files '("CONVENTIONS.md" "README.md"))
  ;; Kill the Aider buffer when exiting the session
  (setq aidermacs-exit-kills-buffer t)
  (setq aidermacs-default-chat-mode 'architect))

;; claude-code.el
(use-package eat
  :ensure t)

(use-package inheritenv
  :ensure (:fetcher github :repo "purcell/inheritenv" :branch "main"))

(use-package monet
  :ensure (:fetcher github :repo "stevemolitor/monet" :branch "main"))

(use-package claude-code
  :ensure (:fetcher github :repo "stevemolitor/claude-code.el" :branch "main")
  :bind-keymap
  ("C-c C" . claude-code-command-map) ;; or your preferred key
  ;; Optionally define a repeat map so that "M" will cycle thru Claude auto-accept/plan/confirm modes after invoking claude-code-cycle-mode / C-c M.
  :bind
  (:repeat-map my-claude-code-map ("M" . claude-code-cycle-mode))
  :config
  ;; Monet is the VS-Code-like MCP bridge for claude-code.el: it lets the CLI see
  ;; this Emacs -- open files, current selection, xref/LSP, project -- and pushes
  ;; its edits through ediff.  This is the same "IDE integration" as
  ;; claude-code-ide.el, so we enable it here rather than adding that package.
  (add-hook 'claude-code-process-environment-functions #'monet-start-server-function)
  (monet-mode 1)
  (setq claude-code-terminal-backend 'vterm)
  (claude-code-mode))
(use-package project
  ;; project.el is built-in, so tell elpaca to ignore it
  :elpaca nil
  ;; Optional: Add any initial settings
  :init
  (setq project-vc-system 'git) ;; Use git for version control detection
  ;; Optional: Define custom keybindings
  :config
  ;;(define-key project-prefix-map (kbd "C-f") 'project-find-file)
  ;;(define-key project-prefix-map (kbd "C-d") 'project-find-dir)
  ;;(define-key project-prefix-map (kbd "C-k") 'project-kill-buffers)
  ;; project.el binds to C-x p by default
  ;; Use the built-in commands like C-x p f to find a file in the project
  (setq project-vc-extra-root-markers '("Cargo.toml"
                                        "package.json"
                                        "pyproject.toml"))
  (defun alc-project-try-vc-subproject (orig-fun &rest args)
    "Advice for `project-try-vc'.

When using `project-vc-extra-root-markers' to teach project.el
about subprojects within a monorepo, `project-try-vc'
successfully finds the subject's root but fails to detect the
backend. But by calling `vc-responsible-backend' on the found
root, we can fill in the blanks.

As a result, commands like `project-find-file' now respect the
parent repo's .gitignore file even when being run from within a
subproject."
    (let* ((res (apply orig-fun args))
           (dir (nth 2 res))
           (backend (or (nth 1 res)
                        (ignore-errors (vc-responsible-backend dir)))))
      (if dir
          `(vc ,backend ,dir))))

  (advice-add 'project-try-vc :around #'alc-project-try-vc-subproject)
  )

(use-package quite
  ;; Deliberately NO :branch.  With a local `:try-local' checkout, omitting
  ;; :branch means elpaca's `elpaca-git--checkout-ref' sees a nil target and
  ;; runs no `git checkout' at all, so it uses the working tree as-is and never
  ;; resets in-progress/unpushed work.  (A `:branch' would make elpaca run
  ;; `checkout -B <branch> --track origin/<branch>', which resets the branch.)
  ;; On a machine without the local checkout, elpaca clones github's default branch.
  :ensure (:fetcher github :repo "greened/quite" :try-local t)
  :config
  ;; The generic build-composition machinery now lives in the quite package
  ;; (`quite-define-project' and friends).  What remains here is the shared
  ;; build vocabulary the per-project hydras consume (they are defined in
  ;; overlays, which call `quite-define-project'), plus the prefix under which
  ;; the resulting commands are reachable.
  (setq configure-key "f")
  (setq build-key "b")
  (setq install-key "i")
  (setq check-key "k")
  (setq benchmark-key "m")
  (setq bic-key "q")

  (setq command-plist-list
        `((:name "configure" :command "configure" :key ,configure-key)
          (:name "build" :command "build" :key ,build-key)
          (:name "check" :command "check" :key ,check-key)
          (:name "install" :command "install" :key ,install-key)
          (:name "benchmark" :command "benchmark" :key ,benchmark-key)
          (:name "bic" :command "bic" :key ,bic-key)))

  (setq git-be-name "be")

  ;; Prefixes: the list ORDER is the prefix-argument (C-u) dispatch index --
  ;; element 0 runs with no prefix, element 1 with one C-u, and so on.
  (setq prefix-plist-list '("devrel" "devdbg"))

  (setq transform-plist-list '((:name "local" :func identity)
                               (:name "cluster" :func upcase)))

  ;; Abbreviations for hydra head labels (applied in order).
  (setq quite-flavor-abbreviations
        '(("all-llvm-build" . "le") ("all-" . "") ("up" . "u") ("dbg" . "d")
          ("rel" . "r") ("dev" . "d") ("cluster" . "cl") ("local" . "lo")))

  ;; Reach the project build commands (populated by overlays via
  ;; `quite-define-project') under this prefix.
  (global-set-key (kbd "C-c q") quite-command-map))

;; Central alias->person map.  ONE source of truth keyed by a short alias, each
;; entry carrying display/group plus a per-service id sub-map (:ids).  Adding a
;; service later is another key under :ids + one line in `my/project-people'.
;; Real entries are work-specific -- set `my/people' in a private overlay (then
;; call `my/project-people'), rather than committing colleague ids to the public
;; base:
;;
;;   (setq my/people
;;         '(("sasha" :display "Sasha Ivanov" :group "compiler"
;;                    :ids ((github . "alice") (confluence . "557058:abc-123")))))
;;   (my/project-people)
(defvar my/people nil
  "Alist of ALIAS -> (:display :group :ids ((SERVICE . ID)...)).
The single source for per-person data; each package consumes a narrow
projection built by `my/project-people'.")

(defun my/project-people ()
  "Refresh `prevue-people'/`gazette-people' from `my/people'.
prevue (and gaffer, via prevue) wants alias->(:login :display :group) keyed on
the GitHub id; gazette wants alias->(:display :confluence :group) keyed on the
Confluence account id.  Idempotent -- safe to re-run after an overlay sets
`my/people'."
  (when (boundp 'prevue-people)
    (setq prevue-people
          (mapcar (lambda (p)
                    (cons (car p)
                          (list :login   (alist-get 'github (plist-get (cdr p) :ids))
                                :display (plist-get (cdr p) :display)
                                :group   (plist-get (cdr p) :group))))
                  my/people)))
  (when (boundp 'gazette-people)
    (setq gazette-people
          (mapcar (lambda (p)
                    (cons (car p)
                          (list :display    (plist-get (cdr p) :display)
                                :confluence (alist-get 'confluence (plist-get (cdr p) :ids))
                                :group      (plist-get (cdr p) :group))))
                  my/people))))

;; Library for hosting MCP servers INSIDE this Emacs.  It backs the optional
;; in-Emacs MCP adapters shipped with prevue/gaffer/gazette (prevue-mcp.el
;; etc.), which register their tools against a running Emacs daemon reached
;; through the forwarded ~/.ssh/emacs-server socket -- so an agent's tool call
;; runs in-process where the package state lives, with no separate Python shim.
;; Deferred: it is loaded on demand when an adapter's autoloaded
;; `*-mcp-register' entry point (called by the stdio bridge) requires it.
(use-package mcp-server-lib
  :ensure (:host github :repo "laurynas-biveinis/mcp-server-lib.el")
  :defer t)

(use-package prevue
  ;; GitHub PR review queue and ediff/unified/panel review modes.  No :branch
  ;; (see quite above): a local :try-local checkout under ~/projects is used
  ;; as-is; on a machine without it, elpaca clones the default branch.  ghub
  ;; is pulled automatically from prevue's Package-Requires.
  :ensure (:fetcher github :repo "greened/prevue" :try-local t)
  ;; Load eagerly: the MCP server calls prevue-*-json entrypoints directly,
  ;; and those aren't autoloaded, so :bind-keymap alone leaves them void until
  ;; the C-c p prefix is first used.
  :demand t
  :bind-keymap ("C-c p" . prevue-command-map)
  ;; threads sidebar splits horizontally (below the review), not to the right;
  ;; drop needs-rereview PRs whose only new activity is discussion (empty diff)
  :custom ((prevue-threads-side 'below)
           (prevue-drop-empty-rereview t))
  ;; Project the central `my/people' map into prevue's reviewer-candidate view
  ;; (also feeds gaffer's PR-open picker via the adapter).
  :config (my/project-people))

(use-package gaffer
  ;; Orchestrates PR/change work across prevue + a build/test backend +
  ;; magit.  Local :try-local checkout under ~/projects, like prevue/quite.
  :ensure (:fetcher github :repo "greened/gaffer" :try-local t)
  ;; Load eagerly: like prevue, the MCP server calls gaffer entrypoints
  ;; directly, so :bind-keymap alone would leave them void on a cold Emacs.
  :demand t
  :bind-keymap ("C-c g" . gaffer-command-map)
  ;; Reconnect a dropped TRAMP host after a no-prompt ssh check, instead of
  ;; refusing every MCP call until a file on the host is opened by hand.
  :custom ((gaffer-connect-refused-hosts t)))

(use-package gazette
  ;; Weekly status report: assemble from Jira + GitHub, edit as org, render to
  ;; Confluence/Markdown/Slack/plain, publish to Confluence.  Local :try-local
  ;; checkout under ~/projects, like prevue/gaffer/quite; ghub is pulled from
  ;; gazette's Package-Requires.  Work-specific settings (logins, Atlassian
  ;; site/email, page ids, JQL) live in an overlay's
  ;; `(with-eval-after-load 'gazette ...)'.  No MCP entrypoints, so deferred
  ;; loading via the C-c z prefix is fine.
  :ensure (:fetcher github :repo "greened/gazette" :try-local t)
  :bind-keymap ("C-c z" . gazette-command-map)
  ;; Project the central `my/people' map into gazette's @alias->Confluence view.
  :config (my/project-people))

(use-package tokenomics
  ;; Claude Code token cost by any field, from `tokenomics web --json'.
  ;; Local :try-local checkout under ~/projects, like gazette. The package
  ;; lives in the repo's emacs/ dir. Where the transcripts live is
  ;; per-machine, so an overlay sets `tokenomics-command'.
  :ensure (:fetcher github :repo "greened/tokenomics" :try-local t
           :files ("emacs/tokenomics.el"))
  :commands tokenomics)

;; Slack.  This is the generic, workspace-agnostic setup -- install, settings,
;; the README keybindings, and auto-start -- so Slack is usable regardless of
;; which overlays are active (work or personal).  Each workspace's
;; `slack-register-team' lives in an overlay, hooked via
;; `(with-eval-after-load 'slack ...)' (see the work overlay).
(use-package slack
  :ensure (slack :host github :repo "yuya373/emacs-slack")
  ;; `:bind' would flip this to deferred loading; `:demand' keeps it eager so
  ;; `:config' (the auto-start hook) runs at init, and an overlay's
  ;; `with-eval-after-load' team registration fires.
  :demand t
  :init
  (setq slack-buffer-emojify t)
  (setq slack-prefer-current-team t)
  ;; nil: don't auto-create a room's buffer on notify -- creating a message
  ;; buffer marks the room read (conversations.mark to latest), silently
  ;; consuming unreads on high-traffic channels.  Rooms stay unread until opened.
  (setq slack-buffer-create-on-notify nil)
  :bind (("C-c S K" . slack-stop)
         ("C-c S c" . slack-select-rooms)
         ("C-c S u" . slack-select-unread-rooms)
         ("C-c S U" . slack-user-select)
         ("C-c S s" . slack-search-from-messages)
         ("C-c S J" . slack-jump-to-browser)
         ("C-c S j" . slack-jump-to-app)
         ("C-c S e" . my/slack-insert-emoji)
         ("C-c S i" . my/slack-insert-emoji)
         ("C-c S E" . slack-message-edit)
         ("C-c S r" . slack-message-add-reaction)
         ("C-c S t" . slack-thread-show-or-create)
         ("C-c S g" . slack-message-redisplay)
         ("C-c S G" . slack-conversations-list-update-quick)
         ("C-c S q" . slack-quote-and-reply)
         ("C-c S Q" . slack-quote-and-reply-with-link)
         (:map slack-mode-map
               ("@" . slack-message-embed-mention)
               ("#" . slack-message-embed-channel))
         (:map slack-thread-message-buffer-mode-map
               ("C-c '" . slack-message-write-another-buffer)
               ("@" . slack-message-embed-mention)
               ("#" . slack-message-embed-channel))
         (:map slack-message-buffer-mode-map
               ("C-c '" . slack-message-write-another-buffer))
         (:map slack-message-compose-buffer-mode-map
               ("C-c '" . slack-message-send-from-buffer)))
  :config
  ;; A fuller emoji inserter than the built-in `slack-insert-emoji', which only
  ;; offers a partial list.  Complete over ALL of `slack-emoji-all' (standard +
  ;; this workspace's custom emoji).  Bound to `C-c S e' and `C-c S i' above,
  ;; replacing the built-in on `C-c S e' (still reachable via `M-x').
  (defun my/slack-insert-emoji (name)
    "Read an emoji NAME with completion and insert its `:NAME:' shortcode.
Completes over every emoji in `slack-emoji-all' (the standard set plus this
workspace's custom emoji), so the full set is reachable, unlike the built-in
`slack-insert-emoji'.  Inserts at point in the message being composed."
    (interactive
     (list (completing-read
            "Emoji: "
            (mapcar #'symbol-name (seq-filter #'symbolp slack-emoji-all))
            nil t)))
    (insert (if (string-suffix-p ":" name) name (concat name ":"))))
  ;; Teams are registered by overlays; start whatever is registered once init
  ;; settles.  Deferred via an idle timer so the token's gpg/pinentry can
  ;; display in a live UI rather than blocking init.
  (add-hook 'elpaca-after-init-hook
            (lambda () (run-with-idle-timer 1 nil #'slack-start))))

(elpaca-wait)
