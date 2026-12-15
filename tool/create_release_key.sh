#!/usr/bin/env bash
# Creates Pawisdom's release signing key: a PKCS12 keystore with one RSA 4096 key
# (alias "pawisdom", valid 10,000 days) and a key.properties beside it, both outside git.
# The owner runs this once. It never overwrites an existing key and never prints the
# password. See docs/release.md for backups, recovery and where Gradle finds the file.
#
# Usage: tool/create_release_key.sh [--dir <folder>] [--dname <X.500 name>]
set -euo pipefail

dir="$HOME/.config/pawisdom/release"
dname="CN=Pawisdom"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir) dir="$2"; shift 2 ;;
    --dname) dname="$2"; shift 2 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

keytool_bin="$(command -v keytool || true)"
if [[ -z "$keytool_bin" && -n "${JAVA_HOME:-}" ]]; then keytool_bin="$JAVA_HOME/bin/keytool"; fi
if [[ -z "$keytool_bin" || ! -x "$keytool_bin" ]]; then
  echo "keytool not found. Install a JDK or set JAVA_HOME." >&2
  exit 1
fi

umask 077
mkdir -p "$dir"
dir="$(cd "$dir" && pwd -P)"
keystore="$dir/pawisdom-release.jks"
properties="$dir/key.properties"
for existing in "$keystore" "$properties"; do
  if [[ -e "$existing" ]]; then
    echo "Refusing to overwrite $existing. The release key must never be replaced; see docs/release.md." >&2
    exit 1
  fi
done

read -r -s -p "New keystore password (at least 12 characters): " password; echo >&2
read -r -s -p "Repeat the password: " repeat; echo >&2
if [[ "$password" != "$repeat" ]]; then
  echo "The passwords don't match. Nothing was created." >&2
  exit 1
fi
unset repeat
if (( ${#password} < 12 )); then
  echo "The password is shorter than 12 characters. Nothing was created." >&2
  exit 1
fi
if [[ "$password" == *\\* || "$password" != "${password#[[:space:]]}" || "$password" != "${password%[[:space:]]}" ]]; then
  echo "Use a password without backslashes or leading or trailing spaces (key.properties can't hold them). Nothing was created." >&2
  exit 1
fi

export PAWISDOM_STOREPASS="$password"
unset password
"$keytool_bin" -genkeypair -noprompt \
  -keystore "$keystore" -storetype PKCS12 \
  -alias pawisdom -keyalg RSA -keysize 4096 -validity 10000 \
  -dname "$dname" \
  -storepass:env PAWISDOM_STOREPASS -keypass:env PAWISDOM_STOREPASS >/dev/null

# PKCS12 keeps one password for the store and the key, so both entries repeat it.
{
  echo "storeFile=$keystore"
  echo "storePassword=$PAWISDOM_STOREPASS"
  echo "keyAlias=pawisdom"
  echo "keyPassword=$PAWISDOM_STOREPASS"
} > "$properties"
chmod 600 "$properties" "$keystore"

listing="$("$keytool_bin" -list -v -keystore "$keystore" -storepass:env PAWISDOM_STOREPASS -alias pawisdom)"
unset PAWISDOM_STOREPASS
sha256="$(printf '%s\n' "$listing" | sed -n 's/^[[:space:]]*SHA256: //p' | head -n1)"
sha1="$(printf '%s\n' "$listing" | sed -n 's/^[[:space:]]*SHA1: //p' | head -n1)"

cat <<EOF
Created the Pawisdom release key.
  Keystore:        $keystore
  key.properties:  $properties (mode 600)
  SHA-256:         $sha256
  SHA-1:           $sha1

Next steps (docs/release.md):
  1. Back up now, in two places: put the password and the keystore in your password
     manager, and put the keystore on an encrypted offline drive. Without them no
     later release can update installed copies of the app.
  2. Point Gradle at it: export PAWISDOM_KEY_PROPERTIES="$properties"
     (or copy key.properties to android/key.properties).
  3. Record the public fingerprint in the repository:
     echo $(printf '%s' "$sha256" | tr -d ':') > android/release-certificate.sha256
EOF
