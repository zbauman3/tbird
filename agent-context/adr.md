# Architecture Decision Records

Completed work and settled decisions, moved here from [backlog.md](backlog.md). Newest first. If a decision changes, add a new record and mark the old one as superseded.

<!-- Template:

## ADR-0001: Title

- **Date:** YYYY-MM-DD
- **Status:** Accepted | Superseded by ADR-XXXX

**Context:** Why this came up.

**Decision:** What was decided or completed.

**Consequences:** What follows from it, including trade-offs.

-->

## ADR-0056: AI apps can read the help articles

- **Date:** 2026-12-29
- **Status:** Accepted

**Context:** Someone who uses an AI app with tbird also asks it how tbird works. It had nothing to look that up in, so it could only guess.

**Decision:** Two more tools of the MCP server (ADR-0029): `list_help_articles` gives the ID, title, and first paragraph of each article, and `read_help_article` gives one as Markdown. The instructions of the server tell the model to look there before it answers. `HelpTools` in `HelpCenter` has both, and uses `HelpArticle.all`, so a new article is there without any other change.

**Without the app:** The helper process answers these calls itself. The articles are part of the program and hold nothing private. So they work while tbird is closed, and while AI apps may not use documents.

**Consequences:** The first paragraph of an article should say what it is about, because a model chooses by it.

## ADR-0055: Spoken words look as it was set when they were said

- **Date:** 2026-12-29
- **Status:** Accepted

**Context:** A phrase is final up to 2 seconds after it was said, and took the look that was set by then. Someone who turned on bold while talking, such as with shortcut mode, got bold words that they had said before.

**Decision:** A change to the look of typed text counts from the next word on. A word that someone is in the middle of keeps the look from before. This is the same for any way to change it, and for several changes in one phrase. A phrase is still one step to undo.

- **When words were said:** `SpokenWords` has a time for each word. `Recognizer` gets it from macOS, and `RecentSound` knows when that sound was heard.
- **Which look:** `TypingLooks` in `VoiceCommands` remembers the looks from before each change, and `Dictation` says where in the phrase each one begins. The text on screen and a file that is saved meanwhile show the same.
- **Unfinished words:** macOS has no times for them, so they are estimated from when they arrived: a word arrives about half a second after it began, and later after a long word or a pause. With six sentences read by computer voices, the word that someone was in the middle of looked different from what the rule says in about 1 of 12 cases, and the next word in about 1 of 7. Sources without any times, such as Simulate Speech, count the words on screen instead.
- **Final words:** They keep the times that they had on screen (`Arrivals.keepTimes`), although macOS knows the real ones by then. The project owner prefers a look that is now and then one word off to one that changes when the phrase is final.

**Alternative:** Writing the unfinished words as soon as the look changes. They are half a second behind the voice and can still change, so words would be wrong or missing.

**Consequences:** Once the cursor moves, late words look like the text there, as before.

## ADR-0054: Shortcut mode runs actions with single keys

- **Date:** 2026-12-29
- **Status:** Accepted

**Context:** Pressing one key is much easier than typing or than holding several keys. People want to choose keys for what they do often, and need a mode in which those keys do not type.

**Decision:** In shortcut mode, a key does what the user mapped it to, or nothing if it would only write something. Return, Tab, Delete, the arrows, and the usual shortcuts still work, unless they are mapped. Mapped keys only count in this mode, so mapping Command-S never takes saving away for good. The mode is separate from voice and its two modes, counts for all windows, and is off whenever tbird starts, so that nobody finds a keyboard that seems broken. The button is beside the voice mode switch, and Edit > Shortcut Mode (Option-Command-K) does the same. Settings > Shortcuts has the list.

- **Keys:** `KeyMapping` holds the mappings, the mode, and the settings page, and says what a key press means. It knows actions only by ID and name. Keys are remembered by what they type without modifier keys, so they follow the keyboard layout.
- **Before the text:** `EditorViewController.interceptKey` offers each key press before the text view, the input methods, and the menu bar get it. This only happens while the text has the keyboard. The box for the font, sheets, and Settings always type.
- **Actions:** `EditorAction.all` is made from the lists that the menus use, so there is no second list of commands. An ID is the names of the menus and the item. `SavedActions.txt` in the tests has every ID, and a test fails when one is gone, because people saved it. `App/Sources/Shortcuts.swift` adds the actions for voice, and connects everything.

**Speed:** Measured with `benchmark only=keys`, in a document of 60,000 words. Typing takes about 3 ms per letter, with or without this. Finding what a key does takes 0.005 ms among 101 mappings, so it needs no index. An ignored key takes 0.01 ms, and a mapped one as long as its menu item.

**Consequences:** A new item in a menu of editor commands can be mapped right away. Dictation still writes in this mode, because nobody presses a key for it.

## ADR-0053: A Settings window

- **Date:** 2026-12-29
- **Status:** Accepted

**Context:** tbird had no Settings. The voice model could only be chosen in Help > Developer Tools, where nobody looks for it.

**Decision:** tbird > Settings… (Command-comma) opens the usual window of Mac apps: a button for each page at the top, and changes that count right away. The `SettingsWindow` module makes it from a list of SwiftUI pages, and knows nothing about them. `App/Sources/AppSettings.swift` lists the pages. The first one, Voice, has the voice model, which is no longer in Developer Tools.

**Consequences:** A new setting is a page or a row in `AppSettings.swift`. Appearance and button size stay in the View menu.

## ADR-0052: Laya 6 understands voice commands

- **Date:** 2026-12-29
- **Status:** Accepted

**Context:** Laya 4.1 took descriptions for commands: "select small table" deleted the table, before plain code caught it. It did not know "copy without styles" in other words (ADR-0043), and still read about formatting instead of styles. Laya 5.1 understood more, but did the wrong thing without asking more often (ADR-0037).

**Decision:** The app uses Laya 6. It learned from twice as many phrases, and from wordings it never learned, it knows how sure it may be. On 368 loose wordings it gets 90% right instead of 84%, with fewer needless questions, 15 instead of 32. It does the wrong thing without asking 10 times instead of 11. [explorations.md](explorations.md) has the details. No command is `isUntrained` anymore.

