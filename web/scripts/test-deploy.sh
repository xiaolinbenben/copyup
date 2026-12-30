#!/usr/bin/env bash
set -euo pipefail

# Exercise the deployment script against a local directory, without SSH or a real DMG.
cd "$(dirname "$0")/../.."
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture"/{bin,site/download,web/scripts,web/dist/assets,web/dist/download,.build/dist}
mkdir -p "$fixture/CopyUp/Supporting Files"
cp web/scripts/deploy.sh "$fixture/web/scripts/"
cp "CopyUp/Supporting Files/Info.plist" "$fixture/CopyUp/Supporting Files/"
cd "$fixture"
export fixture DEPLOY_SSH_KEY="$fixture/key" DEPLOY_HOST=unused.invalid DEPLOY_URL=https://unused.invalid/
export PATH="$fixture/bin:$PATH"
touch key web/dist/{robots.txt,apple-touch-icon.png,favicon.png,assets/site.css}
echo 'body {}' > web/dist/info.css
for page in privacy privacy/en license support support/en; do
  mkdir -p "web/dist/$page"
  echo "$page" > "web/dist/$page/index.html"
done
echo '简单优雅的剪切板工具 官网版免费，保存 10 条历史和 5 条收藏。 剪切板内容均本地处理，不上传云端。 <link href="./assets/site.css">' > web/dist/index.html
echo feed > site/appcast.xml
echo previous > site/download/previous.dmg
echo current > site/download/CopyUp.dmg
echo unwanted > web/dist/appcast.xml
echo unwanted > web/dist/download/CopyUp.dmg
echo unwanted > .build/dist/CopyUp-test-arm64.dmg
echo selected > "chosen package.dmg"

cat > bin/mock <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "${0##*/}" in
  npm) ;;
  ssh) echo ssh >> "$fixture/remote" ;;
  rsync)
    echo rsync >> "$fixture/remote"
    /usr/bin/rsync "${@:1:$#-1}" "$fixture/site/"
    ;;
  curl)
    while [[ "$1" != -o ]]; do shift; done
    path="${!#}"
    path="${path#"$DEPLOY_URL"}"
    if [[ "$path" == */ ]]; then path+="index.html"; fi
    if [[ "$path" == download/* && "$scenario" == corrupt ]]; then
      echo corrupt > "$2"
    else
      cat "$fixture/site/${path:-index.html}" > "$2"
    fi
    printf 200
    ;;
  codesign) [[ "$scenario" != unsigned ]] ;;
  xcrun) [[ "$1 $2" == "stapler validate" && "$scenario" != unstapled ]] ;;
  spctl) [[ "$scenario" != rejected ]] ;;
  lipo) if [[ "$scenario" == intel ]]; then echo x86_64; else echo arm64; fi ;;
  hdiutil)
    if [[ "$1" == attach ]]; then
      info="${!#}/CopyUp.app/Contents/Info.plist"
      mkdir -p "$(dirname "$info")"
      cp "$fixture/CopyUp/Supporting Files/Info.plist" "$info"
      plutil -replace CFBundleIdentifier -string tech.beisi.copyup.free "$info"
      plutil -replace CFBundleExecutable -string CopyUp "$info"
      case "$scenario" in
        CFBundleIdentifier) plutil -replace CFBundleIdentifier -string tech.beisi.copyup "$info" ;;
        CFBundle*) plutil -replace "$scenario" -string wrong "$info" ;;
      esac
    fi
    ;;
esac
MOCK
chmod +x bin/mock
for tool in npm ssh rsync curl codesign xcrun spctl lipo hdiutil; do ln -s mock "bin/$tool"; done

deploy() { bash web/scripts/deploy.sh "$@" > log 2>&1; }
export scenario
for scenario in unsigned unstapled rejected intel CFBundleIdentifier CFBundleExecutable CFBundleVersion CFBundleShortVersionString; do
  if deploy --dmg "chosen package.dmg" || [[ -e remote ]]; then
    echo "Expected rejection before upload: $scenario" >&2
    cat log >&2
    exit 1
  fi
done
scenario=valid
deploy || { cat log; exit 1; }
[[ "$(cat site/download/CopyUp.dmg)" == current ]]
deploy --dmg "chosen package.dmg" || { cat log; exit 1; }
cmp "chosen package.dmg" site/download/CopyUp.dmg
[[ "$(cat site/appcast.xml)" == feed && "$(cat site/download/previous.dmg)" == previous ]]
scenario=corrupt
if deploy --dmg "chosen package.dmg"; then exit 1; fi
grep -q '未通过下载校验' log
echo "Deployment checks passed"
