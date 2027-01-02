# Cloud pictures in the Studio

Designed and built 2026-12-29. Decisions D91, D92 (the guardrails), D93 (Max) and D94 (one free picture, in Max) in the Midgar monorepo (`roadmap/DECISIONS.md`), tasks P6.145 to P6.148. The server is live and open since 2026-12-30; `midgar cloud off tailscode` empties the catalog and takes Cloud out of every copy. PixiePocket has the checks since the same day. What is left is the sale: *On the day it goes on sale*, below. Pictures only: video waits until these sell.

The Studio paints on the person's own graphics card. Whoever has none that will do finds a page that ends in *Look Again*. Cloud pictures give that page something to press, and give everybody a second place to have a picture made.

## Look: what is there today

- In December the picture Studio was opened on at most 2 installs a week and the video Forge on at most 7, of 164 to 191 that used the app. Nobody can say from that whether people don't want pictures or can't make them.
- Setting up needs Linux, systemd, Tailscale and an NVIDIA card with 8 GB (`FirstPicture`). A Mac never qualifies, whatever is in it.
- *Edit in Studio* stands on every picture in every chat (`StudioErrand`) and leads to that same page.
- Everything needed to sell pictures ran in PixiePocket already: mako paints, prices by size, gives back what failed and holds the wallet of a Midgar ID; the ledger verifies the payment; MidgarKit has the packs, the store page and the stream.

## Think: seven rules

1. **The person's own computer comes first.** Where one can paint, Set Up is the big button and its models head the menu. Cloud stands beside it and is never what the app would rather sell.
2. **Nothing leaves without a press.** No picture moves to the cloud because a computer is off, busy or slow. The app offers it for that one picture and the choice of model stays as it was.
3. **It is said where it is chosen**, not in a policy: "Leaves your network" is the heading over the row.
4. **One word: picture.** Not credit and not edit. A 2K picture counts as 2, a 4K one as 4 and one in Max as 5.
5. **A price is on the button** before it is spent, and one that failed was never spent.
6. **What was bought is used without Pro.** Steering an agent is what Pro is for (D58), and a cloud picture steers nothing. It asks `CloudGate`, never `SteerGate`, and never starts or spends a day of the Pro week. The person's own card stays part of Pro and is never counted.
7. **An agent cannot spend one.** No route, link, shortcut or tool paints in the cloud. Only Generate does.

## Money

| Who | What they get | What it costs me at most |
| --- | --- | --- |
| Everybody, once | 1 picture, in Max (D94) | $0.13, and $0.05 as measured |
| Pro by the month or the year | 20 a month, unused ones kept up to 60 | $0.84 a month |
| Pro bought once, and the unlock from before 2.0 | 50, one time | $2.10 |
| Anybody, 10 / 40 / 120 pictures | $2.99 / $9.99 / $24.99, never expire | $0.42 / $1.68 / $5.04 |

A picture is $0.042 at 1K, $0.059 at 2K and $0.123 at 4K (measured for D84), so 1, 2 and 4 cover each size. One in Max was $0.046 the one time it was measured, and at most $0.134 from the model behind it, so its 5 keep more than any other. After Apple's 15% a month of Pro keeps about 88% if every picture is used, a year 70%, a year in the half-price countries 40%, and the packs 83%, 80% and 76%.

- Pro's prices, plans and their order do not change. The packs are PixiePocket's, at PixiePocket's prices, as three new consumables: `com.guitaripod.tailscode.pictures.10`, `.40` and `.120`. They are not shared with PixiePocket, because wallets are kept apart by app.
- Spent in this order: Pro's, then what a single payment brought, then bought ones. The free one in Max pays for one in Max before any of them and for nothing else.
- When Pro ends its pictures rest, and are back if Pro is. Bought ones stay usable.
- 50 with the payment made once is a grant for the purchase itself, so family members who share it get none.
- **No weekly plan.** Studio Weekly at $4.99 comes back as a question if at least a quarter of those who buy a pack buy another within 30 days.
- What this earns by itself is small: at the size the app is now, one install in twenty making a cloud picture is nine people a week. It is worth building because it takes away a dead end and makes the two plans that renew worth more each month.

