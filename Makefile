# make check = the local CI gate (q-ci): every check in one command.
.PHONY: check deps
check:
	python3 scripts/check-deps.py
	bash quickshell/scripts/check-all.sh
deps:
	python3 scripts/check-deps.py
