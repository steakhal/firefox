#!/bin/bash

set -euo pipefail

# We need the source of my custom llvm-project for the `direct-overriders-merger.py` script.
# Custom llvm-project: https://github.com/steakhal/llvm-project at devirtualize-for-each-overrider
# Built CodeChecker (I was using v6.26.1)

echo "Variables:"
echo "  CODECHECKER_DIR: ${CODECHECKER_DIR}"
echo "  LLVM_PROJECT_DIR: ${LLVM_PROJECT_DIR}"
echo "  CLANG_BIN_DIR: ${CLANG_BIN_DIR}"

# Activate CodeChecker
source "${CODECHECKER_DIR}/venv/bin/activate"
export PATH="${CODECHECKER_DIR}/build/CodeChecker/bin:$PATH"

# Remove previous build artifacts
rm -rf report collect-dir saargs-for-collect.txt saargs-for-analyze.txt collect.log analyze.log
fd -HI ".*direct-overriders$" --exec rm -f "{}"

# We already have the compile commands.
head netwerk-dns.json

# Build the .inc generated files that are used by this build target.
make -C obj-firefox/netwerk -j $(nproc)

# Enable the metadata collection.
echo "-Xclang -fanalyzer-emit-direct-overriders" > saargs-for-collect.txt

# Use our special clang for the analysis.
export CC_ANALYZERS_FROM_PATH=1
export CC_ANALYZER_BIN="clangsa:${CLANG_BIN_DIR}/clang"

# Dump the ASTs and collect the direct overriders.
CodeChecker analyze netwerk-dns.json \
  --ctu-collect \
  --ctu-ast-mode load-from-pch \
  --analyzers clangsa \
  --saargs saargs-for-collect.txt \
  --verbose debug_analyzer \
  --output collect-dir \
  2>&1 | tee collect.log

cat > saargs-for-analyze.txt <<EOF
-Xclang -analyzer-config -Xclang direct-overriders-file=$PWD/collect-dir/overriders.txt
-Xclang -analyzer-checker=debug.ExprInspection,debug.TaintTest
EOF

# Merge the direct overriders into a single file.
python "${LLVM_PROJECT_DIR}/clang/utils/analyzer/direct-overriders-merger.py" \
    . collect-dir/overriders.txt
cat collect-dir/overriders.txt

# Run the analysis with the collected ASTs and the merged direct overriders.
! CodeChecker analyze netwerk-dns.json \
  --ctu-analyze \
  --ctu-ast-mode load-from-pch \
  --analyzers clangsa \
  --verbose debug_analyzer \
  --output collect-dir \
  2>&1 | tee analyze.log

# Convert the collected results to HTML.
! CodeChecker parse collect-dir \
  --export html \
  --output report \
  --verbose debug

firefox report/index.html &
