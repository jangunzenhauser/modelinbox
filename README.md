# Model Inbox

Your inbox for new AI model releases. A free Mac app that shows new open AI models from Hugging Face: music, voice, image, video and 3D.

![Model Inbox](Docs/screenshot.png)

[Download for Mac](https://github.com/jangunzenhauser/modelinbox/releases/latest/download/ModelInbox.dmg) · macOS 15 or later · [Website](https://jangunzenhauser.de/en/modelinbox/)

## What it does

- Lists models from Hugging Face by trending, newest or most liked
- Keeps track of what you've read, like email
- Filters by type, commercial use, and models that run on a Mac (MLX, Core ML, GGUF), including originals that somebody has converted
- Leaves out pages without any model files, such as adverts and announcements
- Works from the keyboard: arrow keys to move, Return to open, Space to mark as read or unread
- Shows models from accounts with 100+ followers right after release, and any model that reaches 20 likes; choose everyone, 10, 100 or 1,000 followers
- Notifies you about new models, whatever your filters, with its own followers minimum

License labels are a quick guide based on each model's license tag. Always read the full license before you use a model.

## Privacy

The app talks to Hugging Face to load models and to GitHub to check for updates. There is no account and no tracking. Your filters and read marks stay on your Mac.

## Build it yourself

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open ModelInbox.xcodeproj
```

Choose your own team under Signing & Capabilities, then run. The `Tests` scheme checks the logic without opening the app.

## License

The code is available under the [MIT License](LICENSE). The name Model Inbox and the app icon are not covered by it: please use your own if you publish a modified version.

Not made or endorsed by Hugging Face. Updates use [Sparkle](https://sparkle-project.org).
