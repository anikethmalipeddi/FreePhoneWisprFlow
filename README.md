# FreePhoneWisprFlow

An iPhone keyboard with a mic button that works. Tap the blue mic, say what you want to say, tap Done, and it types it for you. It works in iMessage and most other apps.

The rest of it looks and types like Apple's keyboard, with autocorrect, suggestions and emoji.

I wanted something like Wispr Flow without paying for it, and Apple's dictation is bad. This one runs entirely on your phone, so there's no subscription, account or server.

![FreePhoneWisprFlow in light and dark mode](preview.png)

## Install

You need a Mac, a cable, an iPhone on iOS 18 or later, and Xcode 26 or later, which is free on the App Store.

1. Open Xcode, go to Settings > Accounts and sign in with your Apple Account. A normal free one is fine.
2. Plug in your iPhone, unlock it and tap Trust.
3. Run this in Terminal:

```bash
git clone https://github.com/anikethmalipeddi/FreePhoneWisprFlow.git
cd FreePhoneWisprFlow
./install.sh
```

Then on the phone:

1. If iOS asks, turn on Developer Mode in Settings > Privacy & Security, and trust yourself as a developer in Settings > General > VPN & Device Management.
2. Open FreePhoneWisprFlow, allow the microphone and download the speech model. It's about 450 MB and you only do it once.
3. Tap Settings in the app, then Keyboards. Turn on FreePhoneWisprFlow and Allow Full Access.
4. In any app, hold the globe key and pick FreePhoneWisprFlow.

Your first dictation can take up to a minute while the phone gets the model ready. After that it's quick.

## Keeping it free

You don't need the $99 Apple developer account. The catch is that Apple makes apps signed with a free account expire after 7 days.

When that happens, plug your phone in and run `./install.sh` again. That gives you another 7 days, and it keeps your settings and the speech model. You can also run it early.

Apple only allows three of these apps on a phone at a time. If you already have three, delete one first.

If you do have a paid developer account, the same script works and lasts a year.

## Using it

- Done types what you said. So does tapping the sound wave. Cancel throws it away.
- Undo removes the last thing you dictated.
- You can type half a message and speak the rest. It sorts out the spacing and capitals.
- It drops "um" and "uh".
- Pause, say "new line", and pause again to start a new line.
- If it keeps getting a name wrong, add it under "Words it gets wrong" in the app.

It's English only, up to 5 minutes at a time.

## Typing

I copied Apple's keyboard as closely as I could: the layout, key popups, accents when you hold a letter, holding space to move the cursor, double-space for a period, caps lock, and the emoji page.

Apple doesn't let other keyboards use its autocorrect or see your keyboard settings, so this has its own. The guesses won't always match Apple's. It leaves words it doesn't know alone unless it's clearly a typo. If it changes a word you wanted, press delete and tap your spelling, and it won't touch that word again. You can add friends' names and slang under Names and slang in the app. Contacts and text replacements work too.

The same switches Apple has are in the app under Keyboard settings.

It can't do swipe typing, stickers or the gray predictions that show up as you type.

## Privacy

Your voice and your text stay on your phone. The keyboard remembers words you use a lot, only on your phone, and you can clear them in Keyboard settings. iOS needs Full Access turned on so the keyboard can read the speech model, which is stored in the app. The only thing the app downloads is that model.

## How it works

iOS doesn't let keyboards use the microphone, but a web page inside a keyboard can. So there's a tiny web view in there that records you and hands the audio over. NVIDIA's Parakeet model then turns it into text, using [FluidAudio](https://github.com/FluidInference/FluidAudio).

Apple may not allow that trick on the App Store, which is why you install it yourself.

To change the project settings, edit `project.yml` and run [XcodeGen](https://github.com/yonaskolb/XcodeGen). `./Tests/run.sh` runs the tests.

## License

This project isn't made by or connected to Wispr Flow.

MIT. The mic code is adapted from [parakeet-keyboard](https://github.com/tgrozier25/parakeet-keyboard). See [THIRD-PARTY.md](THIRD-PARTY.md) for everything else it uses.
