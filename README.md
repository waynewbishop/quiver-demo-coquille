# Quiver Demo: Coquille, a French Compiler

Coquille brings together the satisfaction of learning something yourself
and the joy of sharing what you've learned with someone else. It's a
French writing journal for iPhone, iPad and Mac. Write it yourself in
French, one try at a time.

## Your whole day of French, in one window

Start a journal entry and write about your day in French. If Coquille
flags a phrase, tap it to see the rule. Try a correction yourself or
reveal the fix when you need it. Once every error is fixed or ignored, you
can listen to your entry in French, ask Explain about its phrases, and
switch on English to read the translation.

<img src="Site/assets/app/mac-window.png" width="760" alt="Coquille on the Mac: a month of paintings beside the entry Une matinée au café, with its French, the English translation and No issues.">

## Interested in the beta?

[Message me on LinkedIn](https://www.linkedin.com/in/waynebishop/) to
express interest in early testing. Coquille requires iOS 27, iPadOS 27 or
macOS 27.

## How does it sound to someone else?

Put a review marker above a sentence you're unsure about. Share your draft
as text with a French speaker, then use their feedback to revise.

Type `//:` and pick a keyword. Ask an instructor to check a tense, ask a
question, or wonder if a line is natural. Flag a passage as todo, or
choose tableau to set the entry's painting. Share Text sends your writing
with its notes.

## Borrow a phrase, make it yours

715 complete phrases in 17 situations, from greetings and the café to
directions, travel and journal starters, and many carry a one-line note
on the pattern. Tap the speaker on any phrase to hear it in French. Type a
phrase yourself to practice it, then make it your own. Coquille checks it
as you write.

## Write it yourself, share it with someone

Choose a painting, write a personal message in French, and share a
postcard with someone you care about. The postcard includes your painting,
your French, a dated postmark and, optionally, the English translation
when one is available. Postcards are part of Coquille Pro.

Coquille uses modern machine learning to bring back something wonderfully
old-fashioned: the pleasure of writing someone a personal letter.

## Your words stay yours

**Checked on your device.** Spelling and grammar checks run on-device,
with Quiver and Apple frameworks. French playback uses your device's
built-in voices. Works offline, with no account needed. Your stats stay
private.

**Plain text files.** Every entry is an ordinary text file you can rename,
copy or export. One ZIP backs up your saved entries and restores in
Coquille on iPhone, iPad and Mac. Unsaved drafts and progress stats aren't
included.

**See how it fits together.** With a little help from Apple Intelligence,
Coquille explains how phrases work in the French you write.

## Build from source

Open `quiver-demo-coquille.xcodeproj` in Xcode, select the
`quiver-demo-coquille` scheme, choose an iPhone simulator or My Mac, and
run. Xcode resolves [Quiver](https://github.com/waynewbishop/quiver)
through Swift Package Manager; it's the only dependency.

Quiver ranks spelling suggestions and phrasebook search results,
estimates the gender of unfamiliar nouns, and helps interpret ambiguous
words in context.

## Support and credits

See the [support page](https://waynewbishop.github.io/quiver-demo-coquille/support.html)
for device requirements and backup instructions.

Word data comes from [Lexique 3.83](http://www.lexique.org) by Boris New
and Christophe Pallier, licensed
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/); the
bundled `fr.lexicon.json` carries the same license. The fonts are
[IBM Plex](https://github.com/IBM/plex), licensed under the SIL Open Font
License 1.1.

## License

Coquille's source code is licensed under the
[PolyForm Noncommercial License 1.0.0](LICENSE.md). You're welcome to read it,
learn from it, change it and share it for any noncommercial purpose. Selling it,
or publishing an app built from it, needs written permission. Versions published
before this change stay under the Apache License 2.0 they were released with.

The Lexique word data and the IBM Plex fonts keep their own licenses, listed
above. The Coquille name and shell icon are trademarks: see
[TRADEMARKS.md](TRADEMARKS.md).