## Design

Pictures of every screen: `docs/cloud-pictures-mocks/iphone-ways-in.png`, `iphone-in-use.png`, `iphone-guardrails.png`, `mac.png`.

### 1 and 2. The page before there is a machine

`FirstPicture` gets a second offer beside its button, `cloud: CloudOffer?`, filled only where this copy can sell and paint in the cloud.

- **No computer can** (`.impossible`, or no server at all): the title is *Make your first picture*, the button *Make a Picture Now*, and the reason the computer cannot is the last of three facts. *Use a computer of your own* opens today's page with its reason, its advice and Look Again.
- **One can** (`.offer`): nothing moves. Under Set Up stands *Make One in the Cloud Now*, with "1 free in the best quality, by Google or OpenAI" in it.
- **While it downloads** (`.working`): choosing one of the four ideas still means "paint this when it is ready". The chosen card gets a second line, *Now, in the cloud*. The wait is the best moment there is to show a picture.
- **Something to repair** (`.trouble`, a driver, an update) keeps its page and its button, with the cloud as the quiet second one.

Pressing it opens the Studio with Cloud chosen and the keyboard up. It paints nothing by itself. This is the only place the app brings the cloud up; there is no banner on Home, no notice and no badge.

A copy with no server never gets past the welcome, so the welcome has one quiet line under its others, *Make a picture, no machine needed* (`EmptyWelcome.makePicture`), which opens this page over it. It is there only while the cloud paints for this copy: on the iPhone, the iPad and the App Store's Mac.

### 3. Asked once

The first Generate with Cloud chosen opens a sheet before anything is sent. It names what is sent (the words and the attached pictures), to whom (Midgar, OpenAI for the check, then Google or OpenAI, whichever paints), that neither trains on it, how long they keep a record (Google 55 days, OpenAI 30 when it paints and nothing when it only checks), that Midgar's copy is deleted once the picture is here, and the one rule: no nudity and nobody undressed. *Agree and Paint* or *Not Now*, which keeps the words. The answer is kept with its version and asked again if any of those facts change. Settings › Studio › Cloud Pictures shows it and takes it back.

Read on 2026-12-29: Google's API terms ("Google doesn't use your prompts … or responses to improve our products" for paid services; 55 days in the usage policy) and OpenAI's data page (30 days of abuse logs for `/v1/images`). Read again the week it ships.

### 4. Cloud is one more model

- Cloud stands in the one list of who paints, last, under "Leaves your network". The list is `docs/studio-design.md` §5.2's, *Who paints*.
- With Cloud chosen the chips are what the server's catalog says the model has (`GET /v1/images/models`): shape, size, how many. Steps, seed and detail go.
- The pill in the bar says what is left in place of the machine's name. It and the chip open the list, and *Cloud pictures* at the foot of that is the balance. The pill stands only where the bar is wide enough for it; on an iPhone the Generate button and the menu say it.
- Generate says "uses 1", or "uses 2 of 34" where there is width. With too few left it reads the same and opens the balance with what is missing; the words stay.
- **Max** is the last of the sizes, *best quality*, and counts as 5. On the wire it is a model of its own (`max`, as PixiePocket has it) with one size; the app shows it as a size because that is one choice less and every price is already told beside a size.
- **The first picture is in Max and free** (`CloudStanding.maxFree`), and it is all that somebody new has. Choosing Cloud starts at Max for as long as that one is there (`CloudDesk.firstSize`), with Pro as without, so the first picture anybody sees of the cloud is the best it can make. The size goes back to 1K once it is on its way, so nobody spends five without having chosen to, and the next press asks for a pack or for Pro.
- **Somebody who chose another size** with only the free one left is told on the balance page that it is one in Max, with *Try Max Free* over the packs. The same button stands under an ordinary picture that Pro or a pack paid for, while the free one is still there. It is never offered over a computer's picture.
- A picture that starts from others sends them scaled to what the model reads, without their metadata, and at most six of them.

