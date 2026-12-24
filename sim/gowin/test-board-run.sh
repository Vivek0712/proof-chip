#!/usr/bin/env bash
# Tests of sim/gowin/board-run.sh that need no board. See docs/gowin.md 11.3.
#
#   1. The real openFPGALoader with nothing attached: exit 2, "NO BOARD".
#   2. A stand-in openFPGALoader (a shell script put first on PATH) that acts
#      as: no device, a wrong IDCODE, a GW1NSR-4C that loads, and one whose
#      load fails. It records its arguments, so the test checks that SRAM is
#      the default and flash is written only with --flash.
#   3. The UART path end to end with a pseudo-terminal in place of the serial
#      adapter: a Python helper writes the text after the "load".
#   4. The comparison on its own (--check-capture): the expected text, typed
#      here separately, passes; changed, missing, extra and empty text fail.
#
# The stand-in proves nothing about the real board; it checks the script's own
# logic. Prints one line per case; exits 0 only if every case behaves.
set -uo pipefail
cd "$(dirname "$0")/../.."

run=sim/gowin/board-run.sh
dir=sim/build/gowin-boardtest
rm -rf "$dir"
mkdir -p "$dir/bin"
fails=0

# expect NAME STATUS PATTERN CMD...: CMD must exit STATUS and print PATTERN.
expect() {
    local name=$1 want=$2 pattern=$3; shift 3
    local log=$dir/$name.log status
    "$@" > "$log" 2>&1
    status=$?
    if [ "$status" -eq "$want" ] && grep -qE "$pattern" "$log"; then
        echo "PASS  $name (exit $status)"
    else
        echo "FAIL  $name: exit $status (want $want), pattern '$pattern'; log $log"
        fails=$((fails + 1))
    fi
}

# 1. Real tool, no board attached.
if command -v openFPGALoader >/dev/null; then
    if openFPGALoader -b tangnano4k --detect 2>&1 | grep -qi idcode; then
        echo "SKIP  real-no-board: a board answered, so this case cannot run"
    else
        expect real-no-board 2 "NO BOARD" "$run"
        expect real-no-board-flash 2 "NO BOARD" "$run" --flash
    fi
else
    echo "FAIL  real-no-board: openFPGALoader not installed"
    fails=$((fails + 1))
fi

# 2. Stand-in loader.
cat > "$dir/bin/openFPGALoader" <<'EOF'
#!/usr/bin/env bash
# Stand-in for tests only. FAKE_MODE: nodevice, usbperm, wrongid, ok, loadfail,
# silentfail, nodone.
echo "$*" >> "$FAKE_ARGS"
case "$*" in *--detect*)
    case "$FAKE_MODE" in
        nodevice) echo "unable to open ftdi device: -3 (device not found)"; exit 1 ;;
        usbperm)  echo "unable to open ftdi device: -8 (inappropriate permissions on device!)"; exit 1 ;;
        wrongid)  printf 'index 0:\n\tidcode 0x1100381b\n\tmanufacturer Gowin\n'; exit 0 ;;
        *)        printf 'index 0:\n\tidcode 0x100981b\n\tmanufacturer Gowin\n\tfamily GW1NSR\n\tmodel  GW1NSR-4C\n'; exit 0 ;;
    esac ;;
esac
[ "$FAKE_MODE" = loadfail ] && { echo "write failed"; exit 1; }
echo "Load SRAM: [====] 100.00%"
# silentfail: what openFPGALoader 1.2.0 printed on the bench with a bad USB
# cable (configuration rejected), with exit status 0. nodone: no DONE line.
[ "$FAKE_MODE" = silentfail ] && { echo "FAIL"; exit 0; }
[ "$FAKE_MODE" = nodone ] && exit 0
printf 'DONE\nCRC check: Success\n'
exit 0
EOF
chmod +x "$dir/bin/openFPGALoader"
printf 'not a real bitstream\n' > "$dir/fake.fs"
export FAKE_ARGS=$dir/args.txt
fake() { PATH="$PWD/$dir/bin:$PATH" FAKE_MODE=$1 "$run" --fs "$dir/fake.fs" "${@:2}"; }

: > "$FAKE_ARGS"
expect fake-nodevice 2 "NO BOARD" fake nodevice
expect fake-usb-permission 1 "detection failed .*not with" fake usbperm
expect fake-wrong-idcode 1 "not with the GW1NSR-4C IDCODE" fake wrongid
if grep -q -- "--write" "$FAKE_ARGS"; then
    echo "FAIL  fake-no-load-without-board: a load was attempted"; fails=$((fails + 1))
