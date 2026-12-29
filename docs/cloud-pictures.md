# Cloud pictures in the Studio

Designed 2026-12-29, not built. Decision D91 in the Midgar monorepo (`roadmap/DECISIONS.md`), tasks P6.145 to P6.147. Work starts once 2.3 is through App Review. Pictures only: video waits until these sell.

The Studio paints on the person's own graphics card. Whoever has none that will do finds a page that ends in *Look Again*. Cloud pictures give that page something to press, and give everybody a second place to have a picture made.

## Look: what is there today

- In December the picture Studio was opened on at most 2 installs a week and the video Forge on at most 7, of 164 to 191 that used the app. Nobody can say from that whether people don't want pictures or can't make them.
- Setting up needs Linux, systemd, Tailscale and an NVIDIA card with 8 GB (`FirstPicture`). A Mac never qualifies, whatever is in it.
- *Edit in Studio* stands on every picture in every chat (`StudioErrand`) and leads to that same page.
- Everything needed to sell pictures runs in PixiePocket already: mako paints, prices by size, gives back what failed and holds the wallet of a Midgar ID; the ledger verifies the payment; MidgarKit has the packs, the store page and the stream.

## Think: seven rules

1. **The person's own computer comes first.** Where one can paint, Set Up is the big button and its models head the menu. Cloud stands beside it and is never what the app would rather sell.
2. **Nothing leaves without a press.** No picture moves to the cloud because a computer is off, busy or slow. The app offers it for that one picture and the choice of model stays as it was.
3. **It is said where it is chosen**, not in a policy: "Leaves your network" is the heading over the row.
4. **One word: picture.** Not credit and not edit. A 2K picture counts as 2 and a 4K picture as 4.
5. **A price is on the button** before it is spent, and one that failed was never spent.
6. **What was bought is used without Pro.** Steering an agent is what Pro is for (D58), and a cloud picture steers nothing. It asks `CloudGate`, never `SteerGate`, and never starts or spends a day of the Pro week. The person's own card stays part of Pro and is never counted.
7. **An agent cannot spend one.** No route, link, shortcut or tool paints in the cloud. Only Generate does.

## Money

| Who | What they get | What it costs me at most |
| --- | --- | --- |
| Everybody, once | 5 pictures | $0.21 |
| Pro by the month or the year | 20 a month, unused ones kept up to 60 | $0.84 a month |
| Pro bought once, and the unlock from before 2.0 | 50, one time | $2.10 |
| Anybody, 10 / 40 / 120 pictures | $2.99 / $9.99 / $24.99, never expire | $0.42 / $1.68 / $5.04 |

A picture is $0.042 at 1K, $0.059 at 2K and $0.123 at 4K (measured for D84), so 1, 2 and 4 cover each size. After Apple's 15% a month of Pro keeps about 88% if every picture is used, a year 70%, a year in the half-price countries 40%, and the packs 83%, 80% and 76%.

- Pro's prices, plans and their order do not change. The packs are PixiePocket's, at PixiePocket's prices, as three new consumables: `com.guitaripod.tailscode.pictures.10`, `.40` and `.120`. They are not shared with PixiePocket, because wallets are kept apart by app.
- Spent in this order: Pro's, then free ones, then bought ones.
- When Pro ends its pictures rest, and are back if Pro is. Bought ones stay usable.
- 50 with the payment made once is a grant for the purchase itself, so family members who share it get none.
- **No weekly plan.** Studio Weekly at $4.99 comes back as a question if at least a quarter of those who buy a pack buy another within 30 days.
- What this earns by itself is small: at the size the app is now, one install in twenty making a cloud picture is nine people a week. It is worth building because it takes away a dead end and makes the two plans that renew worth more each month.

## Design

Pictures of every screen: `docs/cloud-pictures-mocks/iphone-ways-in.png`, `iphone-in-use.png`, `mac.png`.

### 1 and 2. The page before there is a machine

`FirstPicture` gets a second offer beside its button, `cloud: CloudOffer?`, filled only where this copy can sell and paint in the cloud.

- **No computer can** (`.impossible`, or no server at all): the title is *Make your first picture*, the button *Make a Picture Now*, and the reason the computer cannot is the last of three facts. *Use a computer of your own* opens today's page with its reason, its advice and Look Again.
- **One can** (`.offer`): nothing moves. Under Set Up stands *Make One in the Cloud Now*, with "5 free, painted by Google or OpenAI" in it.
- **While it downloads** (`.working`): choosing one of the four ideas still means "paint this when it is ready". The chosen card gets a second line, *Now, in the cloud*. The wait is the best moment there is to show a picture.
- **Something to repair** (`.trouble`, a driver, an update) keeps its page and its button, with the cloud as the quiet second one.

Pressing it opens the Studio with Cloud chosen and the keyboard up. It paints nothing by itself. This is the only place the app brings the cloud up; there is no banner on Home, no notice and no badge.

### 3. Asked once

