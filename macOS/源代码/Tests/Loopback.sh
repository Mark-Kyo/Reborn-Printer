#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
log="$(mktemp)"
mode="${2:---mono}"
"$1" --serve "$mode" > "$log" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; cat "$log"; rm -f "$log"' EXIT
for i in {1..50}; do
    grep -q LOOPBACK "$log" && break
    sleep .1
done
port="$(awk '/^LOOPBACK/ {print $2}' "$log")"
[[ "$port" =~ ^[0-9]+$ ]] || exit 1
url="http://127.0.0.1:$port"
ipp="ipp://127.0.0.1:$port/ipp/print"
pdf=Tests/Acceptance-5-pages.pdf
CUPS_SERVER="127.0.0.1:$port" "$1" --probe "$mode"
if [[ "$mode" == --color ]]; then
    ipptool -T 5 -t -f "$pdf" "$ipp" Tests/Color.test
    grep -q 'AirPrint two-sided-long-edge$' "$log"
    grep -q 'AirPrint two-sided-short-edge$' "$log"
    grep -q 'AirPrint 5 1 color$' "$log"
    grep -q 'AirPrint 5 1 monochrome$' "$log"
else
    ipptool -T 5 -t -f "$pdf" "$ipp" Tests/Monochrome.test
    if grep -q 'AirPrint ' "$log"; then exit 1; fi
fi
ipptool -V 2.0 -T 5 -t -f "$pdf" "$ipp" ipp-2.0.test
for test in get-printer-attributes validate-job print-job create-job get-jobs; do
    ipptool -T 5 -t -f "$pdf" "$ipp" "$test.test"
done
ipptool -L -T 5 -t -f /usr/share/cups/ipptool/color.jpg "$ipp" print-job.test
[[ "$(curl -s -X POST "$url/api/info" -w '%{http_code}' -o /dev/null)" == 403 ]]
api() { curl -fsS -X POST -H 'Authorization: Bearer TEST' -H 'Content-Type: application/pdf' "$@"; }
info="$(api "$url/api/info")"
printf '%s\n' "$info"
if [[ "$mode" == --color ]]; then
    grep -q '"colorSupported":true' <<< "$info"
    api --data-binary "@$pdf" "$url/api/print?mode=single&color=monochrome" | grep -q '"ok":true'
    api --data-binary "@$pdf" "$url/api/print?mode=single&color=color" | grep -q '"ok":true'
else
    grep -q '"colorSupported":false' <<< "$info"
    [[ "$(curl -s -H 'Authorization: Bearer TEST' -H 'Content-Type: application/pdf' --data-binary "@$pdf" "$url/api/print?mode=single&color=color" -w '%{http_code}' -o /dev/null)" == 409 ]]
fi
ref="$(api --data-binary "@$pdf" "$url/api/inspect" | plutil -extract file raw -o - -)"
trial="$(api "$url/api/print?mode=single&filter=exclude&range=2%2C+4&copies=3&proof=1&file=$ref")"
resume="$(plutil -extract resume raw -o - - <<< "$trial")"
[[ "$(plutil -extract remaining raw -o - - <<< "$trial")" == 2 ]]
api "$url/api/continue?resume=$resume" | grep -q '"ok":true'
grep -q 'Web 6 1 ' "$log"
echo "PASS HTTP one upload, exclusion, proof and remaining copies"
if [[ "$mode" == --color ]]; then
    api --data-binary "@$pdf" "$url/api/print?mode=duplex&edge=long" | grep -q '"ok":true'
    grep -q 'Web two-sided-long-edge$' "$log"
else
    job="$(api --data-binary "@$pdf" "$url/api/print?mode=duplex" | plutil -extract job raw -o - -)"
    api "$url/api/status?job=$job"
    api "$url/api/back?job=$job"
fi
echo " Loopback tests passed"
