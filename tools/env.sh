# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The shared open toolchain in Tang-Build, beside this repository. Source this.
n64_git=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
tools=${TANG_TOOLS:-$n64_git/Tang-Build/toolchain}
export OSS_CAD_SUITE=${OSS_CAD_SUITE:-$tools/oss-cad-suite} PYDEPS=${PYDEPS:-$tools/pydeps}
# This build's timing covers LUT1 to LUT3 and LUT RAM, which the stock one's does not.
export NEXTPNR_HIMBAECHEL=${NEXTPNR_HIMBAECHEL:-$tools/nextpnr-reuse/nextpnr-himbaechel}
export APICULA_FORK=${APICULA_FORK:-$n64_git/apicula-mathieufro}
tt_build=${TT_BUILD:-$HOME/.claude/skills/tinytang-build/scripts/build.sh}
