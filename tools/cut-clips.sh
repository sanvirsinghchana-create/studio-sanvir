#!/bin/bash
# cut-clips.sh — re-cut every moving image the Marissa & Sid and Monica & Brian pages use, from the finished films.
#
# The films are not in the repo (Videos/ is git-ignored). Download each from its Vimeo page (Download → 2160p)
# into the paths below, or pass your own masters:
#     tools/cut-clips.sh [marissa-and-sid.mp4] [monica-and-brian.mp4]
#
# Each line is:  cut <film> <name> <startSec> <durationSec> <lightHeight> <lightKbps> [posterName]
# and writes three files:
#     site/assets/video/<name>.mp4      the light rendition (H.264) — phones, slow connections, older browsers
#     site/assets/video/<name>-4k.mp4   the 4K rendition (HEVC, the master's full height) — big screens
#     site/assets/img/full/<name>.jpg   the clip's first frame, shown until it plays
# home.js picks the rendition per visitor (see pickRendition). Times are seconds into the finished film. Every
# clip is one continuous shot, cut a frame inside its edits so no neighbouring shot flashes at the loop; the two
# "film" loops are a straight passage of the edit, like sam-olivia.mp4 and anoop-rasans.mp4.
# Keep every file under 100MB (GitHub refuses larger): at 10000 kbps that is about 75 seconds of 4K.
# A new clip name also needs a `!/site/assets/video/<name>` style exception in .gitignore to be published.
set -euo pipefail
cd "$(dirname "$0")/.."
MS="${1:-Videos/marissa-and-sid/marissa-and-sid-2160p.mp4}"
MB="${2:-Videos/monica-and-brian/monica-and-brian-2160p.mp4}"
V=site/assets/video
I=site/assets/img/full
HD_KBPS=10000
cut() {
  tools/cut-clip "$1" "$V/$2.mp4"    "$3" "$4" "$5" "$6"        "$I/${7:-$2}.jpg" h264
  tools/cut-clip "$1" "$V/$2-4k.mp4" "$3" "$4" 0    "$HD_KBPS"  -                 hevc
}

# ── Marissa & Sid ─────────────────────────────────────────────────────────────────────────────
cut "$MS" marissa-sid        353.08 57.92 810 2200 marissa-sid-poster   # the film loop: 5:53 mandap → 6:51 by the pool (hero + homepage reel)
cut "$MS" marissa-sid-hills    0.30  8.00 720 2400                      # opening landscape, before the title card
cut "$MS" marissa-sid-haldi  243.12  4.52 720 2400                      # 4:03 the haldi
cut "$MS" marissa-sid-pair   419.52  4.72 720 2400                      # 6:59 the two of them, black and white
cut "$MS" marissa-sid-aisle  402.16  3.32 720 2400                      # 6:42 back up the aisle
cut "$MS" marissa-sid-dance  490.24  6.76 720 2400                      # 8:10 the first dance

# ── Monica & Brian ────────────────────────────────────────────────────────────────────────────
cut "$MB" monica-brian             197.80 53.52 810 2200 monica-brian-poster   # the film loop: 3:17 the turban → 4:11 the baraat (hero + homepage reel)
cut "$MB" monica-brian-couple      149.12  5.48 720 2400                # 2:29 the two of them by the ivy (stops before the light leak)
cut "$MB" monica-brian-house        10.88  4.08 720 2400                # 0:10 Monica at the house
cut "$MB" monica-brian-turban      188.24  3.52 720 2400                # 3:08 the kalgi being fixed
cut "$MB" monica-brian-baraat      243.40  7.92 720 2400                # 4:03 the baraat
cut "$MB" monica-brian-anand-karaj 335.76  6.28 720 2400                # 5:35 the Anand Karaj
cut "$MB" monica-brian-bride       384.88  3.56 720 2400                # 6:24 Monica, after the ceremony
