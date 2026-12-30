# PocketCode

An open-source AI coding assistant for Android. Bring your own model.

Connect an OpenAI- or Anthropic-compatible provider to write, explain, and debug code from your phone.

## Install

Download the **arm64-v8a** APK for most Android phones, or choose **universal** if you are unsure. For updates, choose the same APK variant you installed previously. [Download PocketCode](https://github.com/Shubhamf4x/pocketcode/releases/latest)

Open **Providers** in the sidebar, enter your endpoint and API key, then select a model to start chatting.

## Privacy and controls

PocketCode encrypts local chats and attachments. You can enable app lock in Settings. When you send a message, your configured provider receives the chat context and selected attachments. PocketCode stores API keys in Android secure storage.

Each conversation has its own system prompt and temperature. Light and dark themes and adjustable text size are available throughout the app.

## Development

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
flutter build apk --release
```

Local release builds generate unsigned APKs. [Architecture](docs/ARCHITECTURE.md) · [License](LICENSE)
