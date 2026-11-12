# Buoy

A personal macOS app for daily cognitive behavioural therapy practice: short check-ins and standard scales, written exercises, quizzes that teach the cognitive distortions, and short dialogs with an LLM companion that remembers what you worked on. Stage: working first version, built for one person's own use. It is a practice tool and not a substitute for professional care.

![Today screen](docs/today.png)

## What it does

- **Today** builds a small ordered plan: check in, take whichever scale is due, do one exercise, spot five distortions, talk.
- **Check-ins**: a 30-second daily check-in, PHQ-9, GAD-7 and WHO-5 (weekly cadence, one per day), and an intake questionnaire that tells the companion who you are.
- **Practice**: thought record, pleasure predicting, mastery and pleasure log, cost–benefit analysis, small steps, three good things, slow breathing.
- **Learn**: a field guide to the ten distortions, a five-question "spot the distortion" round that leans towards the ones you miss, and quizzes the companion writes from your history.
- **Talk**: dialogs of about eight exchanges in several modes (open talk, morning launch, evening review, guided thought record, double standard, downward arrow, behavioural experiment, micro-lesson, debrief of a result).
- **Insights**: mood, energy and tension over 30 days, scale trends, the distortions you name most, belief before and after answering thoughts, practice days.
- **Reminders**: one repeating reminder in Apple Reminders that moves to tomorrow once you have practised today, a reminder for the day a letter to yourself arrives, and one on request for what you agreed to try at the end of a dialog.
- **English and Ukrainian** interface, switched in Settings.

![A dialog](docs/conversation.png)

## How the companion is wired

The model is `gpt-6.1-sol` with `reasoning.effort = high`, called directly from the app over the OpenAI Responses API at `https://llm-gateway.example/codex/v1` (stateless: `store: false`, full history each call). There is no backend process; the app is the only thing running.

Everything lives as plain files under `~/Library/Application Support/Buoy` (override with `BUOY_HOME`):

| Path | Written by | Model access |
|---|---|---|
| `dialogs/*.json` | the app, append-only | read (`list_dialogs`, `read_dialog`, `search_dialogs`) |
| `records/*.json` | the app (quiz and worksheet results) | read (`get_results`) |
| `memory/*.md` | the model (`memory_write`, `memory_delete`) | read and write |
| `memory-log.jsonl` | the app, one line per memory change | none |
| `settings.json` | the app | none |

The model's tools are handed read-only protocols for dialogs and records (`ToolExecutor` in `Sources/BuoyCore/Tools.swift`), so no tool call can reach a transcript or a result; `toolsCannotAlterDialogsOrRecords` in the tests checks this with hostile arguments. Every memory change is shown under the message that made it and listed on the notes screen, where you can delete any note.

Each turn the model receives its standing instructions (`Prompts.system`), then one context message built by `ContextBuilder`: the date, the brief for this kind of dialog, all memory notes, a digest of results, and the titles of recent dialogs.

## Reminders

Buoy talks to Apple Reminders through EventKit (`Sources/Buoy/EventKitReminders.swift`) and keeps everything in a list of its own named Buoy. Each reminder carries a `buoy://today?r=<id>` link in its notes; the link is how Buoy finds the reminder again and it opens the app when clicked. The rules for when the daily reminder is created, left alone or moved are in `ReminderPlanner` (`Sources/BuoyCore/Reminders.swift`): an overdue reminder on a day without practice is left overdue, and practising moves it to tomorrow. Reminders are created by the app only. The model has no tool for them, which keeps its reach at dialogs, results and its own notes.

macOS asks for access to Reminders the first time the switch in Settings is turned on. The permission belongs to the signed app bundle, so a bare `.build` binary shows the switch disabled.

## Languages

English text is the key: `tr("Save")` returns the Ukrainian from `Sources/BuoyCore/Ukrainian.swift` when Ukrainian is on. What is stored on disk stays in English (tags, distortion names, score bands, dialog titles taken from the dialog kind) and is translated when shown, so switching language does not split the history. Everything built for the model (`ContextBuilder`, tool output) is forced to English labels and adds a note naming the interface language and the on-screen names of exercises and distortions, so the companion writes in Ukrainian and uses the names you see.

Three tests keep this honest: every key from the data and from `tr("…")` literals has a Ukrainian text and no table entry is unused, placeholders match, and no SwiftUI literal bypasses `tr`.

Dialog text goes to the model address when you talk. If that address is a router that logs request bodies, the transcripts are in its logs too.

## Build and run

Requires macOS 15 or later and a Swift 6 toolchain. No package dependencies.

```sh
swift test                      # unit tests (Swift Testing)
./Scripts/bundle.sh             # release build -> Buoy.app (ad-hoc signed)
./Scripts/install.sh            # the same, signed with this Mac's Apple Development identity, into /Applications
```

Pushing to `main` runs `.forgejo/workflows/ci.yml` on the Mac runner: tests, the offline self-test, then `Scripts/install.sh`, which replaces `/Applications/Buoy.app` (and restarts it if it was open). Other branches stop after the tests. Settings shows the installed build number and commit.

Checks that go beyond unit tests:

```sh
.build/debug/Buoy --shots /tmp/buoy-shots     # render every screen to PNG from demo data, light and dark
.build/debug/Buoy --shots /tmp/buoy-uk --lang uk
.build/debug/Buoy --selftest                  # drive the app model against the real model endpoint
.build/debug/Buoy --selftest --offline        # the same steps with canned replies
open -W -a Buoy --args --selftest-reminders --out /tmp/reminders.txt   # EventKit against the real Reminders store, in a list it deletes
BUOY_HOME=/tmp/buoy-scratch .build/debug/buoy-cli seed
BUOY_HOME=/tmp/buoy-scratch .build/debug/buoy-cli talk free "a first message"
```

`--shots` and `--selftest` use a throwaway data directory and never touch the real one.

## Layout

- `Sources/BuoyCore`: models, disk store, form catalog and scoring, distortions and quiz bank, plan/streak/insight calculations, prompts, context builder, tools, Responses client, dialog engine. No UI imports.
- `Sources/Buoy`: the SwiftUI app.
- `Sources/buoy-cli`: headless driver for live checks.
- `Tests/BuoyCoreTests`: scoring bands, store invariants, plan and streak logic, the tool loop against a scripted transport, reminder planning, translation completeness.
- `packaging`: `Info.plist` and the per-language bundle strings.

## Sources and licences of the instruments

PHQ-9 and GAD-7 (Spitzer, Kroenke, Williams and colleagues) are free to reproduce without permission. WHO-5 is free to use. The Ukrainian PHQ-9 and GAD-7 use the wording of the official Ukrainian versions; the Ukrainian WHO-5 uses the official item wording, with the answer for 4 given as «Більшість часу» because the published sheet labels both 4 and 3 as "more than half of the time". The Burns Depression Checklist from "Feeling Good" is copyrighted and is deliberately not included; the descriptions of the distortions and the quiz items here are original wording.
