# Taking Listening out

Read along has three versions. Follow along and My pace use nothing special and can always stay. Listening
needs iOS screen sharing and speech-to-text, and Apple may turn it down (App Review Guideline
5.2.2). To ship without it, remove it; don't only hide it.

1. Delete `ios/Aurora/Reader/ReadAlong/Listening/` and `ios/Aurora/Debug/RehearsalEar.swift`.
2. `ios/Aurora/Info.plist`: remove `NSSpeechRecognitionUsageDescription`, and `screen-capture`
   from `UIBackgroundModes` (keep `audio`, the audiobook player needs it). Edit it by hand: `plutil`
   reorders the file and drops its comments.
3. `ios/Aurora/Reader/ReaderModel.swift`: `ReadAlong(canListen: false)`, `makeEar: { nil }`, and
   delete `checkListening()` with its two calls, and `textAhead()`.
4. `ios/Aurora/Reader/ReadAlong/ReadAlongViews.swift`: delete the `navigationDestination` with
   `SharingExplainer`, the `.task` that checks the switch, and `explainsSharing` with its two
   checks: the `if` at the top of `begin()` goes, and the last line of `version` is just `listen()`.
   `ListeningOn.swift` beside it only ever acts for Listening and can stay.
5. `ios/Aurora/Debug/ShowcaseDriver.swift`: delete `readalong-listen` and `readalong-explain`.
6. Take Listening out of the entry in `src/domain/whats-new.ts`, the read-along paragraph in
   `src/app/privacy/page.tsx`, and the App Store answers and notes for the reviewer.

With `canListen` false the panel offers Follow along and My pace, and starts in Follow along. The rest
of Listening's code (matching heard words to the book) is plain text work with no permission,
and its tests keep passing.

## Switching it off without a new version

Set `listening` to false in `APP_FEATURES` (`src/domain/app-update.ts`) and merge. The website then says
so in `api/v1/app-version`, which hides Listening and ends one that's
running, the next time the phone asks (a book opens, its panel opens, the app comes back) and is
online. The code and both permissions stay in the app, so this is no substitute for the steps
above if Apple asks for it to be removed.
