#!/usr/bin/env bash
set -euo pipefail

dmg=""
if [[ $# -ne 0 ]]; then
  if [[ $# -ne 2 || "$1" != "--dmg" || "$2" != *.dmg || ! -f "$2" ]]; then
    echo "用法：npm run deploy [-- --dmg <已公证的安装包.dmg>]" >&2
    exit 2
  fi
  dmg="$2"
  [[ "$dmg" == /* ]] || dmg="$PWD/$dmg"
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

key="${DEPLOY_SSH_KEY:-$HOME/.ssh/id_ed25519_beisi_cicd}"
host="${DEPLOY_HOST:-root@121.41.119.56}"
dest="${DEPLOY_DEST:-/opt/1panel/www/sites/copyup.beisi.tech/index}"
site_url="${DEPLOY_URL:-https://copyup.beisi.tech/}"
ssh_cmd=(ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$key")

if [[ ! -f "$key" ]]; then
  echo "找不到 SSH 私钥: $key" >&2
  exit 1
fi

work="$(mktemp -d)"
volume="$work/volume"
mounted=false
cleanup() {
  if [[ "$mounted" == true ]]; then
    hdiutil detach "$volume" || return 1
  fi
  rm -rf "$work"
}
trap cleanup EXIT

# Only publish these site files. Sparkle feeds and versioned releases live separately.
sources=(dist/assets dist/apple-touch-icon.png dist/favicon.png dist/robots.txt
  dist/info.css dist/privacy dist/license dist/support dist/index.html)
if [[ -n "$dmg" ]]; then
  echo "验证官网安装包: $dmg"
  mkdir -m 755 "$work/download"
  package="$work/download/CopyUp.dmg"
  cp "$dmg" "$package"
  chmod 644 "$package"
  developer_id='=anchor apple generic and certificate leaf[subject.OU] = "LQ97GA8LY8" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
  codesign --verify --strict -R "$developer_id" "$package"
  xcrun stapler validate "$package"
  spctl -a -vv -t open --context context:primary-signature "$package"

  hdiutil attach "$package" -nobrowse -readonly -mountpoint "$volume"
  mounted=true
  app="$volume/CopyUp.app"
  info="$app/Contents/Info.plist"
  codesign --verify --deep --strict "$app"
  codesign --verify -R "$developer_id and identifier \"tech.beisi.copyup.free\"" "$app"
  spctl -a -vv -t exec "$app"
  identifier="$(plutil -extract CFBundleIdentifier raw "$info")"
  executable="$(plutil -extract CFBundleExecutable raw "$info")"
  archs="$(lipo -archs "$app/Contents/MacOS/CopyUp")"
  if [[ "$identifier" != tech.beisi.copyup.free || "$executable" != CopyUp || "$archs" != arm64 ]]; then
    echo "安装包必须包含 Apple Silicon 官网版 CopyUp" >&2
    exit 1
  fi
  for field in CFBundleShortVersionString CFBundleVersion; do
    expected="$(plutil -extract "$field" raw "../CopyUp/Supporting Files/Info.plist")"
    actual="$(plutil -extract "$field" raw "$info")"
    if [[ -z "$expected" || "$actual" != "$expected" ]]; then
      echo "$field 与当前官网版不符，期望 ${expected}，实际 $actual" >&2
      exit 1
    fi
  done
  hdiutil detach "$volume"
  mounted=false
  package_hash="$(shasum -a 256 < "$package")"
  sources+=("$work/download")
fi

echo "本机构建"
npm run build

pages=(info.css license/index.html {privacy,support}/{,en/}index.html)
for file in dist/index.html "${pages[@]/#/dist/}"; do
  if [[ ! -s "$file" ]]; then
    echo "构建产物缺少 $file，已停止上传" >&2
    exit 1
  fi
done

echo "确认服务器目录"
"${ssh_cmd[@]}" "$host" "test \"\$(readlink -f '$dest')\" = '/opt/1panel/www/sites/copyup.beisi.tech/index'"

echo "上传构建产物"
rsync -azc --exclude '.DS_Store' \
  -e "ssh -o BatchMode=yes -o IdentitiesOnly=yes -i ${key}" \
  "${sources[@]}" "${host}:${dest}/"

echo "检查线上页面"
body_file="$work/index.html"

status="$(curl -sS --max-time 20 -o "$body_file" -w '%{http_code}' "$site_url")"
if [[ "$status" != "200" ]]; then
  echo "线上访问失败: $site_url 返回 HTTP $status" >&2
  exit 1
fi

phrases=(
  "简单优雅的剪切板工具"
  "官网版免费，保存 10 条历史和 5 条收藏。"
  "剪切板内容均本地处理，不上传云端。"
)
for phrase in "${phrases[@]}"; do
  if ! grep -q "$phrase" "$body_file"; then
    echo "线上页面缺少：$phrase" >&2
    exit 1
  fi
done

asset="$(sed -nE 's/.*href="\.\/(assets\/[^"]+\.css)".*/\1/p' "$body_file" | head -n 1)"
if [[ -z "$asset" ]]; then
  echo "线上页面没有找到样式文件" >&2
  exit 1
fi

asset_status="$(curl -sS --max-time 20 -o /dev/null -w '%{http_code}' "${site_url}${asset}")"
if [[ "$asset_status" != "200" ]]; then
  echo "样式文件访问失败: ${site_url}${asset} 返回 HTTP $asset_status" >&2
  exit 1
fi

if [[ -n "$dmg" ]]; then
  download_status="$(curl -sS --max-time 60 -o "$work/downloaded.dmg" -w '%{http_code}' "${site_url}download/CopyUp.dmg")"
  download_hash="$(shasum -a 256 < "$work/downloaded.dmg")"
  if [[ "$download_status" != 200 || "$download_hash" != "$package_hash" ]]; then
    echo "线上安装包未通过下载校验（HTTP ${download_status}），请检查下载地址和文件内容" >&2
    exit 1
  fi
fi

for page in "${pages[@]}"; do
  curl -fsSL --max-time 20 -o "$body_file" "${site_url}${page%index.html}"
  if ! cmp -s "dist/$page" "$body_file"; then
    echo "线上页面与本地构建不一致: $page" >&2
    exit 1
  fi
done

echo "部署完成: $site_url"
