#!/bin/bash
# $1: build | sim
set -e
if [ "$1" = build ]; then
mkdir -p out; xcodebuild -version | tee out/log.txt
which xcodegen || brew install xcodegen
xcodegen generate
set -o pipefail
xcodebuild -project Lovi.xcodeproj -scheme Lovi -configuration Release -sdk iphoneos -derivedDataPath dd CODE_SIGNING_ALLOWED=NO build > build.txt 2>&1 || { grep -E "error:|warning: unre" build.txt | sort -u | head -60 >> out/log.txt; tail -5 build.txt >> out/log.txt; exit 1; }
mkdir -p Payload; cp -R dd/Build/Products/Release-iphoneos/Lovi.app Payload/; zip -qry out/Lovi.ipa Payload; ls -la out >> out/log.txt
else
say(){ echo "$(date +%T) $*" | tee -a out/log.txt; }
say "сборка для имитации"
xcodebuild -project Lovi.xcodeproj -scheme Lovi -configuration Debug -sdk iphonesimulator -derivedDataPath ds CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES build > sim.txt 2>&1 || { grep "error:" sim.txt | head -20 >> out/log.txt; exit 1; }
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print([x['udid'] for k in sorted(d) if 'iOS' in k for x in d[k] if 'iPhone' in x['name']][-1])")
say "включаю $D"; xcrun simctl boot $D || true; (xcrun simctl bootstatus $D -b > out/boot.txt 2>&1 & B=$!; for i in $(seq 1 60); do kill -0 $B 2>/dev/null || exit 0; sleep 10; done; kill $B) || true
say "ставлю"; xcrun simctl install $D ds/Build/Products/Debug-iphonesimulator/Lovi.app; xcrun simctl privacy $D grant photos-add app.vidgrab.lovi || true
say "открываю"; xcrun simctl launch $D app.vidgrab.lovi; sleep 25; xcrun simctl io $D screenshot out/home.png; xcrun simctl terminate $D app.vidgrab.lovi || true
say "проверяю ссылки"; SIMCTL_CHILD_LOVI_TEST="$(cat test_links.txt | tr '\n' ' ')" xcrun simctl launch $D app.vidgrab.lovi
C=$(xcrun simctl get_app_container $D app.vidgrab.lovi data)/Documents
for i in $(seq 1 130); do sleep 5; if [ $i = 8 ]; then xcrun simctl io $D screenshot out/work.png || true; fi; if [ -f $C/test.json ]; then break; fi; done
say "готово"; sleep 3; xcrun simctl io $D screenshot out/done.png || true; cp $C/test.json $C/index.json out/ || true
for f in $C/*.mp4 $C/*.jpg; do [ -f "$f" ] || continue; echo "$(basename $f) $(stat -f %z "$f")" >> out/log.txt; case $f in *.mp4) avmediainfo "$f" 2>&1 | grep -iE "track|dimension|codec|format|duration" | head -14 >> out/log.txt || true;; esac; done
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i lovi >> out/log.txt || true
fi