**Consequences:** The code also works with Laya 4.1, but "copy without styles" in other words needs Laya 6. Its size and speed are the same.

## ADR-0051: Plain code finds numbers and limits in voice commands

- **Date:** 2026-12-29
- **Status:** Accepted

**Context:** The model picks the command and the kind of text, but not numbers. Numbers it did not mention were dropped or misread, and tbird did something else without asking: "delete the third word" deleted the current one, "delete the 3rd word" the next three, "the last couple of words" only one, and "the last word of the next paragraph" one in the current paragraph.

**Decision:** `PhraseNumbers` finds every number and what it counts, for every model: amounts ("3", "a couple of", "two hundred"), places ("third", "3rd", "paragraph 3", "second to last"), and the place of what is around the text ("of the next paragraph"). The editor can select a numbered unit (`UnitChoice.number`). Whatever is left over, such as "the second row", "a few words", or "every paragraph", is refused with a reason.

The same idea covers other phrases where a wrong guess does harm. "The rest of the sentence" and "from here to the end" go from the cursor to one side (`Target.rest`). Before, all of the sentence was deleted. "Don’t delete that", "how do I delete a row", and "everything except the last word" are refused (`Commands/Missing.swift`), and so is a phrase that names several places.

**Consequences:** No new training is needed, and phrases with these words are quicker, because they count as listed wordings. Rows, headings, and list items cannot be numbered yet.

## ADR-0050: Zoom from the format bar

- **Date:** 2026-12-28
- **Status:** Accepted

**Context:** Zoom was only in the View menu, by shortcut, and by pinching. Users asked for something visible.

**Decision:** The last group of the format bar has a minus button, a field with the percentage, and a plus button (`StepField`). The buttons go to the next 10 percent, and repeat while they are held down. Return uses what was typed, with or without "%". The limits are those of the View menu, 50% and 400%, and anything beyond becomes the nearest one. The View menu keeps its own, larger steps.

All ways to zoom set `EditorViewController.zoom`, which remembers it. New windows, and tbird after it was closed, start at the zoom that was used last. Windows that are open keep their own.

**Consequences:** The bar is wider, so new windows are, too (`FormatBarController.usualWidth`).

## ADR-0049: Write only the punctuation that is said

- **Date:** 2026-12-28
- **Status:** Accepted. Replaces what ADR-0021 and ADR-0022 say about punctuation that the recognizer adds

**Context:** Apple's recognizer guessed punctuation from pauses. That is hard to get right, above all for people who pause in the middle of a sentence, and all of it can be said by name. It also clashed with what was said, as in "I went home., and then". A lot of code cleaned up after it.

**Decision:** Dictation still uses `DictationTranscriber`, but without its `.punctuation` option. A transcriber must not deliver punctuation that nobody said, so everything it does deliver stays. There is no setting to turn it back on.

- `SpeechTranscriber`, Apple's other recognizer, adds punctuation at every pause, and has no option against it
- All code for added punctuation is gone: joining late periods to the last phrase, and choosing between a mark that was added and one that was said
- A recognizer also starts with a capital. In the middle of a sentence, words such as "And" lose it

**Consequences:** Pauses can be as long as they need to be. Periods, commas, and question marks have to be said. A sentence gets its capital only after a mark that ends the one before. Words are recognized as well and as fast as before. Measurements are in [explorations.md](explorations.md).

## ADR-0048: Help is a window with articles, shown by the editor

- **Date:** 2026-12-28
- **Status:** Accepted

**Context:** People need a place to look up how tbird works, first of all what they can say in command mode. The project owner wants a list of articles with the chosen one beside it, drawn like documents if possible.

**Decision:**

- **Help > tbird Help (⌘?)** opens one window. It stays beside the document, and voice keeps working in the document.
- **The editor itself shows the articles.** `EditorSession` can be read-only: then `perform` and `canPerform` refuse everything that could change the document, so menus and the text view follow by themselves. Find, copy, zoom, and dark mode work as in documents.
- **Articles are Markdown files,** because they are easy to write and to compare. Markdown cannot say how wide columns are, so `HelpArticle.all` does.
- **Settings pages link to their article** with the round help button of macOS (`SettingsPane(showHelp:)`).
- **Phrases in the article on voice are tested.** Each one has to be a listed wording, so it works without the language model.

**Consequences:** A new article is a file and one line. Read-only documents can be used elsewhere. Whoever changes a voice command has to change the article, too, and the test only notices phrases that stopped working.

## ADR-0047: Draw windows again while the brightness of the display changes

- **Date:** 2026-12-28
- **Status:** Accepted

**Context:** The active window sometimes turned about 8% gray, from the title bar down, and only the parts that changed after that, such as around the text cursor, were white again. It seemed random, and came after switching windows or using the format bar.

It is a fault of macOS 27.3. Displays with HDR can show some things brighter than white. macOS raises that limit (`NSScreen.maximumExtendedDynamicRangeColorComponentValue`) from 1 to 1.2 when a menu opens or an app such as the Finder comes to the front. About 15 seconds after that is over, it lowers it again within 2 seconds. Meanwhile, it darkens every window that has something in it that fades, and does not draw it again at the end. The text cursor always fades, so every window with one is affected. A test app with an empty `NSTextView`, or with one fading layer and nothing else, turns just as gray.

**Decision:** `ShadingFix` in `EditorUI` listens for changes of the limit. While it changes, and once half a second later, it has macOS draw all of tbird's windows again: it changes a layer over each window that nobody can see, and then takes it away.

These did not help: standard dynamic range or no tone mapping for the layers, another color space for the window, a window that is not opaque, and drawing the views or the shadow again. A text cursor without fading would help, but it would not look like the one in other Mac apps.

**Consequences:** Windows stay white, also in full screen. It costs nothing except in those 2 seconds. New windows are covered without doing anything. If a later version of macOS fixes this, `ShadingFix` can go: remove `ShadingFix.shared.start()`, open and close a menu, click into the text, and wait 20 seconds. Pictures of a single window never show the gray, because macOS draws the window again for them. Use a recording of the screen.

