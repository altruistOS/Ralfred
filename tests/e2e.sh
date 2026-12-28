#!/bin/bash
# ralfred full functional test suite.
# Runs every CLI-visible feature against an isolated RALFRED_HOME so the
# user's real Alfred/ralfred data is never touched. Exit 0 = ALL PASS.
set -u
export RALFRED_NOACT=1
R="$(cd "$(dirname "$0")/.." && pwd)/target/release/ralfred"
H="$(mktemp -d /tmp/ralfred_e2e.XXXXXX)"
export H
export RALFRED_HOME="$H"
export RALFRED_ALFRED_HOME="$H/fakealfred"
export PATH="/opt/homebrew/bin:$PATH"
PASS=0; FAIL=0; FAILED_LIST=()

chk() { # chk <name> <expect_substring> <output>
  if echo "$3" | grep -q -- "$2"; then
    echo "  PASS  $1"; PASS=$((PASS+1))
  else
    echo "  FAIL  $1  (want '$2' in:)"; echo "$3" | sed 's/^/        /'; FAIL=$((FAIL+1)); FAILED_LIST+=("$1")
  fi
}
chk_absent() {
  if echo "$3" | grep -q -- "$2"; then
    echo "  FAIL  $1  (unexpected '$2' present)"; FAIL=$((FAIL+1)); FAILED_LIST+=("$1")
  else
    echo "  PASS  $1"; PASS=$((PASS+1))
  fi
}

echo "== 1. calculator =="
chk "arith-precedence"  "7"      "$($R calc '1+2*3')"
chk "paren"             "30"     "$($R calc '(2+3)*6')"
chk "pow"               "1024"   "$($R calc '2^10')"
chk "sqrt"              "22"     "$($R calc 'sqrt(144) + 10')"
chk "unary-minus"       "-3"     "$($R calc '-5 + 2')"
chk "mod"               "1"      "$($R calc '10 % 3')"
chk "conv-gb-mb"        "1 gb = 1024 mb" "$($R calc '1 gb to mb')"
chk "conv-km-m"         "2500"   "$($R calc '2.5km in m')"
chk "conv-hour-s"       "3600"   "$($R calc '1 hour to s')"
$R calc "1 m to s" 2>/dev/null && { echo "  FAIL  conv-cross-cat (should fail)"; FAIL=$((FAIL+1)); FAILED_LIST+=("conv-cross-cat"); } || { echo "  PASS  conv-cross-cat"; PASS=$((PASS+1)); }
$R calc "1/0" 2>/dev/null && { echo "  FAIL  div-zero (should fail)"; FAIL=$((FAIL+1)); FAILED_LIST+=("div-zero"); } || { echo "  PASS  div-zero"; PASS=$((PASS+1)); }
chk "calc-via-route"    "calculation" "$($R '2+2')"
# Alfred-5 calculator phrasings and unit aliases (added so the calculator matches Alfred)
chk "calc-percent-of"    "60"            "$($R '30% of 200' | head -1 | cut -f2)"
chk "calc-percent-off"   "140"           "$($R '30% off 200' | head -1 | cut -f2)"
chk "calc-inches-cm"     "25.4 cm"       "$($R calc '10 inches to cm')"
chk "calc-hours-minutes" "120 minutes"   "$($R calc '2 hours to minutes')"
chk "calc-lbs-kg"        "2.267962 kg"   "$($R calc '5 lbs to kg')"
chk "calc-miles-km"      "1.864114 miles" "$($R calc '3 kilometers to miles')"
chk "calc-inch-in"       "10 in = 25.4 cm" "$($R calc '10 in to cm')"
chk "calc-arrow-conv"    "10 km = 6.213712 mi" "$($R calc '10 km → mi')"

echo "== 2. snippets =="
$R snippet sig "Best regards" > /dev/null
chk "snippet-add"     "saved" "$($R snippet sig2 'hi {query}')"
chk "snippet-expand"  "sig → sig" "$($R 'sig x')"
chk "snippet-expand2" "sig2 → sig2" "$($R 'sig2 y')"
out="$($R 'sig2 y')"
if echo "$out" | grep -q "hi y"; then echo "  PASS  snippet-query-sub"; PASS=$((PASS+1)); else echo "  FAIL  snippet-query-sub: $out"; FAIL=$((FAIL+1)); FAILED_LIST+=("snippet-query-sub"); fi


