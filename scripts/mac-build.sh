#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
host=${MAC_BUILD_HOST:?set MAC_BUILD_HOST}

action=${1:-build}
simulator_id=${2:-}
if [[ $action != build && $action != test ]] ||
   [[ $action == test && ! $simulator_id =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]] ||
   [[ $action == build && $# -gt 1 ]] || [[ $# -gt 2 ]]; then
    echo "Usage: $0 [build | test SIMULATOR_UDID]" >&2
    exit 2
fi

ssh "$host" 'mkdir -p "$HOME/loopsters-build/src"'
rsync -a --delete --exclude=.git --exclude=.build --exclude=.derivedData \
    "$repo/" "$host:loopsters-build/src/"

ssh "$host" /bin/bash -s -- "$action" "$simulator_id" <<'REMOTE'
set -euo pipefail
cd "$HOME/loopsters-build/src"
swift test --package-path Packages/LoopstersKit
xcodebuild -project Loopsters.xcodeproj -scheme Loopsters \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$HOME/loopsters-build/dd" \
    CODE_SIGNING_ALLOWED=NO build

if [[ $1 == test ]]; then
    cd Packages/LoopstersKit
    xcodebuild -scheme LoopstersKit-Package \
        -destination "platform=iOS Simulator,id=$2" \
        -derivedDataPath "$HOME/loopsters-build/dd-package" \
        -collect-test-diagnostics never CODE_SIGNING_ALLOWED=NO test
fi
REMOTE
