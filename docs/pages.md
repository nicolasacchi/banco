# Free pages (release 2, D-290)

A free page is a small interactive scene written by an agent (a 3D solid, a simulation) that the lesson's components cannot do. It runs in the
browser inside a sandboxed iframe on its own origin, is validated in the server's Chrome on eight seeds, reviewed by an independent session,
and approved by the teacher for what it shows, never for its code. It never counts for a skill state. Design: SPEC B (private); decision D-262
and D-290.

## Flow

`banco page open KEY` (the card text and a skeleton) -> `banco page submit DIR --dry-run` -> submit -> the job validates in Chrome
(`banco page status|shots`) -> `banco page-review` by another model family -> the lesson pins the page (`::: page`, `revision: latest`, in an
extra card beside a still visual) -> the teacher ticks "Ho provato ..." in `approve_topic`.

## Switch and storage

`BANCO_PAGES_ENABLED=1` turns the production mount on (default 0: the mount answers 404 and a card shows poster, caption and fallback without a
button). Page bytes are the source of truth: `BANCO_PAGES_DIR` (default `$BANCO_DATA_DIR/pages`); posters and screenshots `BANCO_PAGE_SHOTS_DIR`
(default `$BANCO_DATA_DIR/page_shots`). Both are under the bind-mounted data volume in production.

## What an installer sets up

- **Environment:** `PAGES_PORT=3300` (never published), `BANCO_PAGES_ORIGIN` and `BANCO_APP_ORIGIN` (the two public addresses, each with its own host name)
  and `BANCO_PAGES_ENABLED=0` until the self-test passes.
- **The proxy** sends the pages host to `PAGES_PORT`, strips the `Cookie` and `Authorization` request headers and leaves the app's
  `Content-Security-Policy` as it is. `banco health` tells: `pages.cookie_headers_seen` must stay 0. It counts from each restart, so send one request with a cookie after every deploy.
- **The self-test, before enabling:** `CONFIRM=1 bin/rails banco:pages_selftest`, then `/teacher/pages/selftest` in Chrome, Firefox, Safari on iPadOS or iOS and
  Chrome on Android: every "bloccato" row must hold in each of them.

## New kit versions

A released kit directory never changes (`lib/pages_kit/LOCK`, checked by `test/lib/pages_kit_test.rb`). A fix is `1.1`; then `bin/pages-kit-lock` and
`bin/revalidate-pages --kit 1.1`. The pages app serves a revision only with a kit of one of its passed validations.

## Three.js is vendored once

`vendor/pages/three@0.186.1` is the one copy of three for pages; if T10 needs three in `public/vendor`, it links or reuses this copy rather than adding a second one of about 2 MB.