## ADR-0046: Update with Sparkle, from GitHub releases

- **Date:** 2026-12-28
- **Status:** Accepted

**Context:** tbird was handed over by building it. The project owner wants to publish versions on GitHub, and wants tbird to find and install them itself.

**Decision:**

- **Sparkle** finds, checks, and installs updates. Replacing a running app safely is hard, and it is what most Mac apps outside the App Store use. It is in its own module, `SoftwareUpdate`.
- **tbird gets no access to the network.** A separate process of Sparkle downloads. So it stays true that nothing leaves the Mac, and that tbird could not send anything if it tried.
- **`appcast.xml` on `main` says which version is newest,** not GitHub's list of releases, because voice models are releases, too (ADR-0027). It lists only the newest version, and changes last, when everything else is done.
- **Small updates:** 808 of 816 MB are the voice model. Copies of the last three versions only download what changed. When the model itself changed, comparing took 47 minutes for one version (223 instead of 789 MB), so `--no-deltas` can skip it.
- **Only published versions look for updates.** The release command builds in the address. A build for development would otherwise be replaced.
- **Sparkle asks once** whether to look for updates by itself, the second time tbird opens. Until then, only the menu item does.
- **Signed with an Apple Development certificate, and not checked by Apple.** That needs a paid membership, and tbird is for one person now. macOS warns once, at the first installation.

**Consequences:** Releasing is one command (AGENTS.md). The key for updates needs a backup, and the repository has to stay public with its name. The certificate has to be renewed every December. To hand tbird to more people, get a Developer ID certificate, sign with it, and send each version to Apple for notarization. The key for updates stays the same, so installed copies can still update.

## ADR-0045: Links are written in a popover at the text

- **Date:** 2026-12-28
- **Status:** Accepted

**Context:** Links had a dialog over the window, which could not change the text of a link, and no button.

**Decision:** The Link button and ⌘K open a popover at the cursor or the selection, with the text, the URL, Cancel, and Accept. On a link, all of it is selected first, and cancelling puts the cursor back. Headings are in a menu beside the URL. On a link, there is a third button, Remove Link, which keeps the text. Edit > Remove Link does the same. The popover closes when the document or the selection changes, because it is about what was selected. `EditorCommand.writeLink` does the change in one step.

**Consequences:** Voice and AI apps can use `writeLink`, too. Voice still has no wording to add a link.

## ADR-0044: One switch for the voice mode, and a button to pause

- **Date:** 2026-12-28
- **Status:** Accepted. Replaces the segments of ADR-0041

**Context:** Dictation and commands were two buttons next to each other. The project owner wants one button that shows which mode is on and where a press goes. Pausing was only in the Voice menu, the status bar, and voice itself.

**Decision:** The voice controls are one shaded group: microphone, pause, and mode.

- **Mode:** `BarSwitch` looks like a switch of the system. A blue knob lies on the picture of the mode that is on, and the other picture is dimmed. A click anywhere changes the mode, so the target is as big as the whole control. A single picture would leave open whether it shows what is on or what a press does.
- **Pause:** It is marked and orange while voice is paused, however that happened. It only works while the microphone is on.

**Consequences:** `BarSegments` is gone, because nothing else used it. `BarSwitch` is only for two choices. The group is as wide in every state, so nothing beside it moves.

## ADR-0043: The look of text is called "styles"

- **Date:** 2026-12-28
- **Status:** Accepted

**Context:** The copy and paste menu said "With Format" and "Styles Only" next to each other. Elsewhere, the same thing was "Formatting" or "Style".

**Decision:** Wherever people or AI apps read a name for the look of text, it is "styles".

| Where | Names |
|---|---|
| Copy and paste menu of the strip | With Styles, Without Styles, With Destination Styles, Styles Only |
| Edit menu | Copy Without Styles, Paste Without Styles |
| Format menu and strip | Copy Styles, Paste Styles, Clear Styles |
| Undo | Text Styles, Paragraph Styles, Cell Styles |
| Voice | "Copy styles", "paste styles", "clear styles", "paste without styles" |
| Tools for AI apps | `read_styles`, and `clear_styles` in `format_document` |

These stay as they are:

- The Format menu, "Paste and Match Style", and "Paragraph Style" are standard names on the Mac.
- "Format" as a verb, as in `format_document`, and for kinds of files, such as Markdown.
- Voice still understands "style" and "formatting", because people will say them.
- The `meaning` of voice commands. The trained model reads it, so it only changes together with a new model.
- Types in the code, such as `TextFormat`.

**Consequences:** New commands use "styles". AI apps that had permission to use `read_formatting` may ask again for `read_styles`.

## ADR-0042: The title stays visible in full screen

- **Date:** 2026-12-28
- **Status:** Accepted. Changes ADR-0040, which left out the toolbar

**Context:** In full screen, the system hides the title bar until the pointer is at the top of the screen. The project owner wants to see the document title and the window buttons all the time.

**Decision:** Every document window has an empty toolbar, which `FormatBarController.add(to:)` puts there. The system keeps toolbars visible in full screen, and the title is part of them. The toolbar is there outside of full screen, too, so that nothing has to change when a window goes in or out, or opens as a tab.

The window buttons still hide. The system makes them invisible in full screen, and there is no setting for it in a window. Making them visible anyway did nothing, and copies of them covered the title.

**Consequences:** The title bar is 8 points higher than without a toolbar.

## ADR-0041: The buttons of the strip come in five sizes

- **Date:** 2026-12-28
- **Status:** Accepted

**Context:** The controls of the strip had one fixed size. Some people need bigger ones.

**Decision:** View > Button Size offers Small (24 points high, as before and still the standard), Medium (28), Large (32), Extra Large (38), and Huge (44). It applies to every open window at once and is remembered.

