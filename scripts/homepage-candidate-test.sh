#!/usr/bin/env bash
#
# Production-candidate checks for the "Quiet Personal Site" homepage and the
# shared navigation/footer. Complements scripts/desk-gate-test.sh, which tests
# the closed Artifacts gate separately. Inspects the generated dist/ directly.
# Uses only astro + shell + node — no new dependency.
#
# States:
#   P     production default → Projects, Artifacts and Field Notes expanded
#   CI    CI + every preview flag + draft fixtures → same public content as P
#   FINAL production default, fixtures removed → no fixture leak
#
# Synthetic fixtures are the existing test/fixtures/desk files; they are
# staged only for the states that need them and always removed on exit.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PASS=0
FAIL=0
LOG="${TMPDIR:-/tmp}/homepage_candidate_build.log"
AF="src/content/artifacts"; FN="src/content/fieldNotes"; FIX="test/fixtures/desk"
H=dist/index.html
FN_ROUTE="/desk/field-notes/make-no-mistakes-adds-the-monkey/"
ARTIFACT_ROUTE="/desk/artifacts/my-otp-camera/"

ok()  { PASS=$((PASS+1)); printf '   \033[32mPASS\033[0m %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '   \033[31mFAIL\033[0m %s\n' "$1"; }
assert_exist()  { if [ -e "$1" ]; then ok "exists: $1"; else bad "MISSING: $1"; fi; }
assert_absent() { if [ -e "$1" ]; then bad "SHOULD BE ABSENT: $1"; else ok "absent: $1"; fi; }
assert_grep()   { if grep -rqF -- "$2" "$1" 2>/dev/null; then ok "contains '$2': $1"; else bad "MISSING '$2' in $1"; fi; }
assert_nogrep() { if grep -rqF -- "$2" "$1" 2>/dev/null; then bad "SHOULD NOT contain '$2': $1"; else ok "absent '$2' in $1"; fi; }
assert_count()  { local n; n=$(grep -oF -- "$2" "$1" 2>/dev/null | wc -l | tr -d ' ')
  if [ "$n" = "$3" ]; then ok "count('$2') = $3: $1"; else bad "count('$2') = $n, expected $3: $1"; fi; }

unstage() { rm -f "$AF/gate-draft.mdx" "$FN/gate-draft.mdx"; }
stage() {
  cp "$FIX/artifacts-draft.mdx" "$AF/gate-draft.mdx"
  cp "$FIX/field-note-draft.mdx" "$FN/gate-draft.mdx"
}
trap unstage EXIT

build() { # $1 = label, rest = env assignments
  local label="$1"; shift
  echo ""; echo "── building state: $label (env: ${*:-none}) ──"
  rm -rf dist
  if env -u CI -u GITHUB_ACTIONS -u DESK_PREVIEW -u DESK_PREVIEW_BUILD "$@" npm run build >"$LOG" 2>&1; then
    echo "   build ok"
  else
    bad "BUILD FAILED ($label) — see $LOG"; tail -20 "$LOG"
  fi
}

assert_field_notes() {
  assert_exist "dist${FN_ROUTE}index.html"
  assert_exist dist/desk/field-notes/index.html
  assert_exist dist/desk/rss.xml
  assert_grep "$H" "href=\"$FN_ROUTE\""
  assert_nogrep dist/desk/field-notes "Draft Field Note Fixture"
  assert_absent dist/desk/field-notes/gate-draft
}

assert_production() {
  assert_field_notes
  assert_exist "dist${ARTIFACT_ROUTE}index.html"
  assert_exist dist/desk/artifacts/index.html
  assert_grep "$H" "href=\"$ARTIFACT_ROUTE\""
  assert_grep "$H" "IMG_0716."
  if grep -Eq '<a href="/desk/artifacts/"[^>]*>All Artifacts' "$H"; then
    ok 'Homepage All Artifacts links to the collection index'
  else
    bad 'Homepage All Artifacts link missing or incorrect'
  fi
  assert_grep dist/desk/index.html "IMG_0716."
  assert_grep dist/desk/artifacts/index.html "IMG_0716."
  assert_grep dist/desk/artifacts/index.html 'datetime="2026-11-22"'
  assert_grep dist/desk/artifacts/index.html '>November 2026</time>'
  assert_grep dist/desk/artifacts/index.html "Notes on objects I’ve lived with as they turn from purchases into artifacts (and sometimes back)."
  assert_grep dist/about/index.html 'href="/desk/artifacts/"'
  assert_count "$H" 'qs-row--featured' 3
  assert_count "$H" 'qs-row--compact' 0
  assert_absent dist/desk/artifacts/gate-draft
  assert_nogrep dist "gate-draft"
  assert_nogrep dist "SYNTHETIC"
}

# ── P: production default ───────────────────────────────────────────────────
build "P production-default"
assert_exist "$H"
assert_production

# Approved copy, reproduced exactly (apostrophes are ’, U+2019).
for line in \
  "Making sense of things. Making things that make sense." \
  "I write, strategize, and build digital things. Sometimes for a living, sometimes because I can’t leave an idea alone." \
  "Things from my digital desk that I’ve decided to share. Some can be useful, definitely specific, and occasionally unnecessary." \
  "Independent applications, utilities, and experiments." \
  "Notes on objects I’ve lived with as they turn from purchases into artifacts (and sometimes back)." \
  "Thoughts that have managed to escape from my numerous draft folders." \
  "The bored storyteller. An acquired taste, apparently." \
  "Away from work, I take photographs, write occasionally, and pursue distractions with a questionable degree of commitment." \
  "I’ve been told I’m an amazing conversationalist. I take that to mean I’m delightful in varying doses. Individual tolerance may vary. My <a href=\"https://www.instagram.com/theboredstoryteller/\"" \
  ">Instagram bio</a> reflects this feedback." \
  "The heart of it has always been writing." \
  "Of course, the result still has to survive contact with actual work. It has to make sense to the people using it, respect the limits they work within, and remain useful long after the presentation ends." \
  "These are not launched products or claims of measured outcomes."; do
  assert_grep "$H" "$line"
done
assert_nogrep "$H" "Have you heard of AI?"               # superseded hero headline
assert_nogrep "$H" "Audience intelligence, that is"      # superseded hero statement
if grep -Eq '<a href="#qs-work"[^>]*>Explore my work' "$H"; then ok "hero links to the Work section"; else bad "hero Work link missing or incorrect"; fi
if grep -Eq '<a href="#qs-desk"[^>]*>Explore my desk' "$H"; then ok "hero links to the Desk section"; else bad "hero Desk link missing or incorrect"; fi
assert_count  "$H" 'id="qs-desk"' 1
assert_nogrep "$H" "Across strategy, content, analytics"   # superseded hero paragraph
assert_nogrep "$H" "pretending to be a photographer"       # superseded Away subheading
# Instagram links: exact destination, same tab, one on Home and one on About.
assert_count  "$H" 'href="https://www.instagram.com/theboredstoryteller/"' 1
assert_nogrep "$H" 'href="https://www.instagram.com/theboredstoryteller/" target='
assert_grep   dist/about/index.html 'The moniker stuck, so I <a href="https://www.instagram.com/theboredstoryteller/"'
assert_grep   dist/about/index.html '>continued using it</a>.</p>'
assert_count  dist/about/index.html 'href="https://www.instagram.com/theboredstoryteller/"' 1
assert_nogrep dist/about/index.html 'href="https://www.instagram.com/theboredstoryteller/" target='

# Projects: the pinned project leads, then BÙ SHUŌ, then DOGEAR, as matching feature cards.
# Slot 1 follows configuration in src/content/projects (the one `featured`
# project, else the lowest `order`, among non-draft projects with `homepage`
# and a `heroImage`); slots 2 and 3 are BÙ SHUŌ and DOGEAR by editorial rule. The configuration
# itself must be unambiguous: at most one pin, and the pin must be eligible.
# Each card must link only to its own project, show that project's own
# heroImage, and carry the same feature hierarchy (figure, one h4 = its name).
for p in goto on-point modern-pda tools; do assert_nogrep "$H" "href=\"/desk/$p/\""; done
if node -e '
  const fs = require("fs"), path = require("path");
  const [H, DIR] = process.argv.slice(1);
  const fail = (m) => { console.error("        projects: " + m); process.exit(1); };
  const all = fs.readdirSync(DIR).filter((f) => f.endsWith(".json"))
    .map((f) => JSON.parse(fs.readFileSync(path.join(DIR, f), "utf8")))
    .filter((p) => !p.draft);
  const eligible = (p) => p.homepage !== false && Boolean(p.heroImage);
  const pins = all.filter((p) => p.featured);
  if (pins.length > 1) fail("more than one project is pinned: " + pins.map((p) => p.slug).join(", "));
  if (pins.length && !eligible(pins[0])) fail(`pinned project ${pins[0].slug} is not homepage-eligible`);
  const lead = pins[0] ?? all.filter(eligible).sort((a, b) => a.order - b.order)[0];
  const picks = ["bushuo", "dogear"].map((slug) => all.find((p) => p.slug === slug));
  if (picks.some((p) => !p || !eligible(p))) fail("BÙ SHUŌ or DOGEAR is missing or not homepage-eligible");
  const expected = [lead, ...picks.filter((p) => p !== lead)];

  const html = fs.readFileSync(H, "utf8");
  const row = html.match(/<section class="([^"]*)"[^>]*aria-label="Projects"[^>]*>([\s\S]*?)<\/section>/);
  if (!row) fail("Projects row missing");
  if (!row[1].split(/\s+/).includes("qs-row--featured")) fail(`Projects row class "${row[1]}" lacks qs-row--featured`);
  const cards = [...row[2].matchAll(/<article class="([^"]*)"[^>]*>([\s\S]*?)<\/article>/g)];
  if (cards.length !== expected.length)
    fail(`${cards.length} cards, expected ${expected.length} (${expected.map((p) => p.slug).join(", ")})`);
  cards.forEach(([, cls, body], i) => {
    const p = expected[i], n = `card ${i + 1} (expected ${p.slug})`;
    if (cls !== "qs-feature") fail(`${n} class "${cls}", expected exactly "qs-feature"`);
    const hrefs = [...body.matchAll(/href="([^"]+)"/g)].map((m) => m[1]);
    if (!hrefs.length || hrefs.some((h) => h !== `/desk/${p.slug}/`)) fail(`${n} links to ${hrefs.join(", ") || "nothing"}`);
    if (!/<figure class="qs-feature__figure/.test(body)) fail(`${n} has no feature figure`);
    const src = body.match(/<img[^>]*\ssrc="([^"]+)"/)?.[1];
    const base = path.basename(p.heroImage).replace(/\.[^.]+$/, "");
    if (!src || !src.startsWith(`/_astro/${base}.`)) fail(`${n} image ${src ?? "missing"}, expected ${base}`);
    const h4 = [...body.matchAll(/<h4[^>]*>([\s\S]*?)<\/h4>/g)].map((m) => m[1].trim());
    if (h4.length !== 1 || h4[0] !== p.name) fail(`${n} headings ${JSON.stringify(h4)}, expected ["${p.name}"]`);
  });
' "$H" src/content/projects; then ok "Projects shows the pinned project, BÙ SHUŌ, then DOGEAR, each with its own image and matching feature markup"; else bad "Projects feature order, image, or hierarchy incorrect"; fi

# Work: two case studies, link after them; prototypes in Work, same tab.
assert_grep   "$H" 'href="/work/digital-intelligence-dashboard/"'
assert_grep   "$H" 'href="/work/audience-intelligence-system/"'
assert_nogrep "$H" 'href="/work/social-acquisition-retention"'
assert_grep   "$H" 'href="/pinned-shop/"'
assert_grep   "$H" 'href="/pinned-travel/"'
assert_nogrep "$H" 'href="/pinned-shop/" target='
assert_nogrep "$H" 'href="/pinned-travel/" target='
if node -e '
  const h = require("fs").readFileSync(process.argv[1], "utf8");
  const a = h.indexOf("/work/digital-intelligence-dashboard"), b = h.indexOf("/work/audience-intelligence-system");
  const more = h.indexOf("All case studies"), work = h.indexOf("id=\"qs-work\""), shop = h.indexOf("href=\"/pinned-shop/\"");
  process.exit(a > 0 && b > 0 && more > Math.max(a, b) && shop > work ? 0 : 1);
' "$H"; then ok "case-study link follows both entries; prototypes sit inside Work"; else bad "Work ordering incorrect"; fi

# Hero portrait: the whole 2000×1333 source (native 3:2).
assert_grep "$H" 'width="2000" height="1333"'

# Shared chrome on every page that uses BaseLayout (not the /goto/ redirects).
for f in $(find dist -name '*.html' ! -path 'dist/goto/*' | sort); do
  if node -e '
    const h = require("fs").readFileSync(process.argv[1], "utf8");
    const nav = (h.match(/<nav aria-label="Primary"[^>]*>([\s\S]*?)<\/nav>/) || [])[1] || "";
    const hrefs = [...nav.matchAll(/href="([^"]+)"/g)].map(m => m[1]).join(",");
    const foot = (h.match(/<footer class="site-foot"[\s\S]*?<\/footer>/) || [""])[0];
    const need = ["/desk/projects/", "/work/", "/writing/", "/services/", "/about/", "/contact/", "mailto:"];
    process.exit(hrefs === "/desk/,/work/,/about/,/contact/" && need.every(n => foot.includes(n)) ? 0 : 1);
  ' "$f"; then ok "nav = Desk·Work·About·Contact; footer directory complete: $f"; else bad "nav/footer incorrect: $f"; fi
done
# The /goto/ redirect pages are untouched by the shared chrome.
for f in dist/goto/index.html dist/goto/install/index.html dist/goto/install/x4-pro/index.html; do assert_exist "$f"; done

# ── CI: every preview flag + fixtures still yields the production baseline ───
stage
build "CI [all flags + fixtures]" CI=true GITHUB_ACTIONS=true DESK_PREVIEW_BUILD=true DESK_PREVIEW=artifacts,field-notes
assert_production
unstage

# ── FINAL: production default, fixtures removed ─────────────────────────────
build "FINAL production"
assert_production

echo ""
echo "════════════════════════════════════════════"
echo "  homepage candidate:  PASS=$PASS  FAIL=$FAIL"
echo "════════════════════════════════════════════"
unstage
[ "$FAIL" -eq 0 ]
