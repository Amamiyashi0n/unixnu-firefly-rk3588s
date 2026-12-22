# SPDX-License-Identifier: BSD-2-Clause-Patent
# Firefly ROC-RK3588S-PC — Bare-Metal macOS Sequoia 15.8.3 (24H241) Modular Toolkit
# Standing Rules:
#   1. Zero Manual Physical Resets (尽量不要我进行手动重启操作)
#   2. Strict Repository File Hygiene (注意进行仓库文件的管理，不要东西乱放)

SHELL := /usr/bin/env bash
.PHONY: help doctor status build-userland build-core pack flash heal-adb net-start net-bench verify verify-core verify-full prune clean sync-check

help:
	@./firefly.sh help

doctor:
	@./firefly.sh doctor

status:
	@./firefly.sh status

build-userland:
	@./firefly.sh build-userland $(or $(TARGET),all)

build-core:
	@./firefly.sh build-userland core

pack:
	@./firefly.sh pack $(PROBE)

flash:
	@./firefly.sh flash $(IMG)

heal-adb:
	@./firefly.sh heal-adb

net-start:
	@./firefly.sh net --start

net-bench:
	@./firefly.sh net --bench

verify:
	@./firefly.sh verify --quick

verify-core:
	@./firefly.sh verify --core

verify-full:
	@./firefly.sh verify --full

prune:
	@./firefly.sh prune

clean:
	@./firefly.sh prune

sync-check:
	@./firefly.sh sync-git --check