- The module `BarControls` holds the controls and their look. Everything in it follows one value, `barScale`, which `FormatBarController` sets for the whole strip. `VoiceUI` uses the same controls, so the voice buttons grow, too.
- `FormatBarSize` has the sizes, and `FormatBarSizeSetting` keeps the choice.
- The system's pop-up button and segmented control only come in a few fixed heights, so `BarPicker` and `BarSegments` are our own. To VoiceOver, the segments are still the system's.

**Consequences:** Bigger buttons need more rows, and the strip may be as high as it needs. A window always keeps at least 120 points of text below it, and grows if it has to. New controls in the strip have to come from `BarControls` or ask `barScale` for every length, and tests check that all sizes fit into the narrowest window.

## ADR-0040: One SwiftUI strip for all controls of the window

- **Date:** 2026-12-28
- **Status:** Accepted. Replaces the toolbar of ADR-0036

**Context:** The controls were in two bars, a system toolbar and a second row below it, both in AppKit. The project owner wants to redesign them freely, but keep the title bar as it is.

**Decision:** The window keeps the system's title bar, with its buttons, title, and dragging, and has no toolbar with controls. All controls are in one SwiftUI strip below it, a title bar accessory. Its parts:

- `FormatBar.swift`: which controls there are, and how they are grouped, as data (`BarControl.groups`). The model and the tests use the same list. `BarControls`: how they look.
- `FormatBarModel`: what they show and do, without knowing how they look.
- `CommandMenus`: what the menus hold, as data (`CommandList`). The menu bar and the strip are both made from it.
- `FormatBarController`: puts the strip into a window. The app passes in the voice controls, which the editor does not know.

SwiftUI has no combo box, so the font and size boxes are a text field with a menu button (`ChoiceField`). Return uses what was typed, and the start of a font name is enough. Escape or clicking elsewhere brings the old value back.

**Consequences:** Everything the system toolbar did has to be done here. In narrow windows, the strip goes on in another row instead of hiding controls in a menu. In full screen it stays visible. Its menus no longer show keyboard shortcuts, but the menu bar does. SwiftUI keeps updating the items of closed menus, which made typing slow, so items only look at the document when a menu opens, and only if something happened since. SwiftUI also ignores accessibility labels on the items of menus, so `CommandList.addSpokenNames` adds them when a menu opens.

## ADR-0039: The text is laid out from start to end

- **Date:** 2026-12-26
- **Status:** Accepted

**Context:** The text system can skip ahead and lay out only what is on screen ("non-contiguous layout"). tbird used that so that long documents open quickly. But then the height of a document is a guess, up to 20% off, and scrolling stopped at a bottom that was not there. Worse, some characters take more shapes than expected, such as the "ﬁ" in text from PDFs and many Indic letters. Random changes to documents with those and emoji made the system crash while drawing, or never finish.

**Decision:** Lay the text out from start to end, all of it before a window shows up. When something above changes, `EditorTextView+Reading.swift` keeps the first line on screen where it is.

**Consequences:** A document of 60,000 words opens in 0.4 seconds instead of 0.2, and formatting all of it takes 0.13 seconds instead of 0.05. Typing is faster than before. Making a narrow window narrower lays out everything above again, which can stutter near the end of such a document. If that matters some day, change how much is laid out at once, not this.

## ADR-0038: A spoken phrase is done completely or not at all

- **Date:** 2026-12-26
- **Status:** Accepted

**Context:** One phrase can hold several commands. When a later one did not apply, as in "make the next word bold and go to the word banana", tbird said that it did nothing, but the word was already bold.

**Decision:** When a part of a phrase does not apply, everything the phrase did before it is taken back. `EditorSession.performAsOneStep` does that for any commands: if they throw an error, the document and the selection go back to how they were. Phrases with "undo" or "redo" are left out, because they are about the steps themselves.

**Consequences:** "Refused" always means that the document is the same as before, and the user can say the whole phrase again. Something that was copied stays on the clipboard.

## ADR-0037: Voice and AI apps can only do what the window can

- **Date:** 2026-12-26
- **Status:** Accepted

**Context:** ADR-0034 took controls out of the window, but voice and AI apps could still use what was behind them.

**Decision:** What people cannot do in the window, voice and AI apps cannot do either. The commands for size steps, weight, letter spacing, and small caps are gone from `EditorCore`. `format_document` no longer takes them, and takes only the values that menus list for highlights, bullets, borders, cell colors, and cell padding. Text can still have any color, because the window has a color panel for it.

A voice model only picks from what exists, so it takes a request for something else for the closest command: "3 points bigger" became size 3, and "loose letter spacing" changed the line spacing. Plain code catches such requests (`Commands/Missing.swift`), whatever the model answers, and tells the user what to say instead.

**Consequences:** Laya 4.1 stays. A model trained without these commands (Laya 5.1) read more test phrases right, 473 instead of 454 of 531, but did the wrong thing without asking more often, 23 times instead of 19. Ways to ask for what is gone are in the training phrases as "not a command", for the next model. `read_formatting` leaves out what `format_document` cannot set. When a control is added or removed, voice and the AI tools have to follow.

## ADR-0036: The toolbar is always the same

- **Date:** 2026-12-26
- **Status:** Replaced by ADR-0040. There is no toolbar anymore, but the controls are still always the same

**Context:** Like in many Mac apps, the toolbar could be hidden and customized. The project owner does not want that.

**Decision:** Remove Show Toolbar and Customize Toolbar… from the View menu, and turn off customizing, display modes, and saved configurations.

**Consequences:** Everyone sees the same controls, and new ones show up for everyone. A toolbar that was hidden or changed before is back to normal. The format bar no longer has to follow the toolbar.

## ADR-0035: No note after an AI app changes a document

- **Date:** 2026-12-26
- **Status:** Accepted. Changes ADR-0029

**Context:** A note above the text told the user about each change by an AI app, and offered to show and undo it. The project owner does not want it.

**Decision:** Remove the note, and the call in `DocumentLibrary` that was only there for it.

**Consequences:** Changes appear without a message, also for VoiceOver. Edit > Undo still takes each one back in one step.

## ADR-0034: Fewer controls for text

- **Date:** 2026-12-26
- **Status:** Accepted

