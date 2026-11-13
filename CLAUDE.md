# Little Mountain Sect — notes for Claude

A funny, warm xianxia sect-management web game. It is built with Godot 4 (GDScript) and exported to the web, with Supabase as the server and Claude Haiku 5.5 voicing the disciples.

- Read [docs/GDD.md](docs/GDD.md) for the design and [docs/MILESTONES.md](docs/MILESTONES.md) for the build plan.
- GitHub issues #1–#8 track progress, one per milestone. `docs/MILESTONES.md` is the plan of record.

## Rules that always apply

1. **Code decides results; Claude decides words.**
   - Claude's replies never set numbers directly.
   - The rules engine and the server check, clamp or reject every value Claude suggests: mood changes, actions, rewards and memories.
2. **The Claude API key exists only on the server**, as a Supabase secret or in a local `.env` for tools.
   - Never put it in `game/` or commit it.
   - The web build is public and anyone can read its files.
3. **Every AI feature has a written-text fallback, built first.** The game must stay playable when:
   - Spirit Energy is 0
   - The daily budget cap is hit
   - Claude refuses a request
   - The server is down
4. **All player-facing text goes through `tr()`.**
   - Keys live in `game/i18n/strings.csv`, with an `en` and a `vi` column, and every key needs both.
   - Use the GDD's word list for xianxia terms, such as Sect Master = Chưởng môn and Spirit Stones = Linh thạch.
   - Vietnamese text is a draft until a native speaker reviews it in M7.
5. **`game/sim/` is the pure rules engine.**
   - No nodes, scenes, UI, autoloads or `OS`/`Time` calls.
   - All randomness goes through `SimRng`, whose state is stored in the save.
   - Every rule gets a GUT test.
