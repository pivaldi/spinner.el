# Run `make' (or `make all') to byte-compile and test.
# Override the Emacs binary with e.g. `make test EMACS=emacs-29'.

EMACS ?= emacs

SRC   := spinner.el
TESTS := spinner-test.el
ELC   := $(SRC:.el=.elc) $(TESTS:.el=.elc)

BATCH := $(EMACS) -Q --batch -L .

.PHONY: all test compile checkdoc clean

all: compile test

## Run the ERT test suite headless.
test:
	$(BATCH) -l ert -l $(TESTS) -f ert-run-tests-batch-and-exit

## Byte-compile the library (warnings are errors), then the tests.
compile:
	$(BATCH) --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile $(SRC)
	$(BATCH) -f batch-byte-compile $(TESTS)

## Report docstring/style issues (informational; does not fail the build).
checkdoc:
	$(BATCH) --eval '(checkdoc-file "$(SRC)")'

## Remove byte-compiled output.
clean:
	rm -f $(ELC)
