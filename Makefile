## Makefile

all:

REPO_USER    := conao3
PACKAGE_NAME := fzf-posframe
REPO_NAME    := fzf-posframe.el

EMACS        ?= emacs
OFFLINE      ?= 0
ELISP_FILES  := $(PACKAGE_NAME).el $(PACKAGE_NAME)-tests.el

ifeq ($(OFFLINE),1)
BATCH_EMACS  := $(EMACS) -Q --batch -L .
else
BATCH_EMACS  := keg exec $(EMACS) --batch -L .
endif

##################################################

.PHONY: all help build test lint clean

all: help

help:
	$(info )
	$(info Commands)
	$(info ========)
	$(info   - make          # Show this help)
	$(info   - make build    # Compile Elisp files)
	$(info   - make test     # Compile Elisp files and test $(PACKAGE_NAME))
	$(info   - make lint     # Lint Elisp files)
	$(info )
	$(info Cleaning)
	$(info ========)
	$(info   - make clean    # Clean compiled files)
	$(info )
	$(info Set OFFLINE=1 to use preinstalled dependencies instead of keg)
	$(info See https://github.com/$(REPO_USER)/$(REPO_NAME)#contribution)
	$(info )

##############################

ifeq ($(OFFLINE),1)
build:
	$(BATCH_EMACS) --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile $(ELISP_FILES)

lint: build
	$(BATCH_EMACS) -l checkdoc --eval '(progn (mapc (function checkdoc-file) command-line-args-left) (kill-emacs (if (get-buffer "*Warnings*") 1 0)))' $(ELISP_FILES)

clean:
	$(RM) $(ELISP_FILES:.el=.elc)
else
build:
	keg build

lint:
	keg lint

clean:
	keg clean
endif

test: build
	$(BATCH_EMACS) -l $(PACKAGE_NAME)-tests -f ert-run-tests-batch-and-exit
