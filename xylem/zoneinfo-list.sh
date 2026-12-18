#!/bin/sh
# zoneinfo-list.sh TIMEZONES_C: the IANA zone ids of Leaf's Time Zone list,
# one per line, from Jawaka's internal/settings/timezones.c, whose rows read
#
#   { "Label", "Zone/Id", "UTC+1" },
#
# Fails when the file is missing or no row reads that way (make-zoneinfo.sh
# and stage-xylem.sh).
set -eu
[ -f "$1" ] || exit 1
zones=$(sed -n 's/^[[:space:]]*{[[:space:]]*"[^"]*",[[:space:]]*"\([A-Za-z0-9_+/-]*\)",[[:space:]]*"UTC[^"]*"[[:space:]]*},.*$/\1/p' "$1")
[ -n "$zones" ] || exit 1
printf '%s\n' "$zones"