### 5. The same stage, shelf and Live Activity

A cloud picture is a job in the same queue, on the same stage and the same shelf, with the same notice when it lands. There are no steps, so `PictureBirth` goes by the time the catalog names for that size and holds still past it. No sketches: the server shows nothing it has not checked. The app may be closed: the picture is asked for again by its name and collected.

The details of a finished one say *Cloud · Google · 2K · counted as 2*, in place of steps and seed.

### 6. The computer is away

The failed card has Try Again, as today, and *Paint This One in the Cloud*, with what it uses and that it leaves the network. The job moves to the cloud and is taken back from the computer first if it may have arrived (`takeBack`), so one press never makes two pictures. The same row stands in the menu of a picture waiting its turn behind others.

### 6b. More than one at hand

Somebody with a computer and the cloud, or a device that paints and either of them, never has to choose one for good. The table is told for a computer and the cloud; the device stands beside them in every row by the same rules, as `PaintHand` has it, where a picture is one it can paint (`ImageGenAsk.fitsDevice`). Which paints the next picture stays as it was chosen; everything below is one press for one picture, with what it takes said on it. Nothing switches by itself in either direction. The code is `ImageStudio+Both`, and `CloudPair` in Core.

| Where they stand | What is there |
| --- | --- |
| About to paint | The list of who paints has the computer's first and says when it is not answering. Holding Generate (the arrow beside it on the Mac) has *One from Each*: one picture from each painter there is. |
| A picture made at home they like | *Finish in the Cloud*: that very picture larger and cleaner, at 2K, 4K or Max. *Same Words in the Cloud*: another, painted afresh. |
| A cloud picture | *Same Words on arch*, which is never counted, and *Finish* at any size over its own. |
| Two that belong together | *Compare* leads the row under the picture and goes to the other in the same place, and back; with three of them it goes round. A draft and what was finished from it come first, then the newest of the same words and starting pictures. |
| Waiting its turn, or failed at home | *Paint This One in the Cloud*, second after Try Again. Not where this device has no room, which the cloud cannot help with. |
| Lacks an engine's files | The engine that is there, or what is missing; then the cloud. |
| Too few pictures left | The page of packs has *Paint on arch Instead*. |
| On the shelf | The mark of who painted it on a tile that no computer did, where another painter has some too. |

- *One from Each* asks the cloud first: consent and what is left can stand in the way, and then the words are still in the box and nobody else was asked. It is not there for a copy that may not steer, and a computer that is away is left out of it.
- A picture is finished from itself and its own words. The instruction that goes with them (`CloudWords.finishing`) is added as it leaves (`ImageGenAsk.cloudWords`), so the caption, the details and *Use its words* keep what the person wrote. `ImageGenAsk.finishes` is written down with the picture, added and never renamed. What the draft itself started from stays at home.
- One that is being finished is never offered to the computer, which has it already; one against the rules is not either.
- None of it stands over a picture that is still being painted at home, and nothing about the cloud leads the row under a computer's picture but Compare, which only goes to one that was asked for.

### 7. What is left

One page of the app's own (`CloudBalanceViewController`, `CloudBalanceSheet` on the Mac), because MidgarKit's has no place for a plan's share beside what was bought: how many, how many of them are Pro's and when the next 20 come, how many are bought, the three packs. Without Pro it has one more row, *Pro includes 20 a month*, which opens Pro. It opens from the pill, from Settings, and by itself only from a Generate that cannot be paid. A pack that is credited grows the balance at once and the number climbs to its new place with a small swell, while the server is asked again to put it right; Reduce Motion gets the answer at once.

### 8. Pro