The first Generate with Cloud chosen opens a sheet before anything is sent. It names what is sent (the words and the attached pictures), to whom (Midgar, then Google, and OpenAI when Google cannot), that neither trains on it, how long they keep a record (Google 55 days, OpenAI 30), and that Midgar's copy is deleted once the picture is here. *Send and Paint* or *Not Now*, which keeps the words. The answer is kept with its version and asked again if any of those facts change. Settings › Studio › Cloud Pictures shows it and takes it back.

Read on 2026-12-29: Google's API terms ("Google doesn't use your prompts … or responses to improve our products" for paid services; 55 days in the usage policy) and OpenAI's data page (30 days of abuse logs for `/v1/images`). Read again the week it ships.

### 4. Cloud is one more model

- The model menu is told in two parts: the computer's own under "On studio-pc, unlimited", and Cloud under "Leaves your network". Without a computer there is only the second.
- With Cloud chosen the chips are what the server's catalog says the model has (`GET /v1/images/models`): shape, size, how many. Steps, seed and detail go.
- The pill in the bar says what is left in place of the machine's name, and opens the balance.
- Generate says "uses 1", or "uses 2 of 34" where there is width. With too few left it reads the same and opens the balance with what is missing; the words stay.
- A picture that starts from others sends them scaled to what the model reads, without their metadata.

### 5. The same stage, shelf and Live Activity

A cloud picture is a job in the same queue, on the same stage and the same shelf, with the same notice when it lands. There are no steps, so `PictureBirth` goes by the median time of the last twenty of that size, told in seconds, and holds still past it. If the provider draws sketches they are shown. The app may be closed: the picture is asked for again by its name and collected.

The details of a finished one say *Cloud · Google · 2K · counted as 2*, in place of steps and seed.

### 6. The computer is away

The failed card has Try Again, as today, and *Paint This One in the Cloud*, with what it uses and that it leaves the network. The job moves to the cloud and is taken back from the computer first if it may have arrived (`takeBack`), so one press never makes two pictures. The same row stands in the menu of a picture waiting its turn behind others.

### 7. What is left

One page (`MidgarCreditStoreView` with a new unit, `.pictures`): how many, how many of them are Pro's and when the next 20 come, how many are bought, the three packs. Without Pro it has one more row, *Pro includes 20 a month*, which opens Pro. It opens from the pill, from Settings, and by itself only from a Generate that cannot be paid.

### 8. Pro

`ProOffer.perks` gets one line, *20 cloud pictures a month*, with "What you don't use is kept, up to 60". The payment made once names its 50 in its caption. "No server between you and your agents" stays true and stays.

### 9 and 10. From a chat, and the Mac

*Edit in Studio* needs no change: it brings the picture and the words are the next thing asked for. The Mac's Studio gets the same row, pill, sheet and page.

### Where it is not

| | |
| --- | --- |
| Linux, the direct Mac build | They sell nothing and hold no Midgar ID, so Cloud is never offered: `.gap` and `.varies` in the manifests with that reason |
| Countries where `MidgarModelRegion` says no | Not offered, and nothing says so |
| The demo world | Cloud paints a staged picture, sends nothing and counts nothing |
| The model catalog comes back empty | Cloud is gone from every copy at once, without a release. Balances stay visible |

## How it is built

### The server (mako, `~/Dev/midgar/services/intelligence`)

- **A tenant `tailscode`** (migration 060): 21 credits a picture as PixiePocket has, one tier, 1K, 2K and 4K, no stored prompts, the three packs under `com.guitaripod.tailscode.pictures.`, 105 welcome credits.
- **The free five need a fix first.** The welcome is granted only as the account is made and only to an attested device (`wallet/link.rs`). Somebody who starts on an older Mac would never get it. It is tried again on the first attested request; the key `welcome:<tenant>` already makes a second one impossible.
- **Pro's pictures** are a new module beside `realtime_plan.rs`, which already gives Psybeam's plans their minutes from the ledger's entitlements. It cannot be reused as it is, because a year has twelve helpings and unused ones stay. One row for each subscription (`app_id`, original transaction id): `pictures`, `granted_through`. A pure function brings it up to date on every balance and every claim: `min(60, pictures + 20 × whole months since granted_through)` while the plan is active, 20 on first sight. Moving from month to year keeps the original transaction, so it brings no second first helping.
  - Accepted: somebody who lapses and comes back is given the months between too, at most 60 pictures, about $2.50. Telling the two apart would take a new ledger route.
- **The 50** are granted on a balance read under the key `once:<original transaction id>`, for `PURCHASED` only.
- **One name, one picture.** The app sends the job's own ID as `Idempotency-Key`. The charge is keyed by it (today it is a new random ID on every request, `images_v2.rs`), and asking again answers the same picture or "still painting" instead of painting and charging twice.
- **Kept until collected.** The app deletes the server's copy once the file is written (`DELETE /v1/images/:id`, there already). What nobody collects is deleted after 24 hours. The sheet's promise depends on this, so it has a test of its own.
- **A ceiling for the day.** Image spend is counted and has no limit (`spend.rs`). This tenant gets $20 a day; past it the catalog answers empty and an alert goes out.

