# Translation review notes

All 19 translations were made with AI and pass automatic checks (keys, format specifiers, plural
categories, App Store limits). Before release a native speaker should read at least the App Store
page and the main screens. Points the translators flagged:

## All languages
- Fragment strings joined with other text in code: "%lld minutes on " + weekday (VoiceOver label in Your week),
  "Let's do" and "How about just 5 minutes of" (labels above a task name). Check they read well with a real task.
- Apple renamed "Apple ID" to "Apple Account" in recent iOS; the trial reminder path may need the new term.
- The description says the app never shows "overdue"; that word appears only as a negation there.

## Per language
- de: informal "du"; "Buddy" kept; keywords include "ads" (older ADHD term).
- fr: "tu"; non-breaking spaces before ? ! : ; ; App Store copy uses generic masculine ("Bloqué ?").
- es: Spain Spanish (Añadir, nevera); needs a pass if Latin America is a target.
- it: UI gender-neutral; "adhd" in the name, "ddai" in keywords.
- pt-BR: "parceiro" for buddy; "Travou?" avoids gender.
- nl/sv/da/nb: "Streaks" kept as loanword. nl Undo = "Herstel" (Apple's term) next to "Herstel aankopen".
- fi: brand names take case endings (Gumptioniin, iCloudiin); "Sopivasti" for medium energy is the weakest word.
- pl/cs/ru/uk: past-tense lines reworded to avoid gender. uk system terms (Параметри, Замкнений екран) to check on a device.
- tr: buddy "arkadaş" is also "friend" in "Tell a friend"; Siri phrases use "${applicationName} uygulamasına".
- cs: Siri phrases use "v ${applicationName}" to avoid declining the name.
- ja: polite-casual; "おまかせ" for Pick for me.
- ko: 해요체; "'%@'을(를)" particle in Moved/Removed messages could be rephrased.
- zh-Hant: Taiwan vocabulary (鎖定畫面, 動態島, 設定), not a character conversion of zh-Hans.