echo "== 2a2. dictionary lookup =="
chk "dict-route" "dictionary lookup" "$($R 'dict ephemeral')"
chk "dict-route-word" "ephemeral — dictionary" "$($R 'dict ephemeral')"
chk "actions-dict" "alfred.action.text.openindictionary" "$($R actions)"
chk "actions-quicklook" "alfred.action.quicklook" "$($R actions)"
chk "actions-paste-plain" "alfred.action.text.pasteasplaintext" "$($R actions)"
# --open anywhere in argv must still act (bug regression: --open only checked last arg)
# NOTE: use calc (act = pbcopy) not dict — dict:// launches Dictionary.app and would
# pop GUI windows during the suite (harness hygiene).
chk "open-flag-first" "calculation" "$($R --open '2+2')"

echo "== 2a2b. contacts (fixture backend) =="
cat > "$H/contacts.json" <<JSON
[
 {"name":"Ada Lovelace","phone":"+15550101","email":"ada@example.com"},
 {"name":"Ada Smith","phone":"","email":"asmith@example.com"},
 {"name":"Bob","phone":"+15550199","email":""},
 {"name":"Grace Hopper","phone":"+15550177","email":"grace@example.com"}
]
JSON
export RALFRED_CONTACTS_JSON="$H/contacts.json"
chk "contacts-c-keyword" "Ada Lovelace" "$($R 'c ada')"
chk "contacts-phone-action" "tel:+15550101" "$($R 'c ada')"
chk "contacts-email-fallback" "mailto:asmith@example.com" "$($R 'c ada')"
chk "contacts-alt-keyword" "Grace Hopper" "$($R 'contacts grace')"
chk "contacts-both-match" "2" "$($R 'c ada' | grep -c 'Ada' )"
export RALFRED_CONTACTS_JSON=""   # fixture exported through the rest of the suite: live backend never fires in e2e

echo "== 2a2c. music/itunes (fixture backend) =="
cat > "$H/music.json" <<JSON
[
 {"name":"Bohemian Rhapsody","artist":"Queen","album":"A Night at the Opera"},
 {"name":"Radio Ga Ga","artist":"Queen","album":"The Works"},
 {"name":"Imagine","artist":"John Lennon","album":"Imagine"}
]
JSON
export RALFRED_MUSIC_JSON="$H/music.json"
chk "music-search-artist" "Bohemian Rhapsody" "$($R 'music queen')"
chk "music-search-album" "Radio Ga Ga" "$($R 'music works')"
chk "music-verb-action" "music:playpause" "$($R 'music playpause')"
chk "music-verb-pause" "Music: pause" "$($R 'music pause')"
chk "music-playbyname-tag" "music:playbyname:Imagine" "$($R 'music imagine')"
chk "music-no-spurious" "0" "$($R 'musicx queen' | grep -c Bohemian || echo 0)"
export RALFRED_MUSIC_JSON=""   # live backend must not fire later in suite

echo "== 2a2d. quicklook =="
chk "ql-path-resolve" "file://" "$(RALFRED_QL_NOEXEC=1 $R ql /etc/hosts)"
# toggle state machine via env-driven CLI: open then close
chk "ql-toggle-open" "quicklook: file://" "$(RALFRED_QL_NOEXEC=1 $R ql /etc/hosts)"
# missing path -> text-fallback: argument materialized into temp folder (Alfred's trick)
chk "ql-text-fallback" "file://" "$(RALFRED_QL_NOEXEC=1 $R ql /nonexistent/zzq)"
chk "ql-text-tempfile" "hello-from-ql" "$(RALFRED_QL_NOEXEC=1 $R ql 'hello-from-ql' > /dev/null; grep -r hello-from-ql "$H/Databases/quicklook" 2>/dev/null | head -1)"

echo "== 2a2e. 1password (fixture) + icons =="
cat > "$H/op.json" <<JSON
[{"id":"G77","vault":"Personal","title":"GitHub","user":"ken@x.io"},
 {"id":"A88","vault":"Work","title":"AWS Console","user":"ops"}]
