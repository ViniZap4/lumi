---
name: release
description: Cut a lumi release vX.Y.Z - TUI cross-builds, the universal macOS DMG, SHA256SUMS.txt, README and site downloads, the umbrella tag, and the same release with the same assets on GitHub and Gitea.
argument-hint: "vX.Y.Z [release title]"
disable-model-invocation: true
---

# Release $ARGUMENTS

A release tags the **umbrella** repo (`vX.Y.Z`) and creates the release on both GitHub (`gh release create`) and Gitea (`tea releases create --login gitea --repo lumi/lumi`) with the same 7 assets: the universal macOS DMG, the TUI binaries (`CGO_ENABLED=0`, `-X main.Version=vX.Y.Z`) for darwin arm64/amd64, linux amd64/arm64 and windows amd64, plus `SHA256SUMS.txt`. The DMG is ad-hoc signed and not notarized. Nothing deploys from a release (deploys come from pushing `main`: `/deploy`).

## 0. Preconditions (stop if one fails)

- **Hours:** tag, push and release only Mon–Fri 19:00–01:00 or weekends 07:00–01:00 (-0300). The git-guard hook refuses otherwise. Never add `Co-Authored-By` or "Generated with Claude Code" anywhere (notes included).
- Submodule work is merged and pushed to **both** remotes, and the umbrella pointers are bumped (`git submodule status`).
- No macOS runner exists on Gitea: run the Mac suite locally first (`cd apple-client && swift test`), plus `cd tui-client && go test ./... && go vet ./...`.
- Disk: `df -h ~` (a release build needs a few GB; clean the scratchpad when done).

Set the variables once per shell (each Bash call is a new shell, so repeat them):
```sh
V=vX.Y.Z                                   # from $ARGUMENTS
S=<session scratchpad>                     # never inside the repo
R=$S/rel-$V; N=$S/notes-$V.md
```

## 1. TUI cross-builds

Archive layout is stable (installers depend on it): `lumi-tui_${V}_${os}_${arch}/lumi[.exe]`.
```sh
set -e; rm -rf $R; mkdir -p $R/dmg
cd /Users/vinizap/Projects/personal/lumi/tui-client
for t in darwin/arm64 darwin/amd64 linux/amd64 linux/arm64 windows/amd64; do os=${t%/*}; ar=${t#*/}; n=lumi-tui_${V}_${os}_${ar}; mkdir -p $R/$n; ext=""; [ $os = windows ] && ext=.exe
 CGO_ENABLED=0 GOOS=$os GOARCH=$ar go build -trimpath -ldflags "-s -w -X main.Version=$V" -o $R/$n/lumi$ext .
 (cd $R && if [ $os = windows ]; then zip -qr $n.zip $n; else tar czf $n.tar.gz $n; fi && rm -rf $n); done
```

## 2. Universal macOS app and DMG

Never `open` the app (no GUI launches). `xcodebuild -quiet` prints spurious "failed with exit code 0" lines; judge by `BUILD SUCCEEDED`.
```sh
cd /Users/vinizap/Projects/personal/lumi/apple-client && xcodegen generate >/dev/null
xcodebuild -project Lumi.xcodeproj -scheme Lumi -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath $S/dd-$V ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build > $S/xb-$V.log 2>&1 || true
rm -rf Lumi.xcodeproj; grep -E "BUILD (SUCCEEDED|FAILED)" $S/xb-$V.log
APP=$S/dd-$V/Build/Products/Release/Lumi.app; lipo -archs $APP/Contents/MacOS/Lumi   # expect: x86_64 arm64
cp -R $APP $R/dmg/ && ln -s /Applications $R/dmg/Applications && codesign --force --deep -s - $R/dmg/Lumi.app
hdiutil create -volname Lumi -srcfolder $R/dmg -format UDZO -o $R/Lumi_${V}_macos_universal.dmg -quiet
rm -rf $R/dmg $S/dd-$V
cd $R && shasum -a 256 *.dmg *.tar.gz *.zip > SHA256SUMS.txt && ls   # 7 files
```
The DMG name is exactly `Lumi_${V}_macos_universal.dmg` (the README and the site link to it; v0.4.8 shipped as `Lumi-v0.4.8.dmg` by mistake).

## 3. Notes, README, site

- Notes in pt-BR at `$N`: `## lumi $V`, the changes grouped by area with LUMI keys, and the line "O DMG é assinado ad hoc e não é notarizado." No attribution.
- README Download section: `sed -i '' "s/v<old>/$V/g" README.md` (check that only download links changed).
- Site: in `site/src/lib/release.ts` set `const tag = '$V';` and `date: '<YYYY-MM-DD>'`. Commit in `site` (`chore(site): $V downloads`) and push it to both remotes before the umbrella.
- Umbrella commit: `git add README.md site <bumped submodules> && git commit -m "chore(monorepo): $V (<summary>)"`, push to both remotes.

## 4. Tag and publish

```sh
cd /Users/vinizap/Projects/personal/lumi
git tag -a $V -m "lumi $V"
git -c credential.helper= -c credential.helper='!gh auth git-credential' push -q origin $V && git push -q gitea $V
files=($R/Lumi_${V}_macos_universal.dmg $R/lumi-tui_${V}_darwin_arm64.tar.gz $R/lumi-tui_${V}_darwin_amd64.tar.gz \
  $R/lumi-tui_${V}_linux_amd64.tar.gz $R/lumi-tui_${V}_linux_arm64.tar.gz $R/lumi-tui_${V}_windows_amd64.zip $R/SHA256SUMS.txt)
gh release create $V -R ViniZap4/lumi --title "lumi $V" --notes-file $N "${files[@]}" | tail -1
args=(); for f in "${files[@]}"; do args+=(--asset "$f"); done
tea releases create --login gitea --repo lumi/lumi --tag $V --title "lumi $V" --note "$(cat $N)" "${args[@]}" 2>&1 | tail -1
```

## 5. Verify (both must say 7)

The Gitea token lives in the tea config (`~/Library/Application Support/tea/config.yml`, login `gitea`); read it into a variable, never print or paste it.
```sh
gh release view $V -R ViniZap4/lumi --json assets -q '.assets|length'
T=$(awk '/token:/{print $2; exit}' "$HOME/Library/Application Support/tea/config.yml")
curl -s -H "Authorization: token $T" "http://100.66.72.35:3001/api/v1/repos/lumi/lumi/releases/tags/$V" \
  | python3 -c "import json,sys;d=json.load(sys.stdin);print(d.get('tag_name'),len(d.get('assets',[])))"
```
If the Gitea upload failed halfway, delete that release in Gitea and rerun only the `tea` line.

## 6. Clean up

`rm -rf $R $S/xb-$V.log`; make sure no `Lumi.xcodeproj`, DerivedData or `.build` was left behind. Optionally install the TUI locally: `tar xzf lumi-tui_${V}_darwin_arm64.tar.gz && install -m 0755 lumi-tui_${V}_darwin_arm64/lumi ~/.local/bin/lumi`.