### MidgarKit

`MidgarCreditUnit.pictures`, translated. `MediaStreamClient` sends the idempotency key. The rest is used as it is.

### Tailscode

- **Core.** `ImagePlace` (`.machine(ImageGenEndpoint)` or `.cloud`) says where, apart from `ImageGenEngine`, which says with what. An engine called cloud would have to answer which files it needs and would count in every machine's readiness. The field is optional on `ImageGenJob`, so a list saved by an older version reads as machines. `CloudPainter` is a protocol (catalog, balance, paint, collect, forget) that Core only knows the shape of; `CloudPictures` holds the words, `CloudGate` the decision, `CloudConsent` the answer. The queue gets one more sender beside the one for each machine, and it paints one at a time.
- **iPhone, iPad and Mac.** `Shared/Midgar/TailscodeCloud.swift` is the painter over MidgarMedia and MidgarCredits, made in `TailscodeMidgar` and nil where there are no services. `MidgarCredits` buys through the app's `MidgarStore`, so there is still one listener for transactions.
- **Parity.** `AppCapability.cloudPictures` in the Studio's area, three manifests.
- **The guide.** The Studio's text says "with no company seeing them". It becomes: on your own computer no company sees them, a cloud picture is sent to Google or OpenAI and is counted. `FirstPictureWords.network` stays, on the page about a computer only.

### What the store has to be told

- **Age.** The rating is 4+ now. App Review raised PixiePocket to 16+ for the same models (2.3.6), so this version goes in with 16+ set by us. The alternative is a refusal and a week.
- **Privacy label**, both manifests and the policy: photos and other user content, linked to the Midgar ID, for app functionality.
- **Products**: three consumables with a review picture each. Prices are written by `midgar products tailscode --apply`, by Marcus at a terminal.
- **Review notes**: how to reach a cloud picture without a server, the five free ones, and why a consumable stands beside a subscription.
- **Store text**: "no server between you" is about agents and stays. "Nothing leaves your network", wherever it stands about pictures, goes.

## In what order

Each step ends with the command that shows it, and nothing visible ships before the last.

1. **P6.145, the server.** Idempotency key, collect and delete, the welcome's second chance, Pro's pictures, the 50, the ceiling, the tenant. `cargo test --lib && scripts/test-local.sh`, then 20 real pictures of each size, whose median and slowest tenth are written here and set the words about time.
2. **P6.146, the app.** Core and its tests first, then the Kit's unit, then iPhone, iPad and Mac behind a `BetaFeature`. `swift test --package-path TailscodeCore`, `scripts/parity.sh --check`, the StoreKit tests, each mock beside its real screen on the iPhone Air and the XS, the iPad and the Mac.
3. **P6.147, the store.** Products, age, label, policy, notes, texts; the beta case is deleted; it goes with the first version after 2.3 that is ready.

## How it is judged

28 days after the version is live, against the 28 before.

- **It works** if at least 8 installs a week make a cloud picture, and either purchases of Pro for each hundred views of its page rise or at least 5 people buy a pack.
- **It does not** under 4 a week: the big button on the page without a graphics card stays, the second button on the other page goes, and nothing more is built on it.
- **Video** is looked at only if it works. Five seconds cost $0.25 to $0.50, six to twelve pictures.
- Counted with the words the signals catalog allows: the page shown, Cloud chosen, consent given, a picture landed or failed, a pack bought.

## What could go wrong

- **The promise.** Tailscode is chosen because nothing passes through anybody. The answer is rules 2 and 3 and the sheet, and if reviews or mail say it hurts, the menu's second part becomes something that has to be turned on in Settings.
- **App Review** may call a consumable beside a subscription confusing, or want the consent worded differently. Both are words, not design.
- **Free pictures farmed.** Five for each Midgar ID on an attested device; a reinstall keeps the ID. The day's ceiling is the floor under that.
- **A provider changes its price or its terms.** The catalog's sizes and what each counts for come from the server.

## Mocks, and what looking at them changed

`docs/cloud-pictures-mocks/`: `iphone.html` and `mac.html`, drawn over real captures of the app. `render.js` makes the pictures (`PLAYWRIGHT` is the path of playwright-core, `CHROMIUM` of a headless Chromium).

- **"Edit" is gone.** The first round said "5 pictures free", "1 edit" and "20 cloud pictures" on three screens about one thing, and nobody painting from words is editing. The word is picture and the larger sizes count as more.
- **Pro said it four times.** Every plan had it as its caption, which pushed out that three yearly payments make Pro yours. One line in the list, and the payment made once names only its own number.
- **"My server" on the sheet that asks** left open whose. It names Midgar.
- **A bar with Pro's and bought pictures together** suggested that 60 was the most one can own. The bar is Pro's alone.
- **"About 20 seconds"** stood on the first page without a measurement. It is out until step 1 has one.
- **Try Again and the cloud are equally quiet** when a computer is away. A blue cloud button there would be the app choosing.
- **The pill cannot hold "Not answering"** beside Done on a phone. The bar says Away and the page says the sentence.