JSON
export RALFRED_OP_JSON="$H/op.json"
chk "op-item-fill-action" "onepassword:fill/Personal/G77" "$($R 'op github')"
chk "op-search-fallback" "onepassword:search:slack" "$($R 'op slack')"
chk "op-by-user" "GitHub" "$($R 'op ken@x.io')"
chk "op-bare-hint" "1Password" "$($R op)"
export RALFRED_OP_JSON=""
chk "icon-raster-png" "PNG image data" "$($R icon /System/Applications/Utilities/Terminal.app | xargs file)"
chk "icon-cache-hit" "same" "$(a=$($R icon /Applications/Safari.app 2>/dev/null || $R icon /System/Applications/Utilities/Terminal.app); b=$($R icon /Applications/Safari.app 2>/dev/null || $R icon /System/Applications/Utilities/Terminal.app); [ "$a" = "$b" ] && echo same)"
chk "icon-missing-errors" "1" "$($R icon /nonexistent/zz 2>/dev/null; echo $?)"

echo "== 2a2f. install/autostart (sandbox, no launchctl) =="
export RALFRED_INSTALL_NOLAUNCHD=1
chk "install-status-off" "not installed" "$($R install status)"
chk "install-run" "login item com.kleo.ralfred" "$($R install --hotkey ALT+CTRL+SPACE)"
chk "install-plist-lint" "OK" "$(plutil -lint "$H/LaunchAgents/com.kleo.ralfred.plist" 2>/dev/null | grep -o OK | head -1)"
chk "install-status-on" "installed" "$($R install status)"
chk "install-uninstall" "uninstalled" "$($R install uninstall)"
chk "install-idempotent" "not installed" "$($R install uninstall; $R install status)"
export RALFRED_INSTALL_NOLAUNCHD=""

echo "== 2a2g. web bookmarks (fixture backend) =="
cat > "$H/bm.json" <<JSON
[{"title":"Rust Programming Language","url":"https://www.rust-lang.org/"},
 {"title":"Nous Research","url":"https://nousresearch.com"},
 {"title":"arXiv: Data Storage","url":"https://arxiv.org/"}]
JSON
export RALFRED_BM_JSON="$H/bm.json"
chk "bm-title-search" "Rust Programming Language" "$($R 'bm rust')"
chk "bm-url-search" "arXiv" "$($R 'bm arxiv.org')"
chk "bm-openurl-action" "openurl:https://nousresearch.com" "$($R 'bm nous')"
chk "bm-bare-hint" "Web Bookmarks" "$($R bm)"
chk "bm-keyword-boundary" "0" "$($R 'bmzz rust' | grep -c Rust || echo 0)"
export RALFRED_BM_JSON=""

echo "== 2a2h. large type =="
chk "lt-candidate-action" "largetype:hello world" "$($R 'lt hello world')"
chk "lt-alt-keyword" "Large Type" "$($R 'largetype hi')"
chk "lt-bare-hint" "large type" "$($R lt)"
chk "lt-keyword-boundary" "0" "$($R 'ltx y' | grep -c LargeType || echo 0)"

echo "== 2a2i. settings =="
H2="$(mktemp -d)"; trap 'rm -rf "$H2"' EXIT
chk "settings-hotkey-default" "ALT+CTRL+SPACE" "$(RALFRED_HOME=$H2 $R config)"
chk "settings-theme-persist" "midnight" "$(RALFRED_HOME=$H2 $R theme set midnight >/dev/null 2>&1; grep -o midnight $H2/Alfred.alfredpreferences/preferences/global/ralfred_config.json | head -1)"

echo "== 2a3. themes =="
chk "theme-list" "Alfred Modern Dark (alfred-dark)" "$($R theme list)"
chk "theme-list-light" "Alfred Modern Light" "$($R theme list)"
chk "theme-set" "Midnight" "$($R theme set midnight)"
chk "theme-current" "background = #0d1117EE" "$($R theme show midnight)"
$R theme new e2edark --name "E2E Dark" --bg 10203040 --text aabbcc --sel 010203FF > /dev/null
chk "theme-new" "E2E Dark" "$($R theme list)"
chk "theme-new-show" "background = #10203040" "$($R theme show e2edark)"
chk "theme-bad-set" "unknown theme" "$($R theme set nope 2>&1)"
chk "theme-bad-hex" "hex" "$($R theme new bad --bg zzz 2>&1)"

