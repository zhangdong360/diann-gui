#!/usr/bin/env bash
# release-check.sh — 打 tag 前的最小闸门 (v1.20.1)
#
# 背景: v1.18-v1.20 三个版本跳过了 CI, 其中一类问题 (rc=137 判超时、
# EXEC_BACKEND 静默本地执行) 本来会被测试拦住。这个脚本只是把已有检查
# 串起来, 不新增检查项。
#
# 用法: bash tests/release-check.sh   (在仓库根目录)
set -euo pipefail
# 无论从哪里调用都先回到仓库根目录 (从 ~ 直接跑会报 "No test files found")
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# 测试 helper.R 用 library(diann.gui) 加载的是「已安装」的包, 不是源码树。
# 不先安装当前工作树就会测到机器上残留的旧版本 (v1.20.1 实测: 旧包导致
# 两个已修复用例假失败), 因此先装进隔离临时库并优先放入 R_LIBS。
echo '== 0/4 安装当前工作树到隔离临时库 =='
LIB="$(mktemp -d "${TMPDIR:-/tmp}/diann-release-lib.XXXXXX")"
trap 'rm -rf "$LIB"' EXIT
R CMD INSTALL --no-multiarch -l "$LIB" . >/dev/null
export R_LIBS="$LIB${R_LIBS:+:$R_LIBS}"
echo "     loaded: $(Rscript -e 'cat(find.package("diann.gui"))')"

echo '== 1/4 R 单元测试 =='
Rscript -e 'testthat::test_dir("tests/testthat", stop_on_failure = TRUE)'

echo '== 2/4 Python 单元测试 (含合成标识闸门自证) =='
python3 -m unittest discover -s tests/python -v

echo '== 3/4 合成标识闸门 =='
python3 tests/check_synthetic_ids.py

echo '== 4/4 R CMD check (只允许 WARNING, 不允许 ERROR) =='
R CMD build --no-build-vignettes .
R CMD check --no-manual --no-build-vignettes diann.gui_*.tar.gz || true
LOG="$(ls -d diann.gui.Rcheck)/00check.log"
if grep -qE '^Status:.*ERROR' "$LOG"; then echo 'R CMD check 有 ERROR'; exit 1; fi

echo '全部通过。'
