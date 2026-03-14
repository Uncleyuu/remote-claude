# Remote Claude - Flutter Mobile App

Flutter mobile app for Remote Claude Code control system.

## Prerequisites

1. **Flutter SDK** (3.24.0 or later)
   - Download from: https://docs.flutter.dev/get-started/install
   - Add to PATH and run `flutter doctor`

2. **Development Environment**
   - Android Studio (for Android development)
   - Xcode (for iOS development, macOS only)

## Setup

1. **Install dependencies**
   ```bash
   flutter pub get
   ```

2. **Configure server URL**
   Edit `lib/services/config.dart`:
   ```dart
   static const String serverUrl = 'http://YOUR_COMPUTER_IP:3000';
   ```

3. **Run the app**

   For Android (emulator or device):
   ```bash
   flutter run
   ```

   For iOS (macOS only):
   ```bash
   flutter run -d ios
   ```

## Project Structure

```
lib/
├── main.dart                 # App entry point
├── services/
│   ├── config.dart          # Server configuration
│   ├── socket_service.dart  # WebSocket client with state management
│   ├── storage.dart         # Local storage (SharedPreferences)
│   └── api.dart             # HTTP API client
└── screens/
    ├── home_screen.dart      # Device list
    ├── bind_screen.dart      # 6-digit code input
    ├── chat_screen.dart      # Chat interface
    ├── file_browser_screen.dart  # File tree navigation
    └── file_viewer_screen.dart   # File content viewer
```

## Features

- Device binding via 6-character code
- Real-time chat with Claude Code
- File browser (read-only)
- Claude status monitoring (Ready/Running/Stopped)
- Start/Stop Claude Code remotely

## Development Notes

- Uses Provider for state management
- Socket.IO for real-time communication
- SharedPreferences for local data persistence