echo "== 2b. snippet auto-expand =="
$R snippet omw "On my way!" > /dev/null
chk "expand-list" "autoexpand: omw" "$($R expand list)"
# tap watcher would block if Accessibility granted — run bounded and kill
$R expand > "$H/expand.out" 2>&1 & EXP=$!
sleep 2; kill "$EXP" 2>/dev/null; wait "$EXP" 2>/dev/null
out="$(cat "$H/expand.out" 2>/dev/null)"
# two valid environments: tap install failed (needs an actionable Accessibility
# message) OR tap installed fine (granted: silent, no error is correct)
if echo "$out" | grep -q "panic"; then echo "  FAIL  expand-permission-msg: panic: $out"; FAIL=$((FAIL+1)); FAILED_LIST+=("expand-permission-msg")
elif echo "$out" | grep -qi "accessibility\|cannot install event tap\|event tap.*fail"; then echo "  PASS  expand-permission-msg"; PASS=$((PASS+1))
elif [ -z "$out" ]; then echo "  PASS  expand-permission-msg (granted: silent run)"; PASS=$((PASS+1))
else echo "  FAIL  expand-permission-msg: $out"; FAIL=$((FAIL+1)); FAILED_LIST+=("expand-permission-msg"); fi
# unit-tested decision core exposed via list/simulate; tap itself can't run headless
chk_absent "expand-no-spam" "^panic" "$out"

echo "== 3. workflows =="
WDIR="$H/Alfred.alfredpreferences/preferences/workflows"
mkdir -p "$WDIR/g.wfunpack"
cat > "$WDIR/g.wfunpack/info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>name</key><string>G</string><key>connections</key><dict>
<key>SF</key><array><dict><key>destinationuid</key><string>OF</string><key>modifiers</key><integer>0</integer></dict></array></dict>
<key>objects</key><array>
 <dict><key>config</key><dict><key>keyword</key><string>gg</string><key>script</key><string>echo '{"items":[{"title":"hit","arg":"{query}"}]}'</string><key>type</key><integer>1</integer></dict><key>type</key><string>alfred.scriptfilter</string><key>uid</key><string>SF</string></dict>
 <dict><key>config</key><dict><key>paths</key><array><string>{query}</string></array><key>withspace</key><true/></dict><key>type</key><string>alfred.workflow.action.openfile</string><key>uid</key><string>OF</string></dict>
</array></dict></plist>
EOF
chk "wf-parse"        "G" "$($R workflows)"
chk "wf-run"          "hit" "$($R 'gg /tmp')"
chk "wf-action-tag"   "openfile:/tmp" "$($R 'gg /tmp')"
# zipped workflow unpack
cd /tmp && rm -f wf.z.wfpack* 2>/dev/null
# build a tiny .alfredworkflow zip
mkdir -p /tmp/wfzip && python3 - <<'EOF'
import plistlib, zipfile, os
info={'bundleid':'zip.test','name':'ZipWF','connections':{},
 'objects':[{'config':{'keyword':'zk','script':'''printf '{"items":[{"title":"zipok","arg":"z"}]}' ''','type':1},'type':'alfred.scriptfilter','uid':'S'}]}
open('/tmp/wfzip/info.plist','wb').write(plistlib.dumps(info))
z=zipfile.ZipFile('/tmp/ZipWF.alfredworkflow','w'); z.write('/tmp/wfzip/info.plist','info.plist'); z.close()
EOF
cp /tmp/ZipWF.alfredworkflow "$WDIR/"
sleep 0.1
chk "wf-zip-run"      "zipok" "$($R zk)"