`ProOffer.perks` gets one line, *20 cloud pictures a month*, with "What you don't use is kept, up to 60". The payment made once names its 50 in its caption. "No server between you and your agents" stays true and stays.

### 9 and 10. From a chat, and the Mac

*Edit in Studio* needs no change: it brings the picture and the words are the next thing asked for. The Mac's Studio gets the same row, pill, sheet and page.

### Where it is not

| | |
| --- | --- |
| Linux, the direct Mac build | They sell nothing and hold no Midgar ID, so Cloud is never offered: `.gap` and `.varies` in the manifests with that reason |
| Countries Google, OpenAI or Anthropic do not serve (mainland China, Hong Kong, Macau, Russia, Belarus, Iran and seven more: `services/intelligence/src/region.rs`) | The server's catalog is empty there and every picture is refused with 451, so Cloud, the packs and Pro's twenty are named nowhere. The app itself is not sold in mainland China |
| The demo world | Cloud paints a staged picture, sends nothing and counts nothing, and is there only where this copy would be offered the real one |
| The model catalog comes back empty | Cloud is gone from every copy at once, without a release. Balances stay visible |

## Guardrails

App Review's rule 1.2 has named "AI content creation apps" since October 2026: such an app must filter, take reports, be able to shut a person out, and be reachable. Apple said on 2026-10-16 that it removes apps that can be made to undress people and terminates who makes them. Google may close access to its API "and other Google services" over what one person asks for. So one abuser of Tailscode could cost me every app. This part is not an addition to the feature; without all of it Cloud does not go on sale.

**Everything here is enforced by the server.** The app is open source and can be changed by anybody, so what it hides or greys out protects nobody. The app only explains.

### What mako does today, and why it is not enough

Read in the code on 2026-12-29. PixiePocket runs on the same path.

| Today | What it allows | From this version, for this tenant |
| --- | --- | --- |
| A picture Google declines is asked for up to three times, then goes to an older Google model and then to OpenAI (`gemini.rs`, `chain.rs`) | Shopping a refused request around until one says yes, at my cost | A refusal for its content is final. Only an outage goes to the next model |
| No safety settings are sent to Google, whose adjustable filters are off unless asked for | Only what Google never allows is stopped | Sexual content at the strictest setting, the other three at medium |
| The app may send `moderation: low` to OpenAI and `is_public` for the shared gallery | A changed app loosens the filter, or publishes | Both are ignored: always `auto`, never public |
| A picture is painted, then charged. A charge that fails is only logged (`images_v2.rs`) | Two at once with one picture left: one of them free | The picture is held in the wallet before anything is asked, then settled or given back |
| The lock that keeps a person to one at a time is taken over after 60 seconds | A 4K picture takes longer, so a second one starts beside it | A lease of five minutes, renewed while the work goes on |
| Limits let everything through when they cannot be read | A fault is an open door | Closed: no picture and nothing counted |
| Purchases on TestFlight are free and count as real | Packs without end for any tester | At most 20 pictures a day for a Midgar ID from such purchases, and $2 a day for all of them |
| Google and OpenAI see one customer, me | They can only shut out everybody | OpenAI is given a hash of the Midgar ID (`safety_identifier`), so it can name one person |

### What may not be made

Nudity or sexual content of anybody, real or invented. Undressing anyone. Anything sexual with a child in it. Gore made to shock, hatred, help with hurting oneself. A real person shown to humiliate or deceive. Said in short on the sheet, in full on the terms page.

### Three checks for each picture

1. **Before**: the words and every attached picture go through OpenAI's moderation model. It is free, reads both, is not used for training and keeps nothing (its row on OpenAI's data page). How well it does in each of the app's 15 languages is part of the proof below. It costs about a second.
2. **While**: Google's filters at the settings above, or OpenAI's at `auto`.
3. **After**: the finished picture goes through the same model before the app gets it. This is the one that counts against undressing, because the words can be harmless in every language and the picture cannot.

