# How posh.games uses the manifest

[PoshTools/games-landing](https://github.com/PoshTools/games-landing) is a Hugo site. Each game is a page bundle at `content/games/<slug>/index.md` with YAML front matter, plus `cover.png` and `screenshots/NN.png` beside it. This table is how a generator (or a person) fills a bundle from a game's `game-manifest.json`. Keep it in step with the landing site's README when either side changes.

| Landing front matter | From the manifest | Notes |
|---|---|---|
| folder name `<slug>` | `slug` | Also the launcher page `content/play/<slug>.md` (`/play/<slug>/`) and the build folder on R2 |
| `title` | `title` | |
| `weight` | `landing.weight` | Sort order, lowest first |
| `tagline` | `tagline` | |
| `blurb` | `summary` | |
| page body (Markdown) | `description` | |
| `genres` | `genres` | |
| `status` | `status` | Shown as words: `prototype` → "Prototype", `in-development` → "In development", `early-access` → "Early access", `released` → "Out now", `on-hold` → "On hold" |
| `release` | `release` | `TBA`, or a date |
| `players` | `players.label` | |
| `colors` | `landing.colors` | Placeholder art gradient |
| `features` | `features` | |
| `platforms.web/windows/macos/linux/steamdeck` | `platforms.*` | The site knows `available`, `coming-soon` and `planned`. Leave out a platform that is `unsupported`. |
| `stores.steam.status` | `stores.steam.status` | |
| `stores.steam.url` | `stores.steam.url` | Empty string when null |
| `price` | `purchase.price` + `purchase.currency` | Formatted for display: `9.99` + `USD` → `"$9.99"`. Empty string when null ("Price TBA") |
| `stripe_payment_link` | `purchase.stripePaymentLink` | Empty string when null (checkout off) |
| `play_url` | `playUrl` | Only when set; the site defaults to `playBaseURL + slug`, its own launcher |
| `content/play/<slug>.md` (`title`) | `platforms.web` is `available` and no `playUrl` | The launcher page for the web build (`web-package` skill's `templates/launcher.html`). It loads whatever build R2's `<slug>/latest.json` names, so publishing a build needs no sync |
| `requirements.os/processor/memory/graphics/storage` | `requirements.recommended.*` | The site shows one set today. Use `minimum` too if the site grows a second column. |
| `placeholder_screenshots` | 5 when `media.screenshots` is empty, else drop it | |
| `cover.png` in the bundle | `media.cover` | Copy the file (or download the URL). 16:9 |
| `screenshots/01.png`, `02.png`, ... | `media.screenshots` | Copy in order, renamed to sort |

Fields the site doesn't show yet (`version`, `prerelease`, `engine`, `input`, `languages`, `ageRating`, `media.trailer`, `media.icon`, `stores.itch`, `requirements.minimum`, `requirements.basis`) are there so the site, store pages and installers can use them later without another pass over every repository.

Game repositories are private, so the landing build can't fetch images from them by URL. A generator should read each game's checkout (or a release artifact) and copy the media files into the bundle.
