#!/bin/sh
# Publishes a version of tbird on GitHub, and offers it to every installed copy.
#
#   tools/release/release.sh 0.2.0              Needs tools/release/notes/0.2.0.md first
#   tools/release/release.sh --prepare 0.2.0    Everything up to publishing
#   tools/release/release.sh --no-deltas 0.2.0  Without small updates, so everyone downloads all of tbird
#
# It stops at the first problem. Run it again to go on: what is finished and still fits is not done twice. Installed
# copies only hear about a version in the very last step, once its files are on GitHub. AGENTS.md explains the rest.
set -eu
cd "$(dirname "$0")/../.."

repository=zbauman3/tbird
# Built into every published version. If this address stops working, installed copies cannot be updated.
feed="https://raw.githubusercontent.com/$repository/main/appcast.xml"
sparkle=TbirdKit/.build/artifacts/sparkle/Sparkle/bin

fail() { echo "Stopped: $1" >&2; exit 1; }
step() { printf '\n== %s\n' "$1"; }
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$2"; }
is_newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]; }

only_prepare=false deltas=3
while :; do
    case "${1:-}" in
        --prepare) only_prepare=true ;;
        --no-deltas) deltas=0 ;;
        *) break ;;
    esac
    shift
done
version="${1:-}"
echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || fail "say which version, such as: tools/release/release.sh 0.2.0"
tag="v$version"
downloads="https://github.com/$repository/releases/download/$tag/"
notes="tools/release/notes/$version.md"
# Kept between releases, so that nothing has to be downloaded again. Safe to delete.
out="build/releases/$version"
app="$out/app/tbird.app"
image="$out/files/tbird-$version.dmg"

# MARK: What has to be true first

step "Checking"
[ "$(git branch --show-current)" = main ] || fail "releases are made from main."
[ -z "$(git status --porcelain)" ] || fail "there are changes that are not committed."
git fetch --quiet --tags origin
git merge-base --is-ancestor origin/main HEAD || fail "GitHub has commits that are not here. Pull first."
gh auth status > /dev/null 2>&1 || fail "gh is not signed in to GitHub. Run: gh auth login"
if [ -f appcast.xml ]; then
    offered=$(sed -n 's:.*<sparkle\:version>\(.*\)</sparkle\:version>.*:\1:p' appcast.xml)
    if [ "$offered" = "$version" ]; then
        git push --quiet origin main
        echo "$version is out already."
        exit 0
    fi
    is_newer "$version" "$offered" || fail "$offered is out already, so the next version has to be higher."
fi
[ -s "$notes" ] || fail "$notes is missing. It says what is new, for the people who use tbird."
current=$(sed -n 's/^MARKETING_VERSION = //p' App/Version.xcconfig)
[ "$version" = "$current" ] || is_newer "$version" "$current" || fail "the version is $current already."
model=$(sed -n 3p tools/voice-model/release.txt)
[ "$(ls App/VoiceModels | grep '\.layamodel$')" = "$model.layamodel" ] || fail "App/VoiceModels has to contain $model and no other model. See tools/voice-model/fetch.sh."
swift package --package-path TbirdKit resolve > /dev/null 2>&1 || fail "the packages could not be downloaded."
key=$(plist SUPublicEDKey App/Info.plist)
[ "$("$sparkle/generate_keys" --account tbird -p 2> /dev/null)" = "$key" ] || fail "the key that signs updates is not in the Keychain of this Mac. AGENTS.md says how to restore it."

# MARK: Making the files

prepare() {
    rm -rf "$out"
    mkdir -p "$out/files" "$out/app"

    step "Testing"
    swift test --package-path TbirdKit > "$out/tests.log" 2>&1 || fail "tests failed. See $out/tests.log."

    # Committed before the build, because every build records its commit.
    if [ "$version" != "$current" ]; then
        sed -i '' "s/^MARKETING_VERSION = .*/MARKETING_VERSION = $version/" App/Version.xcconfig
        git commit --quiet --message "Set the version to $version" App/Version.xcconfig
    fi

    step "Building"
    build=build/releases/build
    rm -rf "$build"
    # Without the base entitlements, nobody can attach a debugger to it.
    xcodebuild -project tbird.xcodeproj -scheme tbird -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$build" \
        UPDATE_FEED="$feed" ASSETCATALOG_COMPILER_APPICON_NAME=AppIcon CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build > "$out/build.log" 2>&1 || fail "the build failed. See $out/build.log."
    cp -cR "$build/Build/Products/Release/tbird.app" "$out/app/"
    sign
    check_app

    step "Packing"
    # What someone sees who opens it: tbird, and the folder to drag it to.
    ln -s /Applications "$out/app/Applications"
    hdiutil create -quiet -volname "tbird $version" -srcfolder "$out/app" -fs APFS -format ULFO "$image"
    # Otherwise macOS could take these for the installed copy, when a document or an AI app asks for tbird.
    rm -rf "$out/app" "$build"
    make_appcast
    git rev-parse HEAD > "$out/ready"
}