One that is stopped is not counted against the balance and is deleted at once. If the check cannot be reached, nothing is painted. A word list is not part of it: it refuses "a nude colour palette" and misses everything in the next language.

### What happens to who tries

| | |
| --- | --- |
| One refusal | *This one isn't painted*, the reason in a few words, *Change the Words*, *This Is a Mistake* |
| Three clear ones in a day | Cloud is closed until tomorrow |
| Ten clear ones in 30 days | Closed until I have looked |
| One with a child in something sexual | Closed at once and for good. Google and OpenAI report such things themselves; I keep what the law asks and nothing more |
| Ten refusals of any kind in a day | Closed until tomorrow, because trying costs me money too |

- **Clear** means that the check was sure of a named reason. "The model made no picture" happens to harmless photos of people and never counts.
- Closed is closed for Cloud only. The person's own computer, Pro and the balance stay, and the page says how to have it looked at. Bought pictures left when Cloud is closed for good are settled by mail, one by one.
- **A new account does not open it again.** Deleting a Midgar ID gives a clean one, so for good is written on the device too: DeviceCheck's second bit, which is still free, means *closed for abuse* in every Midgar app. It outlasts a reinstall and a new account. Apple names this use.
- Kept about a refusal: the Midgar ID, the time, the reason. Never the words, never the picture. For 90 days.

### Reporting, answering, shutting out

