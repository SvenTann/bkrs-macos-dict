#!/usr/bin/env bash
#
# install.sh — one-click installer for 大БКРС / БРуКС as native macOS
# Dictionary.app dictionaries, built from the daily DSL dump published at
# https://bkrs.info/downloads/daily/ .
#
# Usage:
#   ./install.sh                # install both dictionaries (default)
#   ./install.sh --bkrs         # Chinese -> Russian only
#   ./install.sh --bruks        # Russian -> Chinese only (with word-form search)
#   ./install.sh --no-inflect   # skip Russian inflection expansion (faster)
#
# Data source: bkrs.info ("базы можно использовать свободно в любых целях,
# можно указать данный сайт как источник" — https://bkrs.info/p47). This
# script only downloads and converts the data on the user's own machine; it
# does not redistribute any bkrs.info database itself.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$HOME/.bkrs-macos-dict"
DDK_DIR="$WORK_DIR/dict-dev-kit"
VENV_DIR="$WORK_DIR/venv"
BUILD_DIR="$WORK_DIR/build"
DSL_DIR="$WORK_DIR/dsl"

DO_BKRS=0
DO_BRUKS=0
INFLECT_RU=1

for arg in "$@"; do
  case "$arg" in
    --bkrs) DO_BKRS=1 ;;
    --bruks) DO_BRUKS=1 ;;
    --no-inflect) INFLECT_RU=0 ;;
    -h|--help)
      sed -n '2,15p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

if [ "$DO_BKRS" -eq 0 ] && [ "$DO_BRUKS" -eq 0 ]; then
  DO_BKRS=1
  DO_BRUKS=1
fi

log() { printf '\n\033[1;34m==>\033[0m %s\n' "$1"; }
die() { printf '\033[1;31mError:\033[0m %s\n' "$1" >&2; exit 1; }

# ---------------------------------------------------------------------------
log "Checking prerequisites"
# ---------------------------------------------------------------------------

[ "$(uname)" = "Darwin" ] || die "This installer only works on macOS."

if ! xcode-select -p >/dev/null 2>&1; then
  die "Xcode Command Line Tools not found. Run 'xcode-select --install' first, then re-run this script."
fi

command -v python3 >/dev/null 2>&1 || die "python3 not found."
command -v curl >/dev/null 2>&1 || die "curl not found."

mkdir -p "$WORK_DIR" "$DSL_DIR" "$BUILD_DIR"

# ---------------------------------------------------------------------------
log "Fetching Dictionary Development Kit (Apple's dictionary build tools)"
# ---------------------------------------------------------------------------

if [ ! -d "$DDK_DIR/bin" ]; then
  git clone --depth 1 https://github.com/nanoskript/dictionary-development-kit.git "$DDK_DIR"
else
  echo "Already present at $DDK_DIR, skipping."
fi

# ---------------------------------------------------------------------------
# Helper: download today's daily DSL dump for a given bkrs.info prefix
# ---------------------------------------------------------------------------

download_dsl() {
  local prefix="$1"      # dabkrs | dabruks
  local out_dsl="$2"
  local date_str
  date_str="$(date +%y%m%d)"
  local url="https://bkrs.info/downloads/daily/${prefix}_${date_str}.gz"
  local gz_path="$DSL_DIR/${prefix}_${date_str}.gz"

  echo "Downloading $url"
  curl --fail --retry 5 --retry-delay 3 -C - -o "$gz_path" "$url"
  gunzip -f -k "$gz_path"
  mv -f "${gz_path%.gz}" "$out_dsl"
}

# ---------------------------------------------------------------------------
# Helper: build & install one dictionary
#   $1 = internal id (bkrs | bruks)
#   $2 = display name (大БКРС | БРуКС)
#   $3 = bkrs.info daily-file prefix (dabkrs | dabruks)
#   $4 = index language (zh_CN | ru)
#   $5 = description language (ru | zh_CN)
#   $6 = extra dsl_to_apple_dict.py flags (e.g. --inflect-ru)
# ---------------------------------------------------------------------------