# Xcode signs the app and the outside of Sparkle, but not the programs inside of Sparkle. From the inside out, as
# Sparkle's guide for sandboxed apps says.
sign() {
    codesign -d --extract-certificates="$out/certificate" "$app" 2> /dev/null
    [ -f "$out/certificate0" ] || fail "tbird has to be signed with a certificate. AGENTS.md says how to add one."
    identity=$(shasum "$out/certificate0" | cut -d ' ' -f 1)
    rm "$out"/certificate?
    codesign -d --entitlements "$out/entitlements.plist" --xml "$app" 2> /dev/null
    inside="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
    # The time stamp keeps the signature good after the certificate has expired.
    for part in "$inside/XPCServices/Installer.xpc" "$inside/XPCServices/Downloader.xpc" "$inside/Autoupdate" "$inside/Updater.app" "$app/Contents/Frameworks/Sparkle.framework"; do
        codesign --force --sign "$identity" --options runtime --timestamp --preserve-metadata=entitlements "$part" 2> /dev/null || fail "could not sign $part."
    done
    codesign --force --sign "$identity" --options runtime --timestamp --entitlements "$out/entitlements.plist" "$app" 2> /dev/null || fail "could not sign tbird."
}

check_app() {
    codesign --verify --deep --strict "$app" || fail "the signature is not valid."
    team=$(codesign -dv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
    for part in "$inside"/XPCServices/*.xpc "$inside/Autoupdate" "$inside/Updater.app"; do
        [ "$(codesign -dv "$part" 2>&1 | sed -n 's/^TeamIdentifier=//p')" = "$team" ] || fail "$part is signed by someone else."
    done
    info="$app/Contents/Info.plist" record="$app/Contents/Resources/Build.plist"
    [ "$(plist CFBundleShortVersionString "$info") $(plist CFBundleVersion "$info")" = "$version $version" ] || fail "the app has the wrong version."
    [ "$(plist CFBundleIconName "$info")" = AppIcon ] || fail "the app has the icon for development."
    [ "$(plist SUFeedURL "$info")" = "$feed" ] || fail "the app does not know where to look for updates."
    [ "$(plist SUPublicEDKey "$info")" = "$key" ] || fail "the app has the wrong key for updates."
    [ "$(plist Commit "$record")" = "$(git rev-parse --short=7 HEAD)" ] && [ "$(plist HasChanges "$record")" = false ] || fail "the app was not made from the last commit."
    [ -d "$app/Contents/Resources/VoiceModels/$model.layamodel" ] || fail "the app has no voice model."
    rights=$(plutil -convert json -o - "$out/entitlements.plist")
    for right in com.apple.security.app-sandbox com.zbauman3.tbird-spks com.zbauman3.tbird-spki; do
        case "$rights" in *"$right"*) ;; *) fail "the app is missing the entitlement $right." ;; esac
    done
    case "$rights" in *get-task-allow*) fail "the app can be debugged by anyone." ;; esac
    # Without windows, but with everything loaded, such as Sparkle.
    echo '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | "$app/Contents/MacOS/tbird" --assistant-tools | grep -q inputSchema || fail "the app does not start."
}

# Lists only this version, because everyone goes straight to the newest one. Copies of the last versions get a small
# update with only what changed, if they have the same voice model. All others download everything, and so does everyone with --no-deltas.
make_appcast() {
    work="$out/work"
    mkdir "$work"
    cp -c "$image" "$work/"
    cp "$notes" "$work/tbird-$version.md"
    [ "$deltas" = 0 ] || for old in $(gh release list --repo "$repository" --limit 100 --exclude-drafts --json tagName --jq '.[].tagName' | sed -n 's/^v\([0-9.]*\)$/\1/p' | sort -Vr | head -3); do
        [ "$old" != "$version" ] || continue
        # Comparing two voice models takes about 45 minutes, and the update would not be much smaller.
        [ "$(git show "v$old:tools/voice-model/release.txt" 2> /dev/null | sed -n 3p)" = "$model" ] || { echo "No small update for $old, which has another voice model"; continue; }
        file="build/releases/$old/files/tbird-$old.dmg"
        if [ ! -f "$file" ]; then
            echo "Getting $old, to find out what changed since"
            mkdir -p "$(dirname "$file")"
            gh release download "v$old" --repo "$repository" --pattern "tbird-$old.dmg" --output "$file.part" --clobber
            mv "$file.part" "$file"
        fi
        cp -c "$file" "$work/"
    done

    step "Signing the update (macOS may ask whether generate_appcast can use the key)"
    # The tool leaves unpacked copies of every version here.
    cache="$HOME/Library/Caches/Sparkle_generate_appcast"
    [ -e "$cache" ] && had_cache=true || had_cache=false
    "$sparkle/generate_appcast" --account tbird --download-url-prefix "$downloads" --link "https://github.com/$repository" \
        --embed-release-notes --maximum-versions 1 --maximum-deltas "$deltas" "$work" > "$out/appcast.log" 2>&1 || { cat "$out/appcast.log"; fail "the update could not be signed."; }
    $had_cache || rm -rf "$cache"
    for delta in "$work"/*.delta; do [ ! -f "$delta" ] || mv "$delta" "$out/files/"; done
    mv "$work/appcast.xml" "$out/appcast.xml"
    rm -rf "$work"
    swift tools/release/check-appcast.swift "$out/appcast.xml" "$out/files" "$key" "$version" "$downloads" || fail "installed copies would refuse this update."
}

# The files from last time are only good for the commit they were made from.
if [ "$(cat "$out/ready" 2> /dev/null)" = "$(git rev-parse HEAD)" ]; then
    echo "Using the files in $out/files"
else
    ! git rev-parse --quiet --verify "refs/tags/$tag" > /dev/null || fail "$tag was given to another commit already. Use the next version."
    prepare
fi
if $only_prepare; then
    printf '\nReady, and not published. To publish it: tools/release/release.sh %s\n' "$version"
    exit 0
fi

# MARK: Publishing

step "Publishing $tag"
git rev-parse --quiet --verify "refs/tags/$tag" > /dev/null || git tag "$tag"
[ "$(git rev-parse "$tag^{commit}")" = "$(git rev-parse HEAD)" ] || fail "$tag was given to another commit already. Use the next version."
git push --quiet --atomic origin main "$tag"
# Nobody can see a draft, so it can take its time and be interrupted.
state=$(gh release view "$tag" --repo "$repository" --json isDraft --jq .isDraft 2> /dev/null || echo none)
if [ "$state" = none ]; then
    gh release create "$tag" --repo "$repository" --draft --verify-tag --title "tbird $version" --notes-file "$notes" > /dev/null
    state=true
fi
if [ "$state" = true ]; then gh release upload "$tag" --repo "$repository" --clobber "$out/files"/*; fi
here=$(cd "$out/files" && shasum -a 256 -- * | awk '{print $2, "sha256:" $1}' | sort)
there=$(gh release view "$tag" --repo "$repository" --json assets --jq '.assets[] | .name + " " + .digest' | sort)
[ "$here" = "$there" ] || fail "the files on GitHub are not the ones that were made here. If this was interrupted, run it again."
if [ "$state" = true ]; then gh release edit "$tag" --repo "$repository" --draft=false --latest > /dev/null; fi
for file in "$out/files"/*; do
    curl --fail --silent --show-error --location --head --retry 5 --retry-all-errors --output /dev/null "$downloads$(basename "$file")" || fail "$(basename "$file") cannot be downloaded."
done

step "Offering it to installed copies"
cp "$out/appcast.xml" appcast.xml
git add appcast.xml
git commit --quiet --message "Offer version $version to installed copies" appcast.xml
git push --quiet origin main
printf '\n%s is out: https://github.com/%s/releases/tag/%s\nInstalled copies can find it in about 5 minutes.\n' "$version" "$repository" "$tag"