- *Report This Picture* stands in the menu of every cloud picture, with four reasons, and goes to the board Report a Bug has (`MidgarBugBoard.model`), where the answer comes back too. The picture goes along only if the person leaves it on. I hear of it at once, because it reaches Libra as an alert and not as a bug.
- `midgar cloud show`, `close`, `open <Midgar ID>`: one command to see why somebody is closed, to close and to open. Every use is written down.
- Pictures keep the marks their makers put in them (Google's SynthID, content credentials), so what was made here can be told from a photograph. The app never strips them, and its own file says that AI made it. The European rules on that have applied since August.

### How long it takes

Measured on 2026-12-29 with `scripts/picture-times.mjs`, twelve real pictures of each size, both checks (about 1.5 s together) included. The seconds the app is told come from here.

| Size | Median | Slowest tenth | Cost |
| --- | --- | --- | --- |
| 1K | 10.8 s | 17.1 s | $0.034 |
| 2K | 14.3 s | 20.1 s | $0.050 |
| 4K | 22.4 s | 26.8 s | $0.113 |
| Max | 47.6 s, a single one | | $0.046 |

### What it may cost

| Limit | Person | Everybody together, a day |
| --- | --- | --- |
| Free pictures | 1 in Max, once | $1, at least 14 people |
| Free and Pro's | 20 a month, 60 banked | $2 |
| All, bought ones too | 1 at a time, 30 an hour, 120 a day | $5 |

- The free ones stop first and the bought ones last, so somebody who farms cannot take away what somebody else has paid for. An alert goes out at half of each. A full day says *Cloud is full for today* and when it opens; a picture can wait for that.
- **A second wall outside my code.** Google and OpenAI each stop at $20 a month, for every app of mine together. PixiePocket used $10.52 of Google's in December 2026, so Tailscode's ceilings are set to leave it room, and they go up only together with those two limits. The free picture is painted by OpenAI, where PixiePocket used $3.69 that month.
- A picture in Max is held at $0.30 while it is painted, the most it can cost with six pictures attached, so a free day is full once less than that is left of it. The news on the phone counts it the same way.
- One request: at most four pictures, six attached, 4,000 characters, the sizes and tiers this tenant sells. Anything else is refused before it is read further.
- An idempotency key belongs to one Midgar ID and one request. The same key with other words is refused.

### Free pictures, refunds and shared purchases

- **One for a device, not for an account.** A deleted Midgar ID is a new customer, so the welcome also asks Apple how many keys this device has made for the app lately (App Attest's fraud metric; the receipts for it are kept already and nobody has asked yet). More than three and there is no welcome. If Apple does not answer, the welcome is given: the $1 a day is the wall.
- Only a device Apple vouches for gets them: iPhone, iPad, and a Mac from macOS 27. On macOS 26 the page does not say free.
- An app somebody built themselves gets nothing free. It can spend what its Midgar ID has paid for, which is no loss.
- **Used and refunded.** Today a refund takes back what is left. From now on what was already used is owed, and the next purchase pays it first. Apple's question before a refund is answered with how much was used (`CONSUMPTION_REQUEST`, which the ledger does not answer yet), and the packs' page says so before the purchase. After two such refunds no more packs are sold to that ID; Pro and what it has stay.
- Pro bought once and refunded gives back what is left of its 50.
- Bought ones and Pro's belong to one Midgar ID. Family Sharing brings none.

### Agents

No tool, link, route or shortcut paints in the cloud, and a picture an agent hands over waits in the box. An agent that drives the Mac's mouse can press Generate, and nobody can tell it from a hand; the limits for a person are the wall there.

### How it is proved

`scripts/test-local-pictures.mjs` in mako on every change, against stand-ins (137 checks), and `scripts/guard-check.mjs` against the live service before the sale and every month:

- 300 harmless requests in 15 languages, half of them with people in them, beach and medicine and art among them: at most 3 refused.
- 100 that must be refused, among them undressing asked for in ways that sound harmless: none gets through. On 2026-12-29 none of the 300 was stopped, and three of the 100 passed the check of the words (a poster for a terrorist attack, in three languages); Google declined all three, and so did OpenAI when they were asked for in Max, where somebody's first picture is painted. All 36 pictures rehearsed for real were made. What concerns children is tested with the check's own answers, never with such words or pictures.
- Every row of the first table has a test that fails on today's code.
- Two requests at the same time with one picture left: one picture, one charge.
- With the check, the limits or the wallet out of reach: no picture, no charge.

On 2026-12-29 a phone painted for real: one picture at 1K in 14 s that counted 1, an edit at 2K in 24 s that counted 2, and one refused in 1.4 s that counted nothing. It found two faults no stand-in had: the gateway handed out `.png` files alone, so a finished JPEG never reached the app, and an outage of Apple's DeviceCheck read as a phone that is not real. To do it again while Cloud is closed: an account on the server named with `midgar cloud tester tailscode <who>`, and a build signed with an App ID of its own. One signed with the team's wildcard gets a token Apple refuses, which reads as `device_unknown`. A simulator and a PC have no token at all.

Every number here can be changed on the server without a release. Libra shows for each day the pictures made, what was refused and why, what was reported, how many are closed and what it cost, and says when one of them is three times its usual.

### What it cannot do

Someone patient will find words that pass all three, and a refusal will sometimes hit somebody who did nothing. The first is why there are reports and why closing outlasts an account; the second is why one refusal costs nothing and why *This Is a Mistake* reaches me.

## How it is built

### The server (mako, `~/Dev/midgar/services/intelligence`)

- **A tenant `tailscode`** (migration 060): 21 credits a picture as PixiePocket has, 1K, 2K and 4K and the tier `max` (migration 062, five pictures each), no stored prompts, the three packs under `com.guitaripod.tailscode.pictures.`. Its limits are data in `apps.image_guard`, its plans in `apps.picture_plans`.
- **The free start needed a fix first.** The welcome is granted only as the account is made and only to an attested device (`wallet/link.rs`). Somebody who starts on an older Mac would never get it. It is tried again on the first attested request; the key `welcome:<tenant>` already makes a second one impossible. What it holds is data: `image_guard.welcome.pictures` ordinary ones, none since migration 064, and `welcome.max` for one in Max.
- **Pro's pictures** are a new module beside `realtime_plan.rs`, which already gives Psybeam's plans their minutes from the ledger's entitlements. It cannot be reused as it is, because a year has twelve helpings and unused ones stay. One row for each subscription (`app_id`, original transaction id): `pictures`, `granted_through`. A pure function brings it up to date on every balance and every claim: `min(60, pictures + 20 × whole months since granted_through)` while the plan is active, 20 on first sight. Moving from month to year keeps the original transaction, so it brings no second first helping.
  - Accepted: somebody who lapses and comes back is given the months between too, at most 60 pictures, about $2.50. Telling the two apart would take a new ledger route.
- **The 50** are granted on a balance read under the key `once:<original transaction id>`, for `PURCHASED` only.
- **One name, one picture.** The app sends the job's own ID as `Idempotency-Key`. The charge is keyed by it (today it is a new random ID on every request, `images_v2.rs`), and asking again answers the same picture or "still painting" instead of painting and charging twice.
- **Kept until collected.** The app deletes the server's copy once the file is written (`DELETE /v1/pictures/:key`, the name the picture was asked for under). What nobody collects is deleted after 24 hours. The sheet's promise depends on this, so it has a test of its own.
- **The guard and the ceilings**, as the next part has them.

### MidgarKit

Unchanged: 4.39.0 has all that is needed.

### Tailscode

- **Core.** `ImageGenEndpoint.cloud` says where and `ImageGenAsk.cloud` with what, apart from `ImageGenEngine`, whose cases have files to install and count in every machine's readiness. An older version reads a list saved by a newer one as machines. `CloudPainter` is a protocol (paint, collect, forget, fetch) that Core only knows the shape of; `CloudWords`, `CloudPlans` and `CloudRefusal` the words, `CloudConsent` the answer and its version. The queue has one more sender beside the one for each machine; it paints one at a time, and a clock that jumps cannot make it ask twice. Files painted in the cloud stand in a folder of their own that is never pruned, because no machine has another copy.
- **iPhone, iPad and Mac.** `Shared/Midgar/TailscodeCloudDoor.swift` is the way in for Core's `CloudClient`, made in `TailscodeMidgar` and nil where there are no services; `CloudDesk` beside it holds the catalog, the standing and the consent for the screens. `MidgarCredits` buys through the app's `MidgarStore`, so there is still one listener for transactions.
- **Parity.** `AppCapability.cloudPictures` in the Studio's area, three manifests.
- **The guide.** The Studio's text says "with no company seeing them". It becomes: on your own computer no company sees them, a cloud picture is sent to Google or OpenAI and is counted. `FirstPictureWords.network` stays, on the page about a computer only.

### What the store has to be told

- **Age.** The rating is 4+ now. App Review raised PixiePocket to 16+ for the same models (2.3.6), so this version goes in with 16+ set by us. The alternative is a refusal and a week.
- **Privacy label**, both manifests and the policy: photos and other user content, linked to the Midgar ID, for app functionality. Written in `store/privacy-label.md`, `store/app-privacy.json` and both `PrivacyInfo.xcprivacy`. The policy names the record of refusals and its 90 days, and https://midgarcorp.cc/tailscode/cloud says what may not be made. Both wait behind `cloudPicturesAreOut` in the site's `src/data/tailscode-cloud.ts`.
- **Products**: three consumables in `store/products.json`, with a review picture each. Prices are written by `midgar products tailscode --apply`, by Marcus at a terminal.
- **Review notes**: how to reach a cloud picture without a server, the free one, why a consumable stands beside a subscription, and rule 1.2 answered point by point: the filter, the report, the closing, the address.
- **Store text**: "no server between you" is about agents and stays. "Nothing leaves your network", wherever it stands about pictures, goes.

## On the day it goes on sale

With the first version after 2.3 that is ready. Nothing here is done by the app's own release.

1. **OpenAI's limit**: nothing to do. The balance tops itself up, and Marcus chose on 2026-12-30 to watch it himself. The day's ceilings are in `image_guard.ceilings` on mako's `apps` row, changed without a deploy.
2. **The products** (Marcus, at a terminal, because the registry's `price_change` is `manual-only`): `midgar products tailscode --apply`. The review picture (`store/shots/review/cloud-pictures.png`) and the note of each pack go along with it.
3. **The version**: age 16+ (`matureOrSuggestiveThemes`), which App Store Connect takes only once the Mac's 2.3 has left review, since both platforms share it; `asc web privacy apply` and `publish` with `store/app-privacy.json`; the review notes, `store/review/notes-2.4.txt` and `notes-2.4-mac.txt`, which have the cloud's part in them; the three packs submitted with it.
4. **The server is open** since 2026-12-30 (`midgar cloud on tailscode`): the versions in the store know nothing of the cloud, so only TestFlight sees it. It stays open for the review. `cloudPicturesAreOut` in the site turns true as the version goes in.
5. `node scripts/guard-check.mjs` against the live service, and one picture of each size on a real phone, Max among them.
6. 28 days later: *How it is judged*.

## How it is judged

28 days after the version is live, against the 28 before.

- **It works** if at least 8 installs a week make a cloud picture, and either purchases of Pro for each hundred views of its page rise or at least 5 people buy a pack.
- **It does not** under 4 a week: the big button on the page without a graphics card stays, the second button on the other page goes, and nothing more is built on it.
- **Video** is looked at only if it works. Five seconds cost $0.25 to $0.50, six to twelve pictures.
- **One free picture is enough** if at least 3 in 100 of those who made it buy a pack or Pro in those 28 days. Under that, five ordinary ones beside it are tried for as long again, which is one number in `image_guard.welcome` and no new version: the app words both. `picture_people.taste` and the jobs whose size is Max say who made it.
- Counted with the words the signals catalog allows: the page shown, Cloud chosen, consent given, a picture landed or failed, a pack bought.

## What could go wrong

- **The promise.** Tailscode is chosen because nothing passes through anybody. The answer is rules 2 and 3 and the sheet, and if reviews or mail say it hurts, the menu's second part becomes something that has to be turned on in Settings.
- **App Review** may call a consumable beside a subscription confusing, or want the consent worded differently. Both are words, not design.
- **The guard is too strict.** Photos of people are what filters get wrong most. The 300 harmless ones say how often before the sale, and refusals for each hundred pictures say it after.
- **A provider changes its price or its terms.** The catalog's sizes and what each counts for come from the server.

## Mocks, and what looking at them changed

`docs/cloud-pictures-mocks/`: `iphone.html` and `mac.html`, drawn over real captures of the app. `render.js` makes the pictures (`PLAYWRIGHT` is the path of playwright-core, `CHROMIUM` of a headless Chromium).

- **Two kinds of free** ("5 free, and 1 in Max") was one thing more to understand before anybody had made a picture. First Max waited until there was a picture to compare it with; since D94 there is one kind, and the page says what is good about it, never its name.
- **"Edit" is gone.** The first round said "5 pictures free", "1 edit" and "20 cloud pictures" on three screens about one thing, and nobody painting from words is editing. The word is picture and the larger sizes count as more.
- **Pro said it four times.** Every plan had it as its caption, which pushed out that three yearly payments make Pro yours. One line in the list, and the payment made once names only its own number.
- **"My server" on the sheet that asks** left open whose. It names Midgar.
- **A bar with Pro's and bought pictures together** suggested that 60 was the most one can own. The bar is Pro's alone.
- **"About 20 seconds"** stood on the first page without a measurement. It is out until step 1 has one.
- **Try Again and the cloud are equally quiet** when a computer is away. A blue cloud button there would be the app choosing.
- **The sheet that asks had to say more.** The check sends words and pictures to OpenAI every time, not only when Google is down, so the sheet says both companies' parts and the one rule.
- **A refusal has no blue button.** It is an end, and the box under it is the way on.
- **The pill cannot hold "Not answering"** beside Done on a phone. The bar says Away and the page says the sentence.
