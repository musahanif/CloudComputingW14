#!/usr/bin/env bash
# Load demo tickets (several matches / sports). Safe to re-run: duplicates return 409.
source "$(dirname "$0")/_common.sh"
add() {
  call POST /tickets "{\"event_name\":\"$1\",\"sport\":\"$2\",\"venue\":\"$3\",\"event_date\":\"$4\",\"section\":\"$5\",\"seat_row\":\"$6\",\"seat_number\":$7,\"price\":$8}" >/dev/null
  echo "  [$LAST_STATUS] $1 | $5-$6-$7 | $8 THB"
}
echo "Seeding demo tickets into $BASE_URL"
for seat in 1 2 3 4; do
  add "Bangkok United vs Buriram United" Football "Thammasat Stadium" "2027-01-17T19:00:00+07:00" A 12 $seat 850
  add "Bangkok United vs Buriram United" Football "Thammasat Stadium" "2027-01-17T19:00:00+07:00" VIP 1 $seat 2500
done
for seat in 10 11 12; do
  add "Thailand vs Japan - Women's Volleyball" Volleyball "Indoor Stadium Huamark" "2027-02-05T18:30:00+07:00" B 3 $seat 1200
done
for seat in 5 6; do
  add "Rajadamnern Muay Thai Super Fight" "Muay Thai" "Rajadamnern Stadium" "2027-01-28T20:00:00+07:00" RING 1 $seat 3000
done
add "Thailand vs Philippines - Basketball" Basketball "Nimibutr Stadium" "2027-03-01T17:00:00+07:00" C 8 21 600
rm -f "$_BODY_FILE"