**Context:** The project owner wants a simpler window. Some controls did the same as others, and some were for features that are not wanted.

**Decision:** Remove the Font panel, Bigger and Smaller, Weight, Letter Spacing, and Small Caps from the Format menu and the format bar. The font and size boxes and Bold do the job.

**Consequences:** `TextFormat` still has these values, so existing documents, imports, and pasted text keep their look, and Clear Formatting takes it away. Voice and the tools for AI apps followed in ADR-0037.

## ADR-0033: Remove the outline beside the document

- **Date:** 2026-12-26
- **Status:** Accepted

**Context:** Document windows had a sidebar that listed the headings. The project owner does not want it.

**Decision:** Remove the sidebar, its toolbar button, and its menu item. Heading styles stay, and so do links to headings and moving between headings by voice and VoiceOver, which use `RichDocument.outline`.

**Consequences:** A window holds only the document and its bars. `DocumentViewController` is still a split view controller with a single item, because the system's bars above and below the text need one.

## ADR-0032: Use a squawking beak as the app icon

- **Date:** 2026-12-26
- **Status:** Accepted

**Context:** tbird had no icon. The name was picked because it sounds like "transcription" and "talk", so the icon should be about being loud, not about a microphone.

**Decision:** The icon is a bird's open beak, seen from the front and close up, on a deep blue-purple (`#5B22D6`). Cream wedges shoot out of it, inspired by the honk in Untitled Goose Game. They are straight and get wider toward the outside, because thin or curved ones look like hair. Eyes, sound waves, and a distortion effect were tried and dropped.

`App/AppIcon.icon` is an Icon Composer file with one SVG for each part, in three groups: upper beak, lower beak, and marks. The shapes are flat, and macOS adds the light on the edges and the shadows. Dark mode has a darker background (`#2A1068`). The clear and tinted looks have their own grays, so that the beak is the brightest part and not the marks.

Documents only set a label (`UTTypeIconText`). macOS then draws a page with the app icon and "TBIRD", as it does for Pages.

**Consequences:** Xcode makes all sizes and the dark, clear, and tinted looks from this one file. The one separate image is `tools/claude-extension/icon.png`, for the README and the Claude Desktop extension. `tools/export-logo.sh` makes it again after a change.

**Development (2026-12-29):** Builds that are not published have the same icon with a hammer across it, because the project owner uses both and has to tell them apart in the Dock. `tools/make-development-icon.py` makes it from the real one. `App/App.xcconfig` uses it for every build, and only `tools/release/release.sh` asks for the normal one, and checks that it got it.

## ADR-0031: Give the voice model a function for each input length

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** Every question was padded to 384 tokens, because switching the length of one flexible network took about a second. Most questions need less than 128 tokens, and a command asks 4 or 5 of them.

**Decision:** The Core ML file has one function each for 128 and 384 tokens, and `LayaModel` picks the shortest one that fits. `LayaModel` also remembers its last 2,000 answers while the app runs. Laya 4.1 is Laya 4 converted this way, without new training. Its model format is 2, and the app still reads format 1.

**Consequences:** A new phrase takes about 0.18 seconds instead of 0.33, with the same answers for all 268 loose test phrases. The file is not larger, but the model takes 1.6 GB of memory instead of 0.8 while it is loaded, because each length has its own copy of the weights. A third length of 256 tokens was no faster. For a Mac with little memory, taking 128 out of `lengths` in the model's `settings.json` brings back the old size and speed.

## ADR-0030: Only redo what changed, and measure it

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** Most work was done again for the whole document after every keystroke, command, and mouse movement. That is not noticeable in a letter, but in a long document it is. People also ran Debug builds, where typing was ten times slower.

**Decision:** A `RichDocument` stays a plain value, and anything worked out from it is either remembered with that version or limited to what changed:

- Each version keeps the places of its paragraphs once they are asked for. Use `paragraph(at:)` and `firstParagraph` for one paragraph, not all of them.
- `DrawnDocument` compares versions, and the text view only draws blocks that differ. The renderer keeps fonts and styles.
- Undo steps only keep the blocks that differ from the next version.
- `EditorSession.moment` tells whether anything happened, so that toolbars do not have to look.
- Converting documents for AI apps happens in the background. If someone writes in the meantime, the edit starts again with the new text.

The `Benchmark` program measures all of it, and the documented build is a Release build.

**Consequences:** The time for a keystroke hardly depends on the length of the document. Undo steps have to be undone in order, which random tests check. New features should be added to the benchmark if they run often or go through the whole document.

## ADR-0029: Let AI apps use open documents through a local MCP server

- **Date:** 2026-12-24
- **Status:** Accepted, but ADR-0035 removed the note above the text

**Context:** Claude and other AI apps on the Mac should be able to read and change documents. Claude Desktop starts local servers itself and talks to them over standard input. A server started that way does not have the open documents.

**Decision:** The app's own program doubles as the server when it is started with `--assistant-tools`. That helper speaks MCP, and passes each call to the running app through a socket in the app's container. Tools list, read, edit, rewrite, format, and create documents, and read the selection. Documents are exchanged as Markdown. What Markdown cannot show has its own pair of tools, `read_formatting` and `format_document`, which use the same names and values, so a look can be read in one place and given to another. `FormatMerge` compares the Markdown before and after an edit, so fonts, colors, and spacing stay where the text stays. It is off until the user turns it on in tbird > AI Access. After each change, a note above the text offers to show it and to undo it.

For Claude Desktop, every build packs `tools/claude-extension` into the app as `tbird.mcpb`. Opening that file installs it. It only holds a script that asks macOS where tbird is.

**Consequences:** There is no network port and no password, and other apps cannot reach the socket. Only documents that are open can be used. Edits run as `EditorCore` commands, appear at once, and are one step to undo each. Text that an AI app reads leaves the Mac. New paragraphs come in with the plain look of their style. The extension keeps working when tbird moves, but the command for Claude Code contains the path, so it has to be copied again. The note offers to undo only while the change is the last one, because undoing would otherwise take back what the user wrote. The server supports the MCP revision of 2026-07-28 and the older ones that start with `initialize`.

