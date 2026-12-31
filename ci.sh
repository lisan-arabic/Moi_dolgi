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
xcodebuild -project Lovi.xcodeproj -scheme Lovi -configuration Debug -sdk iphonesimulator -derivedDataPath ds CODE_SIGNING_ALLOWED=NO build > sim.txt 2>&1 || { grep "error:" sim.txt | head -20 >> out/log.txt; exit 1; }
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print([x['udid'] for k in sorted(d) if 'iOS' in k for x in d[k] if 'iPhone' in x['name']][-1])")
xcrun simctl boot $D; xcrun simctl bootstatus $D -b > /dev/null
xcrun simctl install $D ds/Build/Products/Debug-iphonesimulator/Lovi.app; xcrun simctl privacy $D grant photos-add app.vidgrab.lovi || true
xcrun simctl launch $D app.vidgrab.lovi; sleep 12; xcrun simctl io $D screenshot out/home.png; xcrun simctl terminate $D app.vidgrab.lovi
SIMCTL_CHILD_LOVI_TEST="$(cat test_links.txt | tr '\n' ' ')" xcrun simctl launch $D app.vidgrab.lovi
C=$(xcrun simctl get_app_container $D app.vidgrab.lovi data)/Documents
for i in $(seq 1 130); do sleep 5; [ $i = 5 ] && xcrun simctl io $D screenshot out/work.png; [ -f $C/test.json ] && break; done
sleep 3; xcrun simctl io $D screenshot out/done.png; cp $C/test.json out/ || true
brew list ffmpeg >/dev/null 2>&1 || brew install ffmpeg > /dev/null 2>&1 || true
for f in $C/*.mp4 $C/*.jpg; do [ -f "$f" ] && { echo "$(basename $f) $(stat -f %z $f)"; ffprobe -v error -show_entries stream=codec_name,width,height,duration -of csv=p=0 "$f"; } >> out/log.txt 2>&1; done; true
fi
