#!/usr/bin/env bash
# Decide whether an HDK XSIM log is a real pass of cl_proofchip_base_test.
# "*** TEST PASSED ***" alone is not enough: the HDK template has a test of the
# same name that checks nothing and prints it too. So the log must also show
# the results that fib produced on the core.
# Usage: check-xsim-log.sh <xsim log>
set -euo pipefail
[ $# = 1 ] && [ -r "$1" ] || { echo "usage: $0 <xsim log>" >&2; exit 2; }

bad=0
for want in '\*\*\* TEST PASSED \*\*\*' ' Detected +0 errors' \
            ': fib A0 += 359945$' ': fib cycles += 2039$' ': fib retired += 349$'; do
    grep -qE -- "$want" "$1" || { echo "missing: $want"; bad=1; }
done
if grep -nE 'TEST FAILED|\*\*\*ERROR\*\*\*' "$1"; then bad=1; fi
[ "$bad" = 0 ] || { echo "XSIM log: FAIL"; exit 1; }
echo "XSIM log: PASS"
