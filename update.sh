#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$(realpath "$0")")"

BASE="https://packages.microsoft.com/ubuntu/24.04/prod"
DIST="noble"
INDEX="main/binary-amd64/Packages.gz"
FINGERPRINT="BC528686B50D79E339D3721CEB3E94ADBE1229CF"

WORK=$(mktemp -d)
OUTPUT=""

cleanup() {
  rm -rf "$WORK"
  if [[ -n "$OUTPUT" ]]; then
    rm -f "$OUTPUT"
  fi
}

trap cleanup EXIT

export GNUPGHOME="$WORK/gnupg"
mkdir -m 700 "$GNUPGHOME"

download() {
  curl --fail --silent --show-error --location \
    --proto '=https' --proto-redir '=https' \
    --retry 3 "$1" -o "$2"
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

echo "Checking Microsoft signing key..."

KEYS=$(gpg --batch --with-colons --show-keys keys/microsoft.asc)

ACTUAL=$(awk -F: '
  $1 == "pub" { primary=1; next }
  $1 == "fpr" && primary {
    print $10
    primary=0
  }
' <<< "$KEYS")

[[ "$ACTUAL" == "$FINGERPRINT" ]] ||
  die "Unexpected signing key fingerprint"

gpg --batch --dearmor \
  --output "$WORK/microsoft.gpg" \
  keys/microsoft.asc

echo "Downloading signed repository metadata..."

download "$BASE/dists/$DIST/InRelease" \
  "$WORK/InRelease"

gpgv \
  --keyring "$WORK/microsoft.gpg" \
  --status-fd 1 \
  --output "$WORK/Release" \
  "$WORK/InRelease" > "$WORK/signature-status"

awk -v fingerprint="$FINGERPRINT" '
  $2 == "VALIDSIG" && $3 == fingerprint { valid=1 }
  END { exit !valid }
' "$WORK/signature-status" ||
  die "Unexpected repository signature"

echo "Checking repository metadata freshness..."

RELEASE_DATE=$(sed -n 's/^Date: //p' "$WORK/Release")
RELEASE_TS=$(date -u -d "$RELEASE_DATE" +%s)
NOW=$(date -u +%s)

MAX_AGE=$((7 * 24 * 60 * 60))

(( RELEASE_TS <= NOW + 300 )) ||
  die "Repository metadata is dated in the future"

(( NOW - RELEASE_TS <= MAX_AGE )) ||
  die "Repository metadata is older than seven days"

VALID_UNTIL=$(sed -n 's/^Valid-Until: //p' "$WORK/Release")

if [[ -n "$VALID_UNTIL" ]]; then
  (( NOW <= $(date -u -d "$VALID_UNTIL" +%s) )) ||
    die "Repository metadata has expired"
fi

grep -qx "Codename: $DIST" "$WORK/Release" ||
  die "Unexpected repository codename"

echo "Downloading verified package index..."

INDEX_HASH=$(awk -v path="$INDEX" '
  /^SHA256:$/ { section=1; next }
  /^[^ ]/ { section=0 }
  section && $3 == path { print $1 }
' "$WORK/Release")

[[ "$INDEX_HASH" =~ ^[a-f0-9]{64}$ ]] ||
  die "Invalid package index hash"

download \
  "$BASE/dists/$DIST/main/binary-amd64/by-hash/SHA256/$INDEX_HASH" \
  "$WORK/Packages.gz"

printf '%s  %s\n' \
  "$INDEX_HASH" "$WORK/Packages.gz" |
  sha256sum --check

gzip -dc "$WORK/Packages.gz" > "$WORK/Packages"

echo "Finding latest Microsoft Defender release..."

awk '
  BEGIN { RS=""; FS="\n" }

  {
    package=version=arch=filename=hash=""

    for (i=1; i<=NF; i++) {
      if ($i ~ /^Package: /)
        package=substr($i, 10)
      if ($i ~ /^Version: /)
        version=substr($i, 10)
      if ($i ~ /^Architecture: /)
        arch=substr($i, 15)
      if ($i ~ /^Filename: /)
        filename=substr($i, 11)
      if ($i ~ /^SHA256: /)
        hash=substr($i, 9)
    }

    if (package == "mdatp" && arch == "amd64")
      printf "%s\t%s\t%s\n", version, filename, hash
  }
' "$WORK/Packages" > "$WORK/candidates"

LATEST=""
FILENAME=""
HASH=""

while IFS=$'\t' read -r version filename hash; do
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    die "Unexpected package version"

  [[ "$hash" =~ ^[a-f0-9]{64}$ ]] ||
    die "Invalid package hash"

  [[ "$filename" == "pool/main/m/mdatp/mdatp_${version}_amd64.deb" ]] ||
    die "Unexpected package filename"

  if [[ -z "$LATEST" ]] ||
    dpkg --compare-versions "$version" gt "$LATEST"; then
    LATEST="$version"
    FILENAME="$filename"
    HASH="$hash"
  elif [[ "$version" == "$LATEST" && "$hash" != "$HASH" ]]; then
    die "Conflicting hashes for the same version"
  fi
done < "$WORK/candidates"

[[ -n "$LATEST" ]] ||
  die "No Microsoft Defender package found"

CURRENT=$(jq -er '.version' sources.json)

echo "Current version: $CURRENT"
echo "Latest version:  $LATEST"

if dpkg --compare-versions "$LATEST" lt "$CURRENT"; then
  die "Refusing automatic downgrade"
fi

URL="$BASE/$FILENAME"
SRI="sha256-$(printf '%s' "$HASH" | xxd -r -p | base64 -w0)"

if [[ "$LATEST" == "$CURRENT" ]]; then
  CURRENT_HASH=$(jq -er '."x86_64-linux".hash' sources.json)
  CURRENT_URL=$(jq -er '."x86_64-linux".url' sources.json)

  [[ "$CURRENT_HASH" == "$SRI" ]] ||
    die "Hash changed without a version bump"

  [[ "$CURRENT_URL" == "$URL" ]] ||
    die "URL changed without a version bump"

  echo "Already up to date. Source metadata verified."
  exit 0
fi

echo "Downloading and verifying new package..."

download "$URL" "$WORK/mdatp.deb"

printf '%s  %s\n' "$HASH" "$WORK/mdatp.deb" |
  sha256sum --check

OUTPUT=$(mktemp ./sources.json.XXXXXX)

jq -n \
  --arg version "$LATEST" \
  --arg url "$URL" \
  --arg hash "$SRI" \
  '{
    version: $version,
    "x86_64-linux": {
      url: $url,
      hash: $hash
    }
  }' > "$OUTPUT"

chmod 0644 "$OUTPUT"
mv -f "$OUTPUT" sources.json
OUTPUT=""

echo "Updated Microsoft Defender: $CURRENT -> $LATEST"
