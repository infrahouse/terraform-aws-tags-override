.DEFAULT_GOAL := help

define PRINT_HELP_PYSCRIPT
import re, sys

for line in sys.stdin:
    match = re.match(r'^([a-zA-Z_-]+):.*?## (.*)$$', line)
    if match:
        target, help = match.groups()
        print("%-40s %s" % (target, help))
endef
export PRINT_HELP_PYSCRIPT

help: install-hooks
	@python -c "$$PRINT_HELP_PYSCRIPT" < Makefile

.PHONY: install-hooks
install-hooks:  ## Install repo hooks
	@echo "Checking and installing hooks"
	@test -d .git/hooks || (echo "Looks like you are not in a Git repo" ; exit 1)
	@test -L .git/hooks/pre-commit || ln -fs ../../hooks/pre-commit .git/hooks/pre-commit
	@chmod +x .git/hooks/pre-commit


.PHONY: test
test:  ## Run tests on the module
	pytest -xvvs tests/


.PHONY: bootstrap
bootstrap: ## bootstrap the development environment
	pip install -U "pip ~= 23.1"
	pip install -U "setuptools ~= 68.0"
	pip install -r requirements.txt

.PHONY: clean
clean: ## clean the repo from cruft
	rm -rf .pytest_cache $(TFLINT_DIR)
	find . -name '.terraform' -exec rm -fr {} +

.PHONY: fmt
fmt: format

.PHONY: format
format:  ## Use terraform fmt to format all files in the repo
	@echo "Formatting terraform files"
	terraform fmt -recursive
	black tests

# tflint, pinned to a release. `make lint` downloads the release's zip for this machine's OS and architecture into
# .tflint/ (git-ignored), checks it against the SHA-256 written below, and runs tflint from there: no sudo, nothing
# written outside the working copy. The SHA-256s are copied by hand whenever TFLINT_VERSION changes, never fetched
# with the zip: from the release's checksums.txt, or from each asset's `digest` in GitHub's releases API
# (GET repos/terraform-linters/tflint/releases/tags/v<version>; 0.66.0's release is immutable):
# https://github.com/terraform-linters/tflint/releases/tag/v$(TFLINT_VERSION)
TFLINT_VERSION := 0.66.0
TFLINT_SHA256_linux_amd64 := 22be11cadc25cd02401e94c0ccc91aa63467debb8485c2a755d98f4c0a9d1e2e
TFLINT_SHA256_linux_arm64 := 1105a0a5ddee7cdac7957a3475571a946b839192ea1bc0c722c6c4686001067e
TFLINT_SHA256_darwin_amd64 := e2d98b60adb2602a252ee9efb036e237edf13c8fda91f4d513d3357e1a01a889
TFLINT_SHA256_darwin_arm64 := 859b26af07ead7e65cee7eec9d050b2e2571dc28395b7a39191cae088cd67803

TFLINT_DIR := .tflint
TFLINT := $(TFLINT_DIR)/$(TFLINT_VERSION)/tflint
TFLINT_OS := $(shell uname -s | tr '[:upper:]' '[:lower:]')
TFLINT_ARCH := $(shell uname -m | sed -e 's/^x86_64$$/amd64/' -e 's/^aarch64$$/arm64/')
TFLINT_PLATFORM := $(TFLINT_OS)_$(TFLINT_ARCH)
TFLINT_SHA256 := $(TFLINT_SHA256_$(TFLINT_PLATFORM))
TFLINT_RELEASES := https://github.com/terraform-linters/tflint/releases/download
TFLINT_URL := $(TFLINT_RELEASES)/v$(TFLINT_VERSION)/tflint_$(TFLINT_PLATFORM).zip

# The zip is downloaded and unpacked in a temporary directory under .tflint/, and the binary moved into place only
# after its SHA-256 matched, so an interrupted or failed download leaves nothing that make would take as installed.
# python3 -I -B unpacks it: Python is there for `make bootstrap` anyway, and -B writes no bytecode outside the
# working copy.
$(TFLINT):
	@if [ -z "$(TFLINT_SHA256)" ]; then \
		echo "No tflint SHA-256 for $(TFLINT_PLATFORM) in the Makefile" >&2; \
		exit 1; \
	fi
	@mkdir -p "$(TFLINT_DIR)"
	@set -eu; \
	download=$$(mktemp -d "$(TFLINT_DIR)/download.XXXXXX"); \
	trap 'rm -rf -- "$$download"' EXIT; \
	echo "Downloading $(TFLINT_URL)"; \
	curl --fail --silent --show-error --location --proto '=https' --retry 3 \
		--output "$$download/tflint.zip" "$(TFLINT_URL)"; \
	if command -v sha256sum >/dev/null 2>&1; then \
		actual=$$(sha256sum "$$download/tflint.zip" | cut -d ' ' -f 1); \
	else \
		actual=$$(shasum -a 256 "$$download/tflint.zip" | cut -d ' ' -f 1); \
	fi; \
	if [ "$$actual" != "$(TFLINT_SHA256)" ]; then \
		echo "tflint_$(TFLINT_PLATFORM).zip has SHA-256 $$actual, the Makefile expects $(TFLINT_SHA256)" >&2; \
		exit 1; \
	fi; \
	echo "SHA-256 $$actual matches"; \
	python3 -I -B -m zipfile -e "$$download/tflint.zip" "$$download/unpacked"; \
	chmod 0755 "$$download/unpacked/tflint"; \
	mkdir -p "$(dir $(TFLINT))"; \
	mv -f "$$download/unpacked/tflint" "$(TFLINT)"; \
	echo "Installed $(TFLINT)"

.PHONY: install-tflint
install-tflint: $(TFLINT)  ## Download the pinned tflint into .tflint/ and check its SHA-256
	@$(TFLINT) --version

.PHONY: lint
lint: $(TFLINT)  ## Lint the module
	@echo "Check code style"
	black --check tests
	terraform fmt -check
	$(TFLINT)

define BROWSER_PYSCRIPT
import os, webbrowser, sys

from urllib.request import pathname2url

webbrowser.open("file://" + pathname2url(os.path.abspath(sys.argv[1])))
endef
export BROWSER_PYSCRIPT

BROWSER := python -c "$$BROWSER_PYSCRIPT"

.PHONY: docs
docs: ## generate Sphinx HTML documentation, including API docs
	$(MAKE) -C docs clean
	$(MAKE) -C docs html
	$(BROWSER) docs/_build/html/index.html
