#!/bin/sh
# Generates Media/Klaxon.ogg, the combat-warning alarm (Warnings.lua): three blasts of a rising
# two-tone horn. Each blast is two sawtooth voices a major third apart, sweeping up from 420 Hz,
# with a short fade at each end so it doesn't click. Needs ffmpeg with libvorbis.
#
#   sh tools/gen-klaxon.sh

cd "$(dirname "$0")/.." || exit 1
mkdir -p Media

PERIOD=0.6  # seconds from one blast to the next
BLAST=0.45  # seconds each blast sounds
BLASTS=3

# st(0): time into this blast. st(1): cycles of the low voice so far (frequency 420 -> 640 Hz).
EXPR="st(0,mod(t,$PERIOD));\
st(1,420*ld(0)+(220/(2*$BLAST))*ld(0)*ld(0));\
st(2,1.26*ld(1));\
(2*(ld(1)-floor(ld(1)+0.5))+2*(ld(2)-floor(ld(2)+0.5)))*0.45\
*lt(ld(0),$BLAST)*min(1,ld(0)/0.01)*min(1,max(0,$BLAST-ld(0))/0.03)"

DURATION=$(echo "$PERIOD * $BLASTS" | bc -l 2>/dev/null || echo 1.8)

ffmpeg -hide_banner -loglevel error -y \
    -f lavfi -i "aevalsrc='$EXPR':s=44100:d=$DURATION" \
    -af "lowpass=f=5000,alimiter=limit=0.95" \
    -c:a libvorbis -q:a 5 -ac 1 Media/Klaxon.ogg