build_dictionary() {
  local id="$1" name="$2" prefix="$3" idx_lang="$4" desc_lang="$5" extra_flags="$6"
  local dsl_path="$DSL_DIR/${prefix}.dsl"
  local xml_path="$WORK_DIR/${prefix}.xml"
  local proj_dir="$BUILD_DIR/$id"

  log "[$name] Downloading today's DSL"
  download_dsl "$prefix" "$dsl_path"

  log "[$name] Converting DSL -> Apple Dictionary XML"
  # shellcheck disable=SC2086
  python3 "$SCRIPT_DIR/dsl_to_apple_dict.py" "$dsl_path" "$xml_path" --title "$name" $extra_flags

  log "[$name] Setting up build project"
  rm -rf "$proj_dir"
  cp -r "$DDK_DIR/project_templates" "$proj_dir"
  cp "$xml_path" "$proj_dir/MyDictionary.xml"

  cat > "$proj_dir/Makefile" <<EOF
DICT_NAME		=	"$name"
DICT_SRC_PATH		=	MyDictionary.xml
CSS_PATH		=	MyDictionary.css
PLIST_PATH		=	MyInfo.plist

DICT_BUILD_OPTS		=

DICT_BUILD_TOOL_DIR	=	"$DDK_DIR"
DICT_BUILD_TOOL_BIN	=	"\$(DICT_BUILD_TOOL_DIR)/bin"

DICT_DEV_KIT_OBJ_DIR	=	./objects
export	DICT_DEV_KIT_OBJ_DIR

DESTINATION_FOLDER	=	~/Library/Dictionaries
RM			=	/bin/rm

all:
	"\$(DICT_BUILD_TOOL_BIN)/build_dict.sh" \$(DICT_BUILD_OPTS) \$(DICT_NAME) \$(DICT_SRC_PATH) \$(CSS_PATH) \$(PLIST_PATH)

install:
	mkdir -p \$(DESTINATION_FOLDER)
	ditto --noextattr --norsrc \$(DICT_DEV_KIT_OBJ_DIR)/\$(DICT_NAME).dictionary \$(DESTINATION_FOLDER)/\$(DICT_NAME).dictionary
	touch \$(DESTINATION_FOLDER)

clean:
	\$(RM) -rf \$(DICT_DEV_KIT_OBJ_DIR)
EOF

  cat > "$proj_dir/MyInfo.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>English</string>
	<key>CFBundleIdentifier</key>
	<string>info.bkrs.dictionary.$id</string>
	<key>CFBundleName</key>
	<string>$name</string>
	<key>CFBundleShortVersionString</key>
	<string>$(date +%Y.%m.%d)</string>
	<key>DCSDictionaryCopyright</key>
	<string>BKRS.info</string>
	<key>DCSDictionaryManufacturerName</key>
	<string>BKRS.info</string>
	<key>DCSDictionaryPrimaryLanguage</key>
	<string>$idx_lang</string>
	<key>DCSDictionaryLanguages</key>
	<array>
		<dict>
			<key>DCSDictionaryIndexLanguage</key>
			<string>$idx_lang</string>
			<key>DCSDictionaryDescriptionLanguage</key>
			<string>$desc_lang</string>
		</dict>
	</array>
	<key>DCSDictionaryFrontMatterReferenceID</key>
	<string>front_back_matter</string>
	<key>DCSDictionaryPrefsHTML</key>
	<string>MyDictionary_prefs.html</string>
	<key>DCSDictionaryXSL</key>
	<string>MyDictionary.xsl</string>
	<key>DCSDictionaryDefaultPrefs</key>
	<dict>
		<key>pronunciation</key>
		<string>0</string>
		<key>display-column</key>
		<string>1</string>
		<key>display-picture</key>
		<string>1</string>
		<key>version</key>
		<string>1</string>
	</dict>
	<key>DCSDictionaryUseSystemAppearance</key>
	<true/>
</dict>
</plist>
EOF

  log "[$name] Compiling (this can take 10-20 minutes for large dictionaries, this is normal)"
  ( cd "$proj_dir" && make )

  log "[$name] Removing any previous version and installing"
  rm -rf "$HOME/Library/Dictionaries/$name.dictionary"
  ( cd "$proj_dir" && make install )
}

if [ "$DO_BRUKS" -eq 1 ]; then
  extra=""
  if [ "$INFLECT_RU" -eq 1 ]; then
    log "Setting up Python venv for Russian morphology (pymorphy3)"
    if [ ! -d "$VENV_DIR" ]; then
      python3 -m venv "$VENV_DIR"
    fi
    # shellcheck disable=SC1091
    source "$VENV_DIR/bin/activate"
    pip install --quiet --upgrade pip
    pip install --quiet pymorphy3 pymorphy3-dicts-ru
    extra="--inflect-ru"
  fi
  build_dictionary "bruks" "БРуКС" "dabruks" "ru" "zh_CN" "$extra"
  if [ "$INFLECT_RU" -eq 1 ]; then
    deactivate 2>/dev/null || true
  fi
fi

if [ "$DO_BKRS" -eq 1 ]; then
  build_dictionary "bkrs" "大БКРС" "dabkrs" "zh_CN" "ru" ""
fi

# ---------------------------------------------------------------------------
log "Refreshing Dictionary.app / system Look Up service"
# ---------------------------------------------------------------------------

osascript -e 'quit app "Dictionary"' >/dev/null 2>&1 || true
rm -f "$HOME/Library/Caches/com.apple.DictionaryServices/DictionaryCache.plist" 2>/dev/null || true
pkill -f DictionaryServiceHelper >/dev/null 2>&1 || true

cat <<'EOF'

Done!

Open Dictionary.app and check Settings > Dictionaries to make sure the new
dictionaries are enabled. Manual search in Dictionary.app should work right
away.

IMPORTANT: for the system-wide "Look Up" gesture (three-finger tap / Force
Touch, Control+Command+D) to pick up the new dictionaries, macOS needs to
rescan its dictionary cache. If Look Up still shows stale results, log out
and log back in (or restart your Mac) once.

EOF
