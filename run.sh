#!/usr/bin/env bash

set -e

cd $(dirname "$0")

# show CELLRV32 version
VERSION_FILE=cellrv32/rtl/core/packages/cellrv32_package.svh
ver=$(sed -n "s/.*hw_version_c *= *32'h\([0-9a-fA-F_]*\).*/\1/p" "$VERSION_FILE" 2>/dev/null | head -n 1 | tr -d '_' || true)
echo "CELLRV32 Version: ${ver:-unknown (hw_version_c not found in $VERSION_FILE)}"
echo ""
sleep 2

# run riscof
riscof run --config=config.ini \
           --suite=riscv-arch-test/riscv-test-suite/ \
           --env=riscv-arch-test/riscv-test-suite/env \
           --no-browser

# check report - run successful?
if grep -rniq riscof_work/report.html -e '>0failed<'
then
  echo "Test successful!"
  exit 0
else
  echo "Test FAILED!"
  exit 1
fi