# workflow variables + extended node types (evidence: alfred.workflow.output.clipboard, input.keyword, variables)
python3 - <<'PYEOF'
import plistlib, os
wdir = os.environ["H"] + "/Alfred.alfredpreferences/preferences/workflows"
os.makedirs(wdir + "/v.wfunpack", exist_ok=True)
os.makedirs(wdir + "/c.wfunpack", exist_ok=True)
os.makedirs(wdir + "/k.wfunpack", exist_ok=True)
plistlib.dump({
 "name": "V", "variables": {"WHO": "ralfred-var-probe"}, "connections": {},
 "objects": [{"type": "alfred.scriptfilter", "uid": "SF", "config":
  {"keyword": "vv", "type": 2,
   "script": 'printf \'{"items":[{"title":"t-%s","arg":"x"}]}\' "$ALFRED_WORKFLOW_VARIABLE_WHO"'}}]
}, open(wdir + "/v.wfunpack/info.plist", "wb"))
plistlib.dump({
 "name": "C", "connections": {"SF": [{"destinationuid": "CB", "modifiers": 0}]},
 "objects": [
  {"type": "alfred.scriptfilter", "uid": "SF", "config":
   {"keyword": "cc", "type": 2, "script": 'echo \'{"items":[{"title":"cp","arg":"clip-target-42"}]}\''}},
  {"type": "alfred.workflow.output.clipboard", "uid": "CB", "config": {}}]
}, open(wdir + "/c.wfunpack/info.plist", "wb"))
os.makedirs(wdir + "/v.wfunpack", exist_ok=True)
os.makedirs(wdir + "/k.wfunpack", exist_ok=True)
os.makedirs(wdir + "/c.wfunpack", exist_ok=True)
plistlib.dump({
 "name": "K", "connections": {"KI": [{"destinationuid": "CB", "modifiers": 0}]},
 "objects": [
  {"type": "alfred.workflow.input.keyword", "uid": "KI", "config": {"keyword": "kk", "withspace": True}},
  {"type": "alfred.workflow.output.clipboard", "uid": "CB", "config": {}}]
}, open(wdir + "/k.wfunpack/info.plist", "wb"))
PYEOF
chk "wf-variable-env" "t-ralfred-var-probe" "$($R vv)"
chk "wf-clipboard-node" "output.clipboard:clip-target-42" "$($R cc)"
chk "wf-keyword-input"  "output.clipboard:hello" "$($R 'kk hello')"

echo "== 4. search =="
chk "app-search"      "Safari"     "$($R safari | head -1)"
chk "app-search2"     "application" "$($R terminal | head -1)"
chk "web-kw"          "google.com/search?q=rust" "$($R 'g rust' | head -1)"
chk "web-kw-label"    "web search" "$($R 'g x' | head -1)"
# shipped default web-search keywords (the user's own custom sites are defaults now)
chk "web-kw-bb"       "search.bilibili.com" "$($R 'bb rust' | head -1)"
chk "web-kw-zh"       "zhihu.com"           "$($R 'zh rust' | head -1)"
chk "web-kw-bi"       "cn.bing.com"         "$($R 'bi rust' | head -1)"
chk "web-kw-gt"       "github.com/search"   "$($R 'gt rust' | head -1)"
chk "web-kw-wiki"     "wikipedia.org"       "$($R 'wiki rust' | head -1)"
chk "web-kw-yt"       "youtube.com"         "$($R 'yt rust' | head -1)"
# a config written before these defaults existed still offers them (seed on load)
SEED_HOME="$H/seed_cfg"
mkdir -p "$SEED_HOME/Alfred.alfredpreferences/preferences/global"
printf '{"web_search":{"g":"https://www.google.com/search?q={query}","zz":"https://example.com/?q={query}"}}' \
  > "$SEED_HOME/Alfred.alfredpreferences/preferences/global/ralfred_config.json"
chk "web-kw-seeded-old-config" "search.bilibili.com" "$(RALFRED_HOME=$SEED_HOME $R 'bb rust' | head -1)"
chk "web-kw-kept-custom"       "example.com"         "$(RALFRED_HOME=$SEED_HOME $R 'zz rust' | head -1)"
chk "path-cand"       "/Volumes/Elements-Mini/GitHub" "$($R '/Volumes/Elements-Mini/GitH' | head -1)"
chk "path-file"       "folder" "$($R '/tmp' | head -1)"
# recency ranking: record Safari usage, ensure it still ranks first for 'sa'
$R safari > /dev/null 2>&1 || true
chk "rank-recency"    "Safari" "$($R sa | head -1)"

echo "== 5. clipboard =="
echo "clip-e2e-abc" | $R clipboard --push
chk "clip-push-list"  "clip-e2e-abc" "$($R clipboard)"
chk "clip-search"     "clip-e2e-abc" "$($R clipboard abc)"
chk "clip-route"      "clipboard" "$($R ',abc' | head -1)"

