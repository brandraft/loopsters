#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "--remote" ]]; then
    shift
    key_id=$1
    issuer_id=$2
    key_path=$3
    team_id=$4
    app_profile=$5
    ext_profile=$6
    mode=${7:-full}

    if [[ ! -t 0 ]]; then
        pw=$(cat)
        if [[ -n "$pw" ]]; then
            security unlock-keychain -p "$pw" "$HOME/Library/Keychains/login.keychain-db"
            security set-keychain-settings -t 7200 "$HOME/Library/Keychains/login.keychain-db"
            security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$HOME/Library/Keychains/login.keychain-db" >/dev/null 2>&1 || true
        fi
        unset pw
    fi

    cd "$HOME/loopsters-build/src"
    out="$HOME/loopsters-build/release"
    archive="$out/Loopsters.xcarchive"
    export_dir="$out/export"
    export_plist="$out/ExportOptions.plist"
    rm -rf "$export_dir"

    /usr/bin/python3 - "$export_plist" "$team_id" "$app_profile" "$ext_profile" <<'PYTHON'
import plistlib
import sys

path, team, app_profile, extension_profile = sys.argv[1:]
options = {
    "destination": "upload",
    "method": "app-store-connect",
    "signingStyle": "manual",
    "signingCertificate": "Apple Distribution",
    "teamID": team,
    "uploadSymbols": True,
    "provisioningProfiles": {
        "com.brandraft.loopsters": app_profile,
        "com.brandraft.loopsters.open-in": extension_profile,
    },
}
with open(path, "wb") as destination:
    plistlib.dump(options, destination)
PYTHON

    if [[ "$mode" != "export-only" ]]; then
        rm -rf "$archive"
        xcodebuild -project Loopsters.xcodeproj -scheme Loopsters \
            -configuration Release \
            -destination 'generic/platform=iOS' \
            -derivedDataPath "$HOME/loopsters-build/dd-release" \
            -archivePath "$archive" \
            -allowProvisioningUpdates \
            -authenticationKeyPath "$key_path" \
            -authenticationKeyID "$key_id" \
            -authenticationKeyIssuerID "$issuer_id" \
            DEVELOPMENT_TEAM="$team_id" archive
    fi

    xcodebuild -exportArchive \
        -archivePath "$archive" \
        -exportOptionsPlist "$export_plist" \
        -exportPath "$export_dir" \
        -authenticationKeyPath "$key_path" \
        -authenticationKeyID "$key_id" \
        -authenticationKeyIssuerID "$issuer_id"
    exit 0
fi

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
host=${MAC_BUILD_HOST:?set MAC_BUILD_HOST}
asc_key_id=${ASC_KEY_ID:?set ASC_KEY_ID}
asc_issuer_id=${ASC_ISSUER_ID:?set ASC_ISSUER_ID}
asc_key_path=${ASC_KEY_PATH:?set ASC_KEY_PATH (path on Mac build host)}
team_id=${DEVELOPMENT_TEAM:?set DEVELOPMENT_TEAM}
app_profile=${APP_PROFILE_NAME:?set APP_PROFILE_NAME}
ext_profile=${EXT_PROFILE_NAME:?set EXT_PROFILE_NAME}
keychain_pw_file=${KEYCHAIN_PASSWORD_FILE:-}
mode=${1:-full}

ssh "$host" 'mkdir -p "$HOME/loopsters-build/src" "$HOME/loopsters-build/release"'
rsync -a --delete --exclude=.git --exclude=.build --exclude=.derivedData --exclude=Config/Local.xcconfig \
    "$repo/" "$host:loopsters-build/src/"

printf -v remote_args ' %q' "$asc_key_id" "$asc_issuer_id" "$asc_key_path" "$team_id" "$app_profile" "$ext_profile" "$mode"
ssh "$host" "/bin/bash \"\$HOME/loopsters-build/src/scripts/testflight-upload.sh\" --remote$remote_args" < "${keychain_pw_file:-/dev/null}"
