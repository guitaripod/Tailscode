# Tailscode App Privacy label

Answers for App Store Connect, App Privacy section. Apple does not expose this section through the API; `store/app-privacy.json` holds the same rows and is applied with `asc web privacy plan`, `apply` and `publish` (`~/Dev/midgar/ops/runbooks/submissions-and-review.md`). It matches `Tailscode/Resources/PrivacyInfo.xcprivacy` and `TailscodeMac/Resources/PrivacyInfo.xcprivacy`. The widget, notification service and notification content extensions keep their own manifests, which collect nothing: they hold no Midgar ID and send nothing.

This replaces the earlier label, "Data Not Collected", which stops being true once purchases are reported to the Midgar ledger with a Midgar ID and the identity service keeps the App Attest key id. The Privacy Policy at https://midgarcorp.cc/tailscode/privacy must say the same before the release that carries this ships; it is not part of this repository and is not changed here.

## Top-level answers

- Do you or your third-party partners collect data from this app: Yes.
- Data used to track you: none. No data type is used for tracking. The app asks for no tracking permission and `NSPrivacyTracking` is false with no tracking domains.
- Privacy policy URL: https://midgarcorp.cc/tailscode/privacy

## Data types collected

| Data type (Apple) | Linked to the user | Used to track | Purpose | What it is in Tailscode |
| --- | --- | --- | --- | --- |
| Identifiers, User ID | Yes | No | App Functionality | The random Midgar ID: sent as the sign-in token to `api.midgarcorp.cc` for the purchase ledger and for "Your Midgar" in the More Apps screen; carried by purchases as Apple's app account token |
| Identifiers, Device ID | Yes | No | App Functionality | The app reads no advertising identifier and no vendor identifier. MidgarKit's App Attest key id, per app and per device, stored with the Midgar ID when the ID is created or joined. App Store and TestFlight builds use App Attest's production environment whether or not the app has the App Attest entitlement, so released builds create it. |
| Purchases, Purchase History | Yes | No | App Functionality | The App Store transactions of Pro, and of the tips sold until 2026-11-13, sent to the Midgar ledger with the Midgar ID. App Store Server Notifications for the app already go to the same ledger; there is no RevenueCat SDK in the app. |
| Usage Data, Product Interaction | No | No | Analytics | The anonymous More Apps events (opened, shown, tapped) and the purchase event with the product id, sent by MidgarKit's signals with no identifier. From the first version released after 2026-11-27, through the same anonymous client, the app also counts which of its features are used in a week (chat, the Agents board, the Studio and others from a fixed list), whether the install is free, on a trial, paying or lapsed, how soon after installing the first answer an agent finished came, and, held back for hours and counted one fact at a time, what led up to a purchase. Each is a word from a fixed list; none carries an identifier, a conversation, a prompt, a file or a machine name. |
| User Content, Customer Support | Yes | No | App Functionality | New with the bug board (MidgarKit 4.28.0, decision D70 of the Midgar monorepo): what a person writes in Report a Bug, the answers they get, and whether they pressed Me Too on a known problem, sent to `api.midgarcorp.cc/v1/board` with the Midgar ID and only when the person sends it. Kept until the person deletes it, or a year after the last thing that happened in it. A copy goes to a private GitHub repository under an id of its own, without the Midgar ID, and to Anthropic's Claude only after the person said yes to that on the board. Publish it before the first version that has the board goes on sale. |
| User Content, Photos or Videos | Yes | No | App Functionality | New with the bug board: the pictures a person attaches to a report, up to four at a time, without their metadata, sent and kept like the report above and deleted after 180 days at the latest. The screenshot a person is asked about stays in memory unless they send it. From the version with cloud pictures also: the pictures a person attaches to a cloud picture and the picture that comes back, once they have agreed on the sheet that asks. They go through `api.midgarcorp.cc` to OpenAI, which checks them, and to Google, which paints (OpenAI when Google is down). The attached ones are not kept; the finished one is deleted when the app has it and after a day at the latest. |
| User Content, Other User Content | Yes | No | App Functionality | From the version with cloud pictures: the words of a cloud picture, sent the same way and never kept. What stays for 90 days is that a picture was made or refused, when and by which rule, with the Midgar ID. |
| Diagnostics, Other Diagnostic Data | Yes | No | App Functionality | New with the bug board: the facts that go along with a report, shown to the person before they send it: the app's version and build, how it was installed, the system version, the device model, the language, the text size, the accessibility features in use, the kind of connection, Low Power Mode, what was bought in the app, how the person came to the page and, when they came from a crash's message, that crash's fingerprint. |
| Diagnostics, Crash Data | No | No | App Functionality | From the same version: when the app crashes or freezes, MidgarKit sends one crash card to `api.midgarcorp.cc/v1/signals/diagnostics`: the kind of fault, the code addresses on the stack, the last screens shown (from a fixed list), the app build, the OS version and the device model, at most five a day. It holds no memory, no conversation, prompt or file text, no file path, no server or machine name, no Midgar ID and no device identifier, and the request carries no `Authorization` header. A TestFlight or development build sends none, and Usage Counts off stops it. |
| Diagnostics, Performance Data | No | No | App Functionality | From the same version: daily numbers from MetricKit, sent as anonymous counts through the same signals client: how long the app takes to start, how long it stopped responding, the memory it used and how often the system ended it. Usage Counts turns them off too. |

Everything else is "Data Not Collected".

## Data types answered "not collected", and why

- Contact Info, Contacts, Browsing History, Search History, Sensitive Info, Financial Info, Health & Fitness, Location: none. Conversations, prompts, files and server credentials travel between the app and the servers the person runs over their own tailnet and never reach the developer. A picture made with Cloud in the Studio is the one exception and is in the table above. Server credentials stay in the Keychain.
- Other Diagnostic Data beyond what goes along with a report (row above): none. Only that, the crash cards and the daily performance numbers in the table leave the device; MetricKit's full reports and the log file (`tailscode.log`) stay on it, and the log is shared only when the person exports it or mails the diagnostic summary.
- Direct requests to the Ollama and DeepSeek usage endpoints and to Google, which the person enables with their own keys, go from the device to those providers and are not collected by the developer.

## Third-party SDK notes

- MidgarKit: `MidgarPortal` ships a manifest that declares Product Interaction for Analytics, not linked, matching the row above. `MidgarCore`, `MidgarCommerce` and `MidgarUI` send only the Midgar ID, the App Attest key id, the ledger reports and the anonymous counts and crash cards described above, and `MidgarBoardUI` what a person sends on the bug board; Settings › About › Usage Counts on the phone and Settings › General › Usage Counts on the Mac turn the counts and the cards off.
- CodingAgentKit: no data collected.

## Required-reason APIs (in the manifests, not in the label)

- UserDefaults `CA92.1` (own settings and caches), File timestamp `C617.1` (files the app wrote).

## Which copy collects

The App Store iPhone and iPad app and the App Store Mac app (`TailscodeMacStore`) create the Midgar ID and report purchases. The direct Mac build sells nothing, creates no Midgar ID and starts no MidgarKit service; it is not on the App Store and its copy of the manifest does not apply.