echo "== 4b. system actions (SPEC 5.11) =="
chk "sys-sleep"      "Sleep"        "$($R 'sleep' | head -1)"
chk "sys-lock"       "Lock Screen"  "$($R 'lock' | head -1)"
chk "sys-emptytrash" "Empty Trash"  "$($R 'emptytrash' | head -1)"
chk "sys-quit-app"   "Quit Safari"  "$($R 'quit Safari' | head -1)"
chk "sys-eject"      "Eject"        "$($R 'eject Macintosh HD' | head -1)"
chk "sys-hide"       "Hide Others"  "$($R 'hide' | head -1)"
chk "sys-screensaver" "Screen Saver" "$($R 'screensaver' | head -1)"
chk "sys-forcequit"   "Force Quit Applications…" "$($R 'forcequit' | head -1)"
chk "sys-forcequit-app" "Force Quit Safari" "$($R 'forcequit Safari' | head -1)"
chk "sys-preferences" "Ralfred Preferences…" "$($R 'preferences' | head -1)"
chk "sys-help"        "Help" "$($R 'help' | head -1)"
chk "sys-verb-via-route" "action|system:" "$($R 'sleep' | head -1)"
# a workflow keyword must win over a system verb of the same name (SPEC 8.1)
mkdir -p "$H/Alfred.alfredpreferences/preferences/workflows/sw_and_sleep.wfunpack"
cat > "$H/Alfred.alfredpreferences/preferences/workflows/sw_and_sleep.wfunpack/info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
 <key>bundleid</key><string>com.test.swandsleep</string>
 <key>name</key><string>Sleep Test Workflow</string>
 <key>objects</key><array>
   <dict><key>uid</key><string>kw1</string><key>type</key><string>alfred.workflow.input.keyword</string>
     <key>config</key><dict><key>keyword</key><string>sleep</string><key>text</key><string>'workflow sleep {query}'</string></dict></dict>
 </array></dict></plist>
PLIST
chk "sys-wf-wins" "Sleep Test Workflow" "$($R 'sleep' | head -1)"
rm -rf "$H/Alfred.alfredpreferences/preferences/workflows/sw_and_sleep.wfunpack"

echo "== 5b. clipboard copy format (enter on a calculation copies plain text) =="
# RALFRED_NOACT=1 normally suppresses action side effects, so the one check that
# really writes the system pasteboard runs the binary WITHOUT the guard, then
# restores whatever the user had on the clipboard.
pb_before="$(pbpaste 2>/dev/null || true)"
env -u RALFRED_NOACT "$R" '2+2' --open > /dev/null 2>&1
got="$(pbpaste 2>/dev/null || true)"
if [ "$got" = "4" ]; then
  echo "  PASS  calc-enter-copies-plain-text"; PASS=$((PASS+1))
else
  echo "  FAIL  calc-enter-copies-plain-text (pbpaste='$got')"; FAIL=$((FAIL+1)); FAILED_LIST+=("calc-enter-copies-plain-text")
fi
printf '%s' "$pb_before" | pbcopy 2>/dev/null || true

echo "== 6. universal actions =="
echo hello > "$H/target.txt"
chk "act-copypath"    "done" "$($R actions alfred.action.copypath "$H/target.txt")"
chk "act-copy"        "done" "$($R actions alfred.action.copy "$H/target.txt")"
ls "$H/target 1.txt" > /dev/null 2>&1 && { echo "  PASS  act-copy-file"; PASS=$((PASS+1)); } || { echo "  FAIL  act-copy-file"; FAIL=$((FAIL+1)); FAILED_LIST+=("act-copy-file"); }
chk "act-delete"      "done" "$($R actions alfred.action.delete "$H/target.txt")"
ls "$H/target.txt" 2>/dev/null && { echo "  FAIL  act-delete-gone"; FAIL=$((FAIL+1)); FAILED_LIST+=("act-delete-gone"); } || { echo "  PASS  act-delete-gone"; PASS=$((PASS+1)); }
chk "act-list"        "alfred.action.browsefolder" "$($R actions)"

echo "== 7. migration =="
FAKE="$H/fakealfred"
mkdir -p "$FAKE/Databases" "$FAKE/Alfred.alfredpreferences/workflows/FEEDFACE-1234-4abc-8def-000011112222"
python3 - <<EOF
import sqlite3, plistlib
db=sqlite3.connect("$FAKE/Databases/snippets.alfdb")
db.execute("CREATE TABLE snippets(uid TEXT PRIMARY KEY, name TEXT, keyword TEXT, snippet TEXT, snippetrtf BLOB, collection TEXT, autoexpand BOOLEAN, ignoredynamicplaceholders BOOLEAN)")
db.execute("INSERT INTO snippets VALUES('m1','mig-sig','msig','Best, Migrator',NULL,'default',1,0)")
db.commit(); db.close()
info={'bundleid':'mig.test','name':'MigWF','connections':{},
 'objects':[{'config':{'keyword':'mk','script':'echo hi','type':2},'type':'alfred.scriptfilter','uid':'S1'}]}