6. **The web export has constraints:**
   - GDScript only (C# can't export to the web)
   - The Compatibility renderer
   - A single-threaded export
   - No streamed HTTP replies, so show a "thinking" animation instead
   - `HttpTransport` keeps `accept_gzip` off. Supabase's REST API shows the browser its `Content-Encoding`, so Godot would try to unzip replies the browser already unzipped, and every REST call would fail. A `PATCH` asks for the row back (`Prefer: return=representation`), because fetch aborts reading an empty 204.
7. **Claude API settings** (see "Claude API settings" in docs/GDD.md):
   - The model name `claude-haiku-5-5` lives in one server setting.
   - Use structured outputs (`output_config.format`) and set `effort` explicitly. Build the schema with `_shared/json_schema.ts`, not the SDK's `zodOutputFormat`, which in SDK 1.4.0 turns `enum` into a description.
   - Call through `_shared/claude.ts` (`messages.create`, then parse), so a failed reply is still costed and logged.
   - Never send `temperature`, `top_p` or `top_k`, and never prefill the assistant turn.
   - Read reply content blocks by `type`.
   - Handle `stop_reason: "refusal"`.
8. **Safety:**
   - No romance or sexual content, ever.
   - Disciples never die.
   - When a player seems to be in real distress, the character steps out of the story and shows support resources.

## Commands

Godot is pinned to **4.7.2**, matching `GODOT_VERSION` in `.github/workflows/ci.yml`. Run these from the repo root:

```bash
godot --headless --path game --import
```

```bash
godot --headless --path game -s addons/gut/gut_cmdln.gd
```

The test command uses `game/.gutconfig.json`, which runs `game/tests/` and exits with a non-zero code on failure.

```bash
godot --headless --path game --export-release Web ../build/web/index.html
```

The balance sim plays many seeds headless and exits non-zero on a softlock or a broken limit. Every tunable number is in `game/sim/balance.gd`:

```bash
godot --headless --path game -s res://tools/balance_sim.gd -- --seeds 100 --days 120
```

Browser checks need the web build served on port 8060 (for example `python3 -m http.server 8060` in `build/web`). They click controls by name through `window.lmsUi`, which `game/autoload/ui_probe.gd` publishes in web builds. `play_check.cjs` plays 10 days at phone and desktop sizes. It chats on days 1 and 2, answers each surprise event with the first choice it can afford, takes in or sends away hopefuls, and tries a breakthrough when one is offered. On day 2 it sends a gift on the World tab. On a season's last day it enters the tournament; it also defends any battle and lets travellers go:

```bash
node tools/web-check/play_check.cjs http://127.0.0.1:8060/index.html /tmp 10 --offline
```

- `--offline` blocks Supabase, so every chat and evening must fall back to written text. CI's web-build job runs it this way on every push, with Playwright pinned as `PLAYWRIGHT_VERSION` in `ci.yml`.
- Without `--offline`, the game talks to the hosted project and spends Spirit Energy. Sessions on the personal cloud environment `LittleMountainSect` can reach the project host; others can't, so run it offline there. The offline check can't catch problems with real server replies, so check online after any change to `Backend` or `HttpTransport`.
- `typing_check.cjs` always blocks the server. It opens the page with `?typing`, the only way the title screen shows the typing test on the web (testers use https://haobui14.github.io/LittleMountainSect/?typing).
- For the M5 exit check, play 30 days locally by passing `30` instead of `10`. A 30-day run reaches the first tournament (day 30).
- `--phone` or `--desktop` runs one size only. When a wait times out, the error lists the page errors seen so far.

`game/tools/state_shots.gd` saves screenshots of every main screen in states a short run rarely reaches (an event, a hopeful, pills, a breakthrough evening, a chat), plus a portrait sheet. From `Showcase.world_sect()` (M6) it also shoots the World tab, the tournament before and after, a battle morning, the Disciples tab with an Elder, and an evening with a tournament and a battle. It needs a display, so run it under Xvfb (`xvfb-run` works in this container). The command is at the top of the file. It turns on Less motion so nothing is caught half way through an animation.

Browser checks and animation:
- `play_check.cjs` waits until a control stops moving before it clicks it.
- UiProbe reports a control as `on_screen` only when no scrolling list clips it. The action bar is fixed over the list's bottom edge, so a control hidden under it doesn't count.
- On the Mountain, a check taps `plot_<building>` first, then `upgrade_<building>` or `brew_<pill>`.
- The World tab's probes are `gift_<rival>_<resource>`, `trade_<rival>`, `ally_<rival>`, `end_<rival>`, `war_peace` and `chronicle_more`.
- The morning's world cards use `champion_<id>`, `tournament_enter`, `tournament_skip`, `defender_<id>`, `battle_defend`, `battle_peace`, `travel_go` and `travel_stay`.
- `window.lmsUi` also reports `tournament`, `battle`, `travel` and `letter`.

Web export needs the 4.7.2 export templates installed.

Database tests run against the local Supabase stack. They need Docker:

```bash
cd server && npx supabase@3.0.0 db start && npx supabase@3.0.0 test db
```

Edge Function and tool code is TypeScript on **Deno 2.9.6**, matching `DENO_VERSION` in CI. Third-party imports are pinned in `server/supabase/functions/_shared/deps.ts`. Run these from the repo root:

```bash
deno fmt --check && deno lint && deno check server/supabase/functions/ tools/
```

```bash
deno test --allow-read=.
```

The tests need no network and no secrets; Claude and the database are faked.

The game and the server share **contract fixtures** in `game/tests/fixtures/`: a disciple card, chat, evening and event requests, and the event catalog's ids.
- GUT checks that the game still builds them exactly; Deno checks that the server's schemas accept them.
- After a deliberate change to a request, regenerate them with `LMS_UPDATE_FIXTURES=1` in front of the GUT command.

The AI eval checks every scenario and builds every prompt without calling Claude:

```bash
deno run --allow-read --allow-env tools/ai-eval/main.ts --dry-run
```

Live evals and the gateway smoke test run in the manual **AI live tests** workflow (`.github/workflows/ai-live.yml`). Each full eval costs about $0.10–0.25, and the report is committed to `docs/evals/`.

## Secrets

- `ANTHROPIC_API_KEY`: on the `ai-gateway` Edge Function, set in the Supabase dashboard (Edge Functions → Secrets). Without it, the gateway answers with written lines and spends nothing.
- `LMS_ANTHROPIC_API_KEY`: a GitHub repository secret for the eval. Tools read this name, never `ANTHROPIC_API_KEY`, so it can't mix with other Claude credentials.
- Optional function secrets: `AI_MODEL` (overrides `claude-haiku-5-5`) and `ALLOWED_ORIGINS` (comma-separated; the defaults are in `ai-gateway/cors.ts`).
- `game/config/backend.json` holds the project URL and the publishable key. Both are public by design; never put a secret there.

## Hosted services

**Supabase** hosts the project `little-mountain-sect`:
- Project ref `qeciplcjdlcygcxbeddg`, in us-west-1 (Northern California), on the free plan.
- Its migration history must match `server/supabase/migrations/`. Apply new migrations with the Supabase connector, or with `supabase db push` after running `supabase link`.
- If the project records a different version number for a migration, rename the local file to match.
- Free projects pause after 7 days without use and have no automatic backups.
- The `ai-gateway` Edge Function is deployed with the Supabase connector. Upload every file under `server/supabase/functions/` that it imports, named relative to that folder (`ai-gateway/index.ts`, `_shared/deps.ts` and so on), with entrypoint `ai-gateway/index.ts` and `verify_jwt` on.
- After a deploy, read the function back (`get_edge_function`) and compare each file's SHA-256 with the repo's. A hand-copied file once dropped two lines (v5).

**GitHub Pages** serves the web build at https://haobui14.github.io/LittleMountainSect/:
- CI's `deploy-pages` job publishes it on pushes and manual runs on the default branch, after every test job passes, while the repository variable `DEPLOY_PAGES` is `true`.
- The job then checks that the live site serves the new build, and prints the download sizes to its log and job summary.
- Cloud sessions may not reach `*.github.io`. Read the deploy job's log instead; the API doesn't expose job summaries.

## Layout

| Path | Contents |
|---|---|
| `game/` | The Godot project: `autoload/`, `scenes/`, `sim/` (the rules engine), `i18n/`, `assets/` and `tests/` (GUT) |
| `game/autoload/` | `GameState` (the game loop, chats, the evening story, saves), `Backend` (anonymous sign-in, the session, retries, server saves; HTTP goes through `HttpTransport`, which tests replace with `tests/helpers/fake_transport.gd`), `SaveStore` (local saves), `Settings`, `Events` and `UiProbe` |
| `game/scenes/` | Screens built in code from `ui/ui_kit.gd`. The base canvas is 480×480 with `expand`, and `App._fit()` sizes it from the window's CSS size: a phone's shorter side is 480 units, and a desktop gets about one unit per CSS pixel. Every screen must work narrow (an upright phone) and wide. On wide screens the content is centered and capped (`UiKit.TODAY_MAX`, `UiKit.WIDE_MAX`). Tag clickable controls with `UiKit.probe()` so browser checks can click them |
| `game/scenes/ui/` | `UiKit`, plus three helpers. `Art` turns SVG written in code into cached textures. `Icons` holds the icon set as SVG. `Motion` has the animations, which become no-ops when `Settings.reduce_motion` ("Less motion") is on. Floating text and sparkles go on the overlay layer that `app.gd` adds, which screen rebuilds don't clear. Inside containers, animate only `modulate` and `scale`, because containers reset `position` |
| `game/scenes/game/` | `GameScreen` (tabs: Today, Mountain, Disciples, World) rebuilds itself on every state change; cards pop in only when the step, tab or day changes. The illustrated Mountain is `mountain_art.gd` (SVG) and `mountain_view.gd` (plots, selection, animation). The World tab is `world_view.gd` (rivals, land, the Chronicle). Also the day tracker and the morning cards (events, hopefuls, the tournament, battles, travel requests and letters) |
| `game/config/` | `backend.json`: the public Supabase URL and publishable key |
| `server/supabase/` | `config.toml`, `migrations/` and `tests/database/` (pgTAP) |
| `server/supabase/functions/` | `_shared/` (prompts, schemas, the Claude call path, validation, costs), `ai-gateway/`, and `tests/` (Deno) |
| `game/tools/` | The balance sim (`balance_sim.gd`) and its automatic players. It sits inside the Godot project so it can use `sim/`, and is excluded from the export |
| `tools/` | `ai-eval/` (live AI tests), `smoke/` (gateway smoke test), and `web-check/` (browser checks: `typing_check.cjs` and `play_check.cjs`) |
| `docs/` | The GDD, the milestones, `evals/` (AI eval reports) and `playtests/` |
