<img src="docs/icon.png" width="128" alt="Tell icon">

# Tell for Mac

Text from your Mac. Tell puts Google Messages for web in its own window,
with real Mac notifications, a Dock badge and login codes copied for you.

It works with an Android phone that uses Google Messages. Tell is not made
by or affiliated with Google.

## Why

Google Messages for web only lives in a browser tab: close the tab and the
notifications stop, and there is nothing in the Dock to tell you a text
came in. Tell is a small app that keeps that page open on its own.

## Features

- **Its own window and Dock icon.** Closing the window only hides it, so
  texts keep arriving. Click the Dock icon to bring it back.
- **Mac notifications** for new messages. Click one to jump to that
  conversation, or use **Reply** on it to answer without opening Tell.
- **Dock badge** counting the messages that came in while you were in
  another app, and **New Conversation** in the Dock icon's menu (also ⌘N).
- **Login codes copied for you.** When a text has a sign-in code
  ("Your code is 123456"), the digits go straight to the clipboard and the
  notification says so. Just paste. Or turn that off and use the
  notification's **Copy Code** button.
- **Settings** (⌘,): notification sound, Dock badge and bounce, where
  files are saved, keep the window on top, hide scroll bars.
- **Zoom** the page with ⌘= and ⌘−, ⌘0 for the normal size.
- **Links open in your browser**, not inside Tell.
- **Attachments**: send files with the paperclip; pictures you save go to
  Downloads (or the folder you pick), without overwriting a file of the
  same name.

## What you need

- macOS Tahoe (26) or later.
  - Made on a MacBook Air (M4) with macOS Tahoe 26.6.2.
- An Android phone with Google Messages.

## Setup

1. Get `Tell.zip` from the Releases page, unzip it and drag Tell into
   Applications.
2. The app isn't notarized by Apple, so macOS may say it can't be opened or
   is damaged. To allow it, run this once in Terminal:

       xattr -dr com.apple.quarantine /Applications/Tell.app

3. Open Tell and allow notifications when macOS asks.
4. Pair your phone by following the steps on the page (sign in with the
   Google account your phone uses).

## Good to know

- Quit Tell (⌘Q) and texts stop notifying. Close the window (⌘W) or hide
  it (⌘H) instead.
- A code is only copied when the text also says what it is (code, OTP,
  PIN, passcode, verification…), so prices and phone numbers are left
  alone.
- A reply from a notification is only sent when Tell is sure the open
  chat is the sender's. If it isn't sure, it types the reply in the chat
  and asks you to press Return.
- If the page gets stuck, **View > Reload** (⌘R).
- No notifications? Check **System Settings > Notifications > Tell**.
- Tell talks only to Google's Messages page. Your sign-in is kept by macOS
  in the app's own web data, the same way a browser keeps it.

## Building from source

Needs Apple's Command Line Tools:

    xcode-select --install
    ./build.sh

`build.sh` compiles `main.swift`, draws the icon from `icon.swift`, signs
the app, runs a self-test and installs it in Applications. The app is also
in `build/Tell.app`.

## License

MIT
