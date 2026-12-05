# PocketCode

Chat with OpenAI- and Anthropic-compatible models on Android using your own API key. Attach images and documents, stream replies, and save generated files as PDF, Word, Markdown, TXT, CSV, or JSON.

## Install

Download the **arm64-v8a** APK for most Android phones, or choose **universal** if you are unsure. Android 7.0 or later is required. [Download PocketCode](https://github.com/Shubhamf4x/pocketcode/releases/latest)

Open **Providers** in the sidebar, enter your endpoint and API key, then select a model to start chatting.

## Privacy and controls

Conversation history stays on your device. When you send a message, your configured provider receives the chat context and selected attachments. PocketCode stores API keys in Android secure storage.

Each conversation has its own system prompt and temperature. Light and dark themes and adjustable text size are available throughout the app.

## Development

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

Local release builds generate unsigned APKs. [Architecture](docs/ARCHITECTURE.md) · [License](LICENSE)