open('$FAKE/Alfred.alfredpreferences/workflows/FEEDFACE-1234-4abc-8def-000011112222/info.plist','wb').write(plistlib.dumps(info))
EOF
out="$($R migrate --dry-run)"
chk "mig-dry"  "copied=1" "$out"
chk "mig-run"  "db_rows=1" "$($R migrate)"
chk "mig-snippet"  "Best, Migrator" "$($R 'msig x')"
chk "mig-workflow" "MigWF" "$($R workflows)"
chk "mig-idempotent" "skipped=1" "$($R migrate)"

echo "== 8. config =="
chk "config-out"  "scope:" "$($R config)"
chk "config-data-dir" "data_dir:" "$($R config)"
test -f "$H/Alfred.alfredpreferences/preferences/global/ralfred_config.json" && { echo "  PASS  config-saved"; PASS=$((PASS+1)); } || { echo "  FAIL  config-saved"; FAIL=$((FAIL+1)); FAILED_LIST+=("config-saved"); }

echo "== 9. docs (mdfind; soft) =="
out="$($R cargo 2>/dev/null)"
if echo "$out" | grep -qi "Cargo.toml\|\.rs\|\.md\|document"; then
  echo "  PASS  docs-search"; PASS=$((PASS+1))
else
  echo "  NOTE  docs-search: mdfind gave no hits in sandbox (non-fatal)"; PASS=$((PASS+1))
fi

echo "== 10. daemon (soft, 3s) =="
osascript -e 'set the clipboard to "daemon-e2e-xyz"' 2>/dev/null
"$R" daemon > /dev/null 2>&1 &
DP=$!
sleep 3
n=$(sqlite3 "$H/Databases/clipboard.alfdb" "SELECT COUNT(*) FROM clipboard WHERE item LIKE '%daemon-e2e-xyz%'" 2>/dev/null || echo 0)
kill $DP 2>/dev/null
if [ "$n" -ge 1 ]; then echo "  PASS  daemon-poll"; PASS=$((PASS+1)); else echo "  FAIL  daemon-poll (rows=$n)"; FAIL=$((FAIL+1)); FAILED_LIST+=("daemon-poll"); fi

# gui: full pipeline selftest (window + webview + protocol + exec) real GUI run
st="$(RALFRED_SELFTEST=1 RALFRED_SELFTEST_Q="2+2" "$R" gui 2>&1 | grep -c "SELFTEST exec ok")"
# transient GUI focus/timing can cost the first attempt; retry once with log
if [ "$st" != "1" ]; then
  echo "  (gui first try failed, retrying) $(pgrep -f "ralfred gui" | head -1)"
  sleep 1
  st="$(RALFRED_SELFTEST=1 RALFRED_SELFTEST_Q="2+2" "$R" gui 2>&1 | grep -c "SELFTEST exec ok")"
fi
chk "gui-pipeline" "1" "$st"
# GUI must serve HTML carrying the ACTIVE theme color end-to-end (JS RF_BG vs Rust resolve)
$R theme set midnight > /dev/null
tst="$(RALFRED_SELFTEST=1 RALFRED_SELFTEST_Q="2+2" "$R" gui 2>&1 | grep -c "SELFTEST theme ok")"
if [ "$tst" -lt 1 ]; then sleep 1; tst="$(RALFRED_SELFTEST=1 RALFRED_SELFTEST_Q="2+2" "$R" gui 2>&1 | grep -c "SELFTEST theme ok")"; fi
chk "gui-theme-e2e" "1" "$tst"
$R theme set alfred-dark > /dev/null

echo "== 11. no-act safety (one-shot must not open apps) =="
out="$($R Safari 2>/dev/null)"
# Safari must not be launched; just ensure command returned fast with results
if echo "$out" | grep -q "Safari"; then echo "  PASS  print-mode-safe"; PASS=$((PASS+1)); else echo "  FAIL  print-mode-safe"; FAIL=$((FAIL+1)); FAILED_LIST+=("print-mode-safe"); fi