## ADR-0028: Keep a debug log on the Mac, and export it by hand

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** We need to know what goes wrong with voice when nobody who works on tbird is watching.

**Decision:** The last 500 commands, 500 problems, and 500 app events are kept in one JSON file in the app's container. A problem is a command that was not understood, did not apply, was answered with "no", or hit an error. It keeps the failures after it and the next command that worked in the same document. Help > Export Debug Log… saves everything as one file, and Help > Developer Tools > Debug Log shows it live. `VoiceSession` reports, `VoiceRecorder` translates, and `DiagnosticLog` stores.

**Consequences:** Nothing is sent anywhere. Recordings and dictated text are never kept, so misheard dictation cannot be found this way. Commands can contain private words, as in "find Karen", so an export must not go into the public repository. The log does not guess whether the next command that worked was about the same thing. macOS crash reports are not included, because a sandboxed app cannot read them.

## ADR-0027: Keep trained voice models in GitHub releases

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** A trained model has about 800 MB, and existed only on the Mac that trained it. It belongs on GitHub, but not in git.

**Decision:** Each model is a file in its own GitHub release, such as `voice-model-laya-3`. `tools/voice-model/release.txt` names the one that belongs to the source, with its checksum. `publish.sh` uploads a model, and `fetch.sh` gets it.

**Consequences:** A release file may have up to 2 GiB, without a limit on downloads. Git LFS would have used up its free 10 GiB of storage after about 13 models. The repository is public, so the models are, too: never publish one that was trained on private phrases. A fresh clone needs one more command before the first build.

## ADR-0026: Number versions by hand, and record the commit in every build

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** We need to know exactly which copy of tbird someone uses, starting with 0.1.0.

**Decision:** `App/Version.xcconfig` sets the version, and we raise it by hand. A build step, `tools/record-build.sh`, writes the commit into the app. The standard About window shows both, and the voice model in use.

**Consequences:** Two builds with the same version can still be told apart. The build step reads the whole repository, so the app target turns off Xcode's sandbox for build scripts. The app itself stays sandboxed.

## ADR-0025: One phrase is one step to undo, and stopping stops everything

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** A review of the code found that "make it bold and italicize it" took two "undo"s, although dictated phrases took one. It also found that a command could still run after the user had stopped or paused voice, because the model was still reading it.

**Decision:** Everything one phrase does is one undo step, in both modes. `EditorSession.performAsOneStep` does this, and it makes no step if nothing changed. Stopping, pausing, or changing the mode also drops a command that is still being understood.

**Consequences:** "Undo" takes back the last thing said, which is easy to predict. "Undo" and "redo" cannot run inside such a step, so a phrase that uses them runs without one.

## ADR-0024: Voice pauses, and only a button turns the microphone off

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** "Stop listening" turned the microphone off. Then voice could not turn it back on, which needs hands.

**Decision:** "Pause listening" and "stop listening" pause. While paused, plain code takes only "resume listening" and a few phrases like it, and drops everything else before it is shown, kept, or logged. The microphone stays on without a time limit. Only the button and the menu turn it off.

**Consequences:** The orange microphone of macOS stays in the menu bar while paused, so the status bar and the button say clearly that voice is paused. Recognizing speech goes on, which uses some energy.

## ADR-0023: Call the modes dictation mode and command mode

- **Date:** 2026-12-24
- **Status:** Accepted. Replaces the names in ADR-0005, and "writing mode" in later records

**Context:** "Write mode" sometimes aligned text to the right. Recognizers hear "write" as "right" or "ride", and the model then picked the closest command. "Speech mode" often became "sleep mode". "Dictation mode" was right for all six test voices, and macOS uses the word, too.

**Decision:** The names are "dictation mode" and "command mode", in the app and in the code. All other ways to say them still work, including misheard ones, but are not suggested. Plain code also catches other short phrases that end in "mode", and "right" by itself, so that the model never guesses at them.

**Consequences:** No command can be called "… mode", or just "right". The model did not have to be trained again.

## ADR-0022: Use the dictation recognizer for writing, too

- **Date:** 2026-12-24
- **Status:** Accepted. Replaces the choice of recognizer for writing in ADR-0020

**Context:** With `SpeechTranscriber`, words appeared in bursts of about a second. A mark that was said by itself, such as "comma", often got lost, and "start commands" was often buried in a longer sentence.

**Decision:** Writing uses `DictationTranscriber` as well, with its own settings.

- The recognizer decides when text is final, about 2 seconds after the last word. Ending it sooner loses words that are spoken at that moment
- Until then the words are gray. They are written if listening stops or the mode is switched
- Text is cut into phrases at pauses of 0.7 seconds, and each phrase is one undo step
- Only a few phrases for tbird itself, such as "start commands" and "scratch that", are ended early. They count only with a pause on both sides

**Consequences:** Words appear about 0.3 seconds after they are said, and switching modes takes about 1 second. The recognizer writes punctuation, quotes, and capitals that were asked for. It misses more sentence ends, so people have to say "period" more often. Improving that is in [features.md](features.md).

## ADR-0021: Find spoken punctuation with plain code, in one place for both modes

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** Punctuation, line breaks, and spaces have to be possible by voice, while writing and in command mode. The two recognizers return them differently: as names with extra punctuation, or as characters.

**Decision:** A generic module, `SpokenText`, has a list of marks and turns a phrase into words and marks. Writing mode looks for marks anywhere. Command mode takes a phrase as marks only if there is nothing else in it. No model is involved. Both write through the same editor commands as the keyboard. "New line" is one Return, and "new paragraph" is two. A name right after a word such as "a" or "the", or right before "of", stays a word.

**Consequences:** Marks work at once and always in the same way, and a new one is a single entry. The rules for ordinary words are simple on purpose, so some sentences will get a mark where a word was meant. There is no way yet to force the word.

## ADR-0020: Use the speech recognizers of macOS, a different one for each voice mode

- **Date:** 2026-12-24
- **Status:** Accepted

