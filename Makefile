# make check = the local CI gate (q-ci): every check in one command.
.PHONY: check deps test lint lint-bootstrap
check:
	python3 scripts/check-deps.py
	bash scripts/check-all.sh
test:
	bash scripts/run-tests.sh
lint:
	python3 -I scripts/lint_gates.py
lint-bootstrap:
	bash scripts/lint-bootstrap.sh
deps:
	python3 scripts/check-deps.py