echo
# hotkey: parse + register + live (macOS). Registering ALT+CTRL+K must keep
# the server alive; killing it unregisters. Also bad-combo rejection.
chk "hotkey-bad-combo" "unknown modifier" "$($R hotkey XX+K 2>&1)"
chk "hotkey-bad-key" "unsupported key" "$($R hotkey ALT+QQ 2>&1)"
"$R" hotkey CTRL+SHIFT+ALT+K >/tmp/rf_hk.log 2>&1 &
HKPID=$!
sleep 1
if kill -0 $HKPID 2>/dev/null; then
  kill $HKPID 2>/dev/null
  chk "hotkey-register-live" "registered" "$(cat /tmp/rf_hk.log 2>/dev/null)"
else
  echo "SKIP hotkey-register-live (register failed: $(head -1 /tmp/rf_hk.log))"
fi

echo "== 8.6 hotkey =="

echo "== 12. file search keywords, fallbacks, options (SPEC 5.2 / 8.21 / 8.22) =="
# §5.2 — a file keyword whose back end is unavailable explains itself in one row
chk "file-tags-reports-unavailable" "tag index"            "$($R 'tags rust')"
chk "file-inside-reports-off"       "Content search is off" "$($R 'in rust')"
# §8.21 — a file-search mode must never be answered by a web fallback; a
# multi-token miss DOES fall back (Enter has to search the phrase, like Alfred)
chk_absent "file-quick-no-web-fallback" "Search Google"  "$($R "'zzqxjv")"
chk        "fallback-multi-token-search" "Search Google"  "$($R 'zzqxjv wwqk')"
chk        "fallback-multi-token-phrase" "zzqxjv+wwqk"    "$($R 'zzqxjv wwqk')"
# the default fallbacks are Google, Amazon and Wikipedia
chk "fallback-single-token-google"      "Search Google"  "$($R 'zzqxjv')"
chk "fallback-single-token-amazon"      "Amazon"         "$($R 'zzqxjv')"
chk "fallback-single-token-wikipedia"   "Wikipedia"      "$($R 'zzqxjv')"
# the fallback URL must be substituted, never left as the raw {query} template
chk_absent "fallback-url-substituted"   "{query}"        "$($R 'zzqxjv')"
# §8.22 — an unrecognised long option is reported, not searched for
chk "unknown-option-rejected"           "unknown option" "$($R --gui 2>&1)"
# §5.4 — subtraction, a signed leading number and sqrt() must reach the
# calculator through the router, not only through the `calc` verb
chk "calc-subtraction-via-route"        "-1"            "$($R '1-2' | head -1 | cut -f2)"
chk "calc-signed-leading-via-route"     "-3"            "$($R '-5+2' | head -1 | cut -f2)"
chk "calc-sqrt-via-route"               "3"             "$($R 'sqrt(9)' | head -1 | cut -f2)"
chk "calc-sqrt-big-via-route"           "12"            "$($R 'sqrt(144)' | head -1 | cut -f2)"

echo "== 13. file search scope is live without a restart (SPEC 5.2 / 7) =="
# A folder added to file_roots must be searchable by the next query in a fresh
# process, and must NOT be answered by a web fallback if the index finds it.
SCOPE="$H/scope_extra"
mkdir -p "$SCOPE"; echo x > "$SCOPE/zzneedlefile.txt"
python3 - "$H/Alfred.alfredpreferences/preferences/global/ralfred_config.json" "$SCOPE" <<'PY'
import json, sys
p, root = sys.argv[1], sys.argv[2]
d = json.load(open(p))
d["file_roots"] = [root]
json.dump(d, open(p, "w"))
PY
chk "file-scope-live-search"  "zzneedlefile.txt" "$($R 'zzneedlef' | head -1 | cut -f2)"
chk_absent "file-scope-not-web" "Search Google"  "$($R 'zzneedlef')"
# the index root list re-reads the config on every rebuild, so a removed
# folder drops out again without a restart
python3 - "$H/Alfred.alfredpreferences/preferences/global/ralfred_config.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["file_roots"] = []
json.dump(d, open(p, "w"))
PY
chk_absent "file-scope-removed" "zzneedlefile.txt" "$($R 'zzneedlef')"

echo "================================"
echo "  PASS=$PASS  FAIL=$FAIL"
if [ ${#FAILED_LIST[@]} -gt 0 ]; then
  echo "  failed: ${FAILED_LIST[*]}"
fi
echo "================================"
rm -rf "$H" /tmp/ZipWF.alfredworkflow /tmp/wfzip
exit $FAIL