**Context:** tbird needs a first version of speech to text. Writing and commands are different kinds of speech: long sentences with punctuation, or a few words that have to work right away.

**Decision:** Use Apple's recognizers, which run on the Mac. Writing uses `SpeechTranscriber`. Commands use `DictationTranscriber` with a list of words to expect, and a command ends after 0.7 seconds without new words. Both are kept ready, and sound that follows a phrase like "start commands" is played again to the other recognizer, so that nothing is lost. All of this is in the `AppleSpeech` module, behind the `Transcriber` protocol. The `Speech` module is now called `SpeechInput`, because its old name hid Apple's framework.

**Consequences:** No model of our own to train or ship, and speech stays on the Mac. macOS may need to download its files for a language first. We cannot fix the recognizers, only give them hints and clean up after them. Measurements are in [explorations.md](explorations.md).

## ADR-0019: Run Laya inside the app with Core ML

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Command mode needs a language model, and the model will be retrained, updated, and maybe replaced.

**Decision:** Laya runs inside the app through Core ML, in the `LayaModel` module. There is no server or helper process. A trained model is a folder with the network, the tokenizer, and its settings, which the build copies into the app. `App/Sources/VoiceModels.swift` is the only place in the app that knows which models exist. `tools/voice-model` makes the models: the training phrases and questions come from the command tree and do not depend on any model, and only its `laya` folder is about Laya.

**Consequences:** Nothing extra to install, start, or crash, and the app stays sandboxed. The model adds about 800 MB to the app and is too large for git, so a fresh clone has only the keyword model until someone trains one. The model has to be retrained when the command tree changes. Measurements are in [explorations.md](explorations.md).

## ADR-0018: Keep the command tree as data, behind a generic question protocol

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** We will keep tuning what voice understands, and the model that understands it will change. Neither should require rewriting the other.

**Decision:** A small `Decisions` module defines a question with choices and a model that picks one of them, or none, and says how sure it is. It knows nothing about tbird. The command tree in `VoiceCommands` is plain data that produces such questions. A keyword model answers them until Laya runs inside the app. All phrases enter through `SpeechTranscriber`, so typed phrases (Help > Developer Tools > Simulate Speech) take the same path as spoken ones. A file of test phrases records what each one should mean.

**Consequences:** Wordings, commands, and models can change separately, and the test phrases show what a change breaks. The keyword model only knows listed wordings, so natural variations fail until a language model replaces it. How to make changes is in [tuning-voice.md](tuning-voice.md).

## ADR-0017: Let the model pick the action, and let the code decide whether it applies

- **Date:** 2026-12-23
- **Status:** Accepted. Changes how ADR-0007 uses state

**Context:** ADR-0007 planned to offer the model only the options that make sense in the current state. If the action the user asked for were not among them, the model would be forced to pick a wrong one.

**Decision:** The model always gets the same choices and only says what the user asked for, including "none of these". Code then checks whether that applies right now. If it does, voice does what the same key or menu item would do, so "delete" with nothing selected removes a character, and "bold" applies to the text entered next. The one difference is that voice never toggles: "bold" always makes text bold, and "unbold" takes it off, so a repeated or misheard phrase does not undo itself. If it does not apply, nothing changes and the user gets feedback on why. The two voice modes are called **writing mode** and **command mode** (ADR-0005 called them write and edit mode).

**Consequences:** The model stays simple, and does not need to know about the document. Voice needs no rules of its own for what is allowed, because `EditorSession.canPerform` already answers that for every input method. Each refusal needs a helpful message. A wrong choice that happens to apply still runs, so undo and asking when unsure remain important. The commands are in [voice-commands.md](voice-commands.md).

## ADR-0016: Support HTML, isolated like Word and Markdown

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Browsers and apps such as Google Docs only offer their formatted text as HTML, so it arrived in tbird as plain text.

**Decision:** Keep all HTML logic in its own module, `HTMLFormat`, which converts to and from tbird's document model. Use it for importing, exporting, and ordinary copy and paste. The system's `libxml2` parses and repairs pages. When both are on the clipboard, rich text is used before HTML.

**Consequences:** The editor accepts extra clipboard formats without knowing what they are. Importing a file lists what cannot be kept, but pasting drops it without asking, as with rich text, because a message on every paste would get in the way. A website's ordinary text and background colors are not kept, since they could be unreadable in light or dark mode. Style rules are read from the page itself, not from separate files.

## ADR-0015: Use TextKit 1 and the system's text tables

- **Date:** 2026-12-23
- **Status:** Accepted. Replaces the choice of TextKit 2 in ADR-0001

**Context:** tbird needs editable tables. The system's text tables do not work in TextKit 2, so a prototype on the `explore/tables` branch compared the options. See [explorations.md](explorations.md).

**Decision:** Build the text view on TextKit 1 and show tables with `NSTextTable`.

**Consequences:** Every table cell is part of the document's one stretch of text, so selection, find, and spelling work across cells, and voice can too. Apple puts its new work into TextKit 2, so this may need to change one day. Only `EditorUI` may know which one is in use, which keeps that change contained.

## ADR-0014: Build the whole editor before voice, with voice in mind

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Voice needs a complete set of commands to control, and it must be able to reach most of the app.

**Decision:** Finish every stage of the editor build plan in the [backlog](backlog.md) before starting voice. Build each feature as an `EditorCore` command that works without the UI, so voice can use it later.

**Consequences:** A feature that only works through a menu, toolbar, or mouse is not finished. Voice should need little change to the editor when it is added.

## ADR-0013: Save documents in tbird's own JSON format

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Documents need a format that holds everything tbird supports and can change over time. Rich text has no real place for named styles or checklists, Word would break ADR-0009, and Markdown cannot hold fonts, colors, or spacing.

**Decision:** Save each document as one `.tbird` file: JSON with a version number, written directly from the document model.

**Consequences:** No outside format shapes the model. Other apps cannot open the files, so sharing means exporting. Quick Look previews and Spotlight search need small extensions.

## ADR-0012: Use the feature list as the definition of supported features

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** We reviewed what Google Docs can do and chose which features tbird should have.

