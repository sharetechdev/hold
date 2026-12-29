# Hold

A menu bar shelf for macOS. Drop files, emails, images, links or text on it, then drag them out anywhere.

Moving something between two apps on a Mac often means lining up windows, or saving to a folder and finding it again. Hold gives you a place to put things down on the way.

## How it works

1. Drag something onto the tray symbol in the menu bar. The shelf opens below it, and the app you are in stays in front.
2. Drop more onto the open shelf if you need to.
3. Go to the other app and drag items out one at a time, or use the **Drag all** bar to take everything at once.

You can also double-click an item to copy it, or select a few and press **Copy**, then paste. This is easier for text and links, which land exactly where you drop them. It also works with a remote desktop that shares your clipboard.

Items stay on the shelf until you press **Clear** or quit, so you can drop the same thing in several places. Clear empties the list and does not delete any files.

## What you can drop

| Item | What Hold does |
|---|---|
| Files and folders | Points to the original. Nothing is copied or moved. |
| Emails and attachments | Saves a copy in `Downloads/Hold`. |
| Files from another app's private storage, such as WhatsApp | Saves a copy in `Downloads/Hold`, because that app may clear its own. |
| Images from web pages | Saves the image in `Downloads/Hold`. |
| Web links and selected text | Kept in memory until you clear the shelf or quit. Text loses its formatting. |

Saved copies older than 7 days move to the Trash. Hold only does this to copies it made itself. It leaves alone anything still on the shelf, anything you have edited since, and anything you put in the folder yourself.

Some apps only allow drags inside their own window. Hold cannot change that.

## Outlook

Hold was written because dragging a whole email from legacy Outlook for Mac onto a shelf app failed. Outlook does not hand over a finished file. It offers to write one into a folder the other app chooses, and when that folder was the shelf app's private container, the macOS sandbox stopped Outlook from writing there. Hold is not sandboxed and asks for the file in `Downloads/Hold`, which works.

If Hold says the other app didn't hand over the file, the attachment was probably still loading. Wait a moment and drag it again.

## Install

You need macOS 13 or later, and Xcode or its command line tools (`xcode-select --install`).

```bash
git clone https://github.com/Gareth-ShareTech/hold.git
cd hold
./build.sh
mkdir -p ~/Applications
cp -R .build/Hold.app ~/Applications/
open ~/Applications/Hold.app
```

macOS may ask to let Hold use your Downloads folder. To start Hold with your Mac, tick **Open at login** at the bottom of the shelf.

It has been used on macOS 27 on an Apple chip. The build also covers Intel Macs and older versions back to macOS 13, but those have not been tried yet. Reports are welcome.

## Privacy

Hold does not use the network. Errors go to `~/Library/Logs/Hold.log`, without file names, email subjects or content.

## Contributing

Issues and pull requests are welcome. Run `./test.sh` before sending a change. If an app does not work with Hold, open an issue with the app's name, its version and what you dragged.

## Licence

[MIT](LICENSE)
