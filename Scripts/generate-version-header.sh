#!/bin/sh
# Generates version-header.h with the marketing version and a build hash.
# The hash is the git commit SHA plus a "-dirty" suffix when the working tree
# has uncommitted changes (version-header.h itself is excluded since this
# script rewrites it). All targets share this header, so app and daemon built
# together always agree; a stale daemon from an earlier build has a different
# hash and gets reinstalled.

BUILD_HASH="$(git -C "${PROJECT_DIR}" rev-parse --short=12 HEAD 2>/dev/null || echo unknown)"
if [ -n "$(git -C "${PROJECT_DIR}" status --porcelain -- . ":(exclude)version-header.h" 2>/dev/null)" ]; then
    BUILD_HASH="${BUILD_HASH}-dirty"
fi

NEW_VERSION_HEADER="#define SELFCONTROL_VERSION_STRING @\"${MARKETING_VERSION}\"
#define SELFCONTROL_BUILD_HASH @\"${BUILD_HASH}\""

if [ "$(cat "${PROJECT_DIR}/version-header.h" 2>/dev/null)" != "$NEW_VERSION_HEADER" ]; then
    printf '%s\n' "$NEW_VERSION_HEADER" > "${PROJECT_DIR}/version-header.h"
fi
