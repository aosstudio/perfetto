PYTHON ?= python3
export PYTHONPATH := $(abspath build-common/python)
export PYTHONDONTWRITEBYTECODE := 1

.PHONY: check build verify
check: check-scripts
check-scripts: export MYPYPATH := $(PYTHONPATH)
include build-common/mk/check.mk

build:
	$(PYTHON) scripts/prepare.py
	bash scripts/build.sh "$(HOST)"
	$(PYTHON) scripts/package.py build "$(HOST)"

verify:
	$(PYTHON) scripts/package.py verify "$(HOST)"
