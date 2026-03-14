# Remote Claude Code Control System

A three-tier architecture system for remotely controlling and viewing Claude Code sessions from your phone.

## Architecture

```
┌─────────────┐      ┌─────────────┐      ┌─────────────┐
│  Phone App  │◄────►│   Server    │◄────►│   Agent     │
│  (Flutter)  │      │  (Node.js)  │      │  (Electron) │
│             │      │   + Koa     │      │  + Claude   │
└─────────────┘      └─────────────┘      │     SDK     │
                                            └─────────────┘
```

## Components

### Server (Node.js + Koa + SQLite)
- Device registration and binding via 6-digit codes
- WebSocket message relay between mobile and agent
- Device status tracking

### Agent (Electron + Claude Agent SDK)
- Runs on the controlled computer as a desktop app
- System tray support for background operation
- Uses Claude Agent SDK for AI capabilities
- Provides read-only file system access
- Connects to server via WebSocket
- Supports both official Anthropic API and Z.ai API

### Mobile (Flutter)
- Chat interface for interacting with Claude
- File browser (read-only, whitelisted file types)
- PDF preview support
- Device management
- Local chat history storage
- Multi-workspace support

## Quick Start

### 1. Start the Server

```bash
cd server
npm install
npm start
```

Server runs on `http://localhost:3000`

### 2. Start the Agent

**Development Mode:**
```bash
cd agent
npm install
npm start
```

**Production (Packaged App):**
- Download the Windows executable from `dist/` after building
- Or build it yourself (see Building section)
- Double-click to run, minimize to system tray

First run will:
1. Generate a 6-digit device code
2. Register with the server
3. Display the code for binding

### 3. Run the Mobile App

```bash
cd mobile_flutter
flutter pub get
flutter run
```

Or use an IDE like VS Code / Android Studio to run the app.

## Usage Flow

1. **Agent First Run**: Agent generates a 6-digit code (e.g., `ABC123`)
2. **Bind Device**: Enter the code in the mobile app
3. **Connect**: Mobile app connects to the device via server
4. **Configure**: Set API key in agent settings (Anthropic or Z.ai)
5. **Select Workspace**: Choose a working directory on your computer
6. **Chat**: Send messages, Claude responds in real-time
7. **Browse Files**: View project files (read-only)

## Configuration

### Server

Edit `server/src/app.js` to change port:
```javascript
const PORT = process.env.PORT || 3000;
```

### Agent

**Development Mode:** Edit `agent/src/config/config.json`:
```json
{
  "serverUrl": "http://your-server.com:3000",
  "name": "My Dev Machine",
  "anthropicApiKey": "sk-ant-api03-...",
  "rootWorkspacePath": "E:\\"
}
```

**Production Mode:** Use the built-in settings UI in the Electron app.

**API Key Options:**
- **Official Anthropic**: Start with `sk-ant-` → uses `https://api.anthropic.com`
- **Z.ai**: Any other format → uses `https://open.bigmodel.cn/api/anthropic`

### Mobile

Edit `mobile_flutter/lib/services/config.dart`:
```dart
class Config {
  static const String serverUrl = 'http://your-server.com:3000';
}
```

## Building the Agent (Electron App)

```bash
cd agent
npm run build
```

Output: `dist/Remote Claude Agent Setup.exe` (installer) or `dist/Remote Claude Agent.exe` (portable)

**Requirements:**
- Node.js 18+
- Windows 10/11

## Supported File Types

The mobile app supports previewing these file types:
- **Text**: `.txt`, `.md`, `.js`, `.ts`, `.py`, `.java`, `.cpp`, `.c`, `.h`, `.css`, `.html`, `.json`, `.xml`, `.yaml`, `.yml`, `.sh`, `.bat`, `.ps1`, etc.
- **Code**: Most programming language files
- **PDF**: `.pdf` (preview on mobile, full view on computer)
- **Images**: `.png`, `.jpg`, `.jpeg`, `.gif`, `.bmp`, `.webp`

Files without extensions are treated as text files.

All other file types (Office documents, archives, binaries, etc.) will show "Please view on computer".

## API Endpoints

### POST /api/device/register
Register a new agent device.

**Request:**
```json
{
  "name": "My Dev Machine"
}
```

**Response:**
```json
{
  "deviceId": "...",
  "deviceCode": "ABC123",
  "deviceToken": "...",
  "name": "My Dev Machine"
}
```

### POST /api/bind
Bind mobile app to device using code.

**Request:**
```json
{
  "code": "ABC123"
}
```

**Response:**
```json
{
  "deviceId": "...",
  "deviceToken": "...",
  "name": "My Dev Machine"
}
```

## Socket.IO Events

### Agent → Server
- `agent:register` - Register with device code
- `agent:heartbeat` - Keep-alive ping
- `agent:claude_output` - Forward Claude output
- `agent:claude_status` - Claude status update
- `agent:file_tree` - File directory listing
- `agent:file_content` - File content
- `agent:device_info_update` - Device info changed (name, etc.)

### Mobile → Server
- `mobile:join` - Join device room
- `send_message` - Send message to Claude
- `start_claude` - Start Claude session
- `stop_claude` - Stop Claude session
- `get_file_tree` - Request file listing
- `get_file_content` - Request file content
- `browse_root_workspace` - Browse root workspace
- `get_workspace_dir_list` - Get directory listing

### Server → Agent/Mobile
- `claude_output` - Claude output data
- `claude_status` - Status (offline/ready/running)
- `file_tree` - Directory tree
- `file_content` - File content
- `error` - Error message
- `device_info_update` - Device name changed

## Security Notes

- Device codes are 6 characters (62^6 ≈ 56 billion combinations)
- Device tokens are 32-character random strings
- File access is restricted to configured root paths
- All file operations are read-only from mobile
- API keys are stored locally in config file

## Development

### Prerequisites
- Node.js 18+
- npm or yarn
- Flutter SDK 3.4+
- Electron (for agent packaging)

### Running All Components Locally

```bash
# Terminal 1 - Server
cd server && npm start

# Terminal 2 - Agent (dev mode)
cd agent && npm start

# Terminal 3 - Mobile
cd mobile_flutter && flutter run
```

## Troubleshooting

**Agent won't connect:**
- Check server URL in config
- Ensure server is running
- Check firewall settings

**Mobile can't find device:**
- Verify device code is correct
- Check agent is online (green status)
- Ensure mobile and server can communicate

**Query errors:**
- Verify API key is set correctly
- Check network connectivity to API endpoint
- See agent logs for detailed error messages

## License

MIT