**Decision:** [google-docs-features.md](google-docs-features.md) defines the features tbird supports. Core features are supported, Later features are not supported for now, and Skip features are not planned. Its voice section is for reference only, and tbird designs its own voice experience.

**Consequences:** There is one place to check whether something is in scope. Changing what tbird supports means updating that list. Import and export use it to decide what counts as unsupported.

## ADR-0011: Support GitHub Flavored Markdown, isolated like Word

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Markdown should work for importing, exporting, pasting, and copying, without shaping the rest of the app.

**Decision:** Support GitHub Flavored Markdown (GFM). Keep all Markdown logic in its own module that converts to and from tbird's document model, as with Word (ADR-0009). When content comes in, list anything tbird does not support, then drop it.

**Consequences:** Nothing else in the app knows about Markdown. GFM cannot represent some tbird formatting, such as fonts and text color, so that formatting is lost when exporting or copying as Markdown. Block quotes, code, horizontal lines, and images are not supported, so they are listed and dropped on import.

## ADR-0010: No collaboration features

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** tbird is for one person writing on their own Mac.

**Decision:** Leave out all collaboration, including shared editing, comments, and suggested edits.

**Consequences:** Documents and the editor stay much simpler. Comments and tracked changes in imported Word files have no equivalent in tbird.

## ADR-0009: Isolate Word support to import and export

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Word files need to be traded with other people, but Word's format is large and should not shape the rest of the app.

**Decision:** Keep all Word (.docx) logic in its own module, used only during import and export. Import converts a Word file into tbird's own document model, and export converts it back. Nothing else in the app knows about Word.

**Consequences:** The editor and file format can be designed without Word in mind, and Word support can be tested and replaced on its own. The import screen lists anything in the file that tbird does not support, so the user knows before editing. That content is not kept, so it will be missing from later exports.

## ADR-0008: Use continuous scrolling only, without pages

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Google Docs offers both a paged and a continuous format. Page layout adds a lot of complexity and is not needed.

**Decision:** tbird shows documents as one continuous scroll. It has no page view, and no features that depend on pages, such as headers, footers, page numbers, columns, and page breaks.

**Consequences:** The editor is much simpler. Printing and PDF export still need to split text into pages, but only at that moment.

## ADR-0007: Make edit mode modal, with commands built from small steps

- **Date:** 2026-12-23
- **Status:** Accepted. ADR-0017 changes how the state is used: the model sees every option, and code checks the state

**Context:** Mapping a whole phrase to one finished command in a single go is the hardest version of the problem. Editing breaks down naturally: first choose the text, then act on it.

**Decision:** Edit mode is modal: the current state determines what the user can do next. The user selects first, which leads to a state for acting on that selection, such as highlight, delete, or replace. A decision tree describes the states and the choices in each one. One phrase can move through several states, using several model calls if needed. For example, "bold the last word" becomes "select the last word", then "bold the selection".

**Consequences:** The model can choose from only the options that make sense in the current state. Each step is a small `EditorCore` command that can be tested, shown, and undone on its own, and the user can see the selection before anything changes. The app must always show which state it is in and offer an easy way out. More steps can mean more model calls, at about 50 ms each in the prototype.

## ADR-0006: Use Laya to turn speech into edit mode commands

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Edit mode needs a cheap, fast, local way to map natural language onto the editor's commands. A prototype on the `explore/laya-poc` branch tested Laya, a small open decision model (Apache 2.0, 421M parameters). See [explorations.md](explorations.md).

**Decision:** Use Laya, fine-tuned on our own commands, to choose branches of the command tree.

**Consequences:** Classification stays on the Mac. We need to maintain training data and retrain when the command tree changes. Laya only picks from options, so free text needs another approach. It also makes some confident mistakes, so the app must ask when unsure and make undo easy. Running it natively in Swift is not yet proven.

## ADR-0005: Separate voice input into write mode and edit mode

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Speech can be text for the document or an instruction to the editor, and the app needs to know which one the user means.

**Decision:** Voice input has two modes that the user switches between. In write mode, speech is dictated into the document. In edit mode, speech is treated as natural-language commands that trigger editor functionality.

**Consequences:** Dictated words are not mistaken for commands, and the reverse. The user needs an easy way to switch modes and to tell which one is active. How to switch, and how to map speech to commands, are still open in the [backlog](backlog.md).

## ADR-0004: Keep project guidance in AGENTS.md

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Agents and people need one place to learn what tbird is and how to work on it.

**Decision:** `AGENTS.md` holds the description, ethos, stack, structure, commands, and workflow. Planning documents live in `agent-context/`.

**Consequences:** `AGENTS.md` must be updated whenever any of these change.

## ADR-0003: Share one command layer across all input methods

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Voice needs to be as capable as the GUI, and the editor's core should be reusable in other projects.

**Decision:** Menus, shortcuts, and voice all trigger the same commands in `EditorCore`.

**Consequences:** Voice can keep up with the GUI, and commands can be tested without a UI. Every new editing action must be defined as a command first.

## ADR-0002: Split the app into modules in a local Swift package

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** Modularity is the project's most important engineering principle.

**Decision:** Use a thin app target plus a local Swift package with `EditorCore`, `EditorUI`, `Speech`, and `VoiceCommands` modules, each with its own test target. `Speech` sits behind a protocol so engines can be swapped.

**Consequences:** Boundaries are enforced by the compiler and modules can be reused. Public APIs between modules need to be designed and documented.

## ADR-0001: Build with Swift, AppKit, and SwiftUI for macOS 27.3+

- **Date:** 2026-12-23
- **Status:** Accepted

**Context:** tbird should be a truly native Mac app with a full-featured rich text editor.

**Decision:** Use Swift 6. Use AppKit (`NSDocument`, TextKit 2) for document windows and the editor, and SwiftUI for panels and settings. Require macOS 27.3 or later. Use a standard Xcode project with no third-party project tools.

**Consequences:** We get close control over text and native behavior, plus current system APIs. AppKit takes more code than SwiftUI alone, and older macOS versions are not supported.