else
    echo "PASS  fake-no-load-without-board"
fi

: > "$FAKE_ARGS"
expect fake-sram-led 0 "PASS: steady lit" fake ok
if grep -q -- "--write-sram $dir/fake.fs" "$FAKE_ARGS" && ! grep -q -- "--write-flash" "$FAKE_ARGS"; then
    echo "PASS  fake-sram-default (args: $(tail -n 1 "$FAKE_ARGS"))"
else
    echo "FAIL  fake-sram-default: $(cat "$FAKE_ARGS")"; fails=$((fails + 1))
fi

: > "$FAKE_ARGS"
expect fake-flash 0 "SPI FLASH" fake ok --flash
if grep -q -- "--write-flash $dir/fake.fs" "$FAKE_ARGS"; then
    echo "PASS  fake-flash-opt-in"
else
    echo "FAIL  fake-flash-opt-in: $(cat "$FAKE_ARGS")"; fails=$((fails + 1))
fi

expect fake-load-fails 1 "failed to load the SRAM" fake loadfail
expect fake-load-prints-fail 1 "printed FAIL \\(exit status was 0\\)" fake silentfail
expect fake-load-no-done 1 "did not report DONE" fake nodone
expect missing-bitstream 1 "not found or empty" "$run" --fs "$dir/none.fs"
expect missing-uart-device 1 "does not exist" fake ok --uart "$dir/no-such-tty"
expect bad-option 1 "usage" "$run" --bogus

# 3. UART path with a pseudo-terminal. pty_feed.py prints the slave name,
# waits, then writes the given text (one argument per byte string).
cat > "$dir/pty_feed.py" <<'EOF'
import os, sys, time
master, slave = os.openpty()
print(os.ttyname(slave), flush=True)
time.sleep(float(sys.argv[1]))
os.write(master, sys.argv[2].encode("latin-1"))
time.sleep(float(sys.argv[3]))
EOF
good=$'fib a0=359945\r\nsort swaps=32\r\nsort out=1 3 7 14 19 25 33 42 56 61 88 99\r\nprimes count=25\r\nprimes out=2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97\r\nsuite PASS\r\n'
pty_case() {
    local name=$1 want=$2 pattern=$3 text=$4 tty
    exec 3< <(python3 -I "$dir/pty_feed.py" 2 "$text" 6)
    read -r tty <&3
    expect "$name" "$want" "$pattern" fake ok --uart "$tty" --seconds 3
    exec 3<&-
    wait 2>/dev/null
}
pty_case pty-uart-pass 0 "UART PASS" "$good"
pty_case pty-uart-fail 3 "UART FAIL" "${good/suite PASS/suite FAIL sort}"

# 4. Comparison only.
printf '%s' "$good" > "$dir/good.txt"
expect cap-good 0 "UART PASS" "$run" --check-capture "$dir/good.txt"
{ printf '\377\000'; printf '%s' "$good"; } > "$dir/lead.txt"
expect cap-leading-glitch 0 "ignored 2 leading" "$run" --check-capture "$dir/lead.txt"
printf '%s' "${good/359945/359946}" > "$dir/digit.txt"
expect cap-wrong-digit 3 "UART FAIL" "$run" --check-capture "$dir/digit.txt"
printf '%s' "${good%$'\r\n'}" > "$dir/short.txt"
expect cap-missing-crlf 3 "UART FAIL" "$run" --check-capture "$dir/short.txt"
printf '%sx' "$good" > "$dir/extra.txt"
expect cap-extra-byte 3 "UART FAIL" "$run" --check-capture "$dir/extra.txt"
{ printf 'A'; printf '%s' "$good"; } > "$dir/leadchar.txt"
expect cap-leading-char 3 "UART FAIL" "$run" --check-capture "$dir/leadchar.txt"
printf '%s' "${good//$'\r'/}" > "$dir/lf.txt"
expect cap-lf-only 3 "UART FAIL" "$run" --check-capture "$dir/lf.txt"
: > "$dir/empty.txt"
expect cap-empty 3 "UART FAIL" "$run" --check-capture "$dir/empty.txt"

if [ "$fails" -eq 0 ]; then
    echo "board-run tests: all PASS"
else
    echo "board-run tests: $fails FAIL"
fi
[ "$fails" -eq 0 ]
