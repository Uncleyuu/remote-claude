import { spawn } from 'child_process';

export class ClaudeSession {
  constructor(onOutput, onExit) {
    this.onOutput = onOutput;
    this.onExit = onExit;
    this.process = null;
    this.isRunning = false;
  }

  start(projectPath = null) {
    if (this.isRunning) {
      this.onOutput({
        type: 'error',
        data: 'Claude is already running'
      });
      return;
    }

    try {
      const cwd = projectPath || process.cwd();
      console.log(`[ClaudeSession] Starting in directory: ${cwd}`);

      this.isRunning = true;

      this.process = spawn('claude', ['--output-format', 'stream-json'], {
        cwd: cwd,
        env: process.env,
        stdio: ['pipe', 'pipe', 'pipe'],
        windowsHide: true
      });

      let buffer = '';

      this.process.stdout.on('data', (data) => {
        buffer += data.toString();
        const lines = buffer.split('\n');
        buffer = lines.pop() || ''; // Keep partial line in buffer

        for (const line of lines) {
          if (!line.trim()) continue;
          console.log(`[ClaudeSession] stdout: ${line}`);
          this.handleLine(line);
        }
      });

      this.process.stderr.on('data', (data) => {
        const text = data.toString();
        console.log(`[ClaudeSession] stderr: ${text}`);
        // Treat stderr as output too
        this.handleLine(text);
      });

      this.process.on('close', (exitCode) => {
        this.isRunning = false;
        console.log(`[ClaudeSession] Process closed with code: ${exitCode}`);
        if (buffer.trim()) {
          this.handleLine(buffer);
        }
        this.onExit(exitCode);
      });

      this.process.on('error', (err) => {
        console.error(`[ClaudeSession] Process error: ${err.message}`);
        this.isRunning = false;
        this.onOutput({
          type: 'error',
          data: `Process error: ${err.message}`
        });
      });

      console.log('[ClaudeSession] claude process started');

    } catch (err) {
      this.isRunning = false;
      console.error(`[ClaudeSession] Failed to start: ${err.message}`);
      this.onOutput({
        type: 'error',
        data: `Failed to start: ${err.message}`
      });
    }
  }

  handleLine(line) {
    try {
      const parsed = JSON.parse(line);
      console.log(`[ClaudeSession] Parsed JSON:`, parsed);

      if (parsed.type === 'content' || parsed.type === 'text') {
        this.onOutput({
          type: 'output',
          data: parsed.text || parsed.content
        });
      } else if (parsed.type === 'error') {
        this.onOutput({
          type: 'error',
          data: parsed.message || parsed.text || parsed.content
        });
      } else {
        // Unknown format, just send as text
        this.onOutput({
          type: 'output',
          data: line
        });
      }
    } catch (err) {
      // Not JSON, treat as plain text
      console.log(`[ClaudeSession] Not JSON: ${line}`);
      this.onOutput({
        type: 'output',
        data: line
      });
    }
  }

  stop() {
    if (this.process) {
      this.process.kill();
      this.process = null;
      this.isRunning = false;
    }
  }

  sendInput(input) {
    console.log(`[ClaudeSession] sendInput: "${input}"`);

    if (!this.process || !this.isRunning) {
      console.error(`[ClaudeSession] Claude process not running`);
      this.onOutput({
        type: 'error',
        data: 'Claude is not running'
      });
      return false;
    }

    // Write input to stdin of persistent process
    // Use stdin to maintain conversation context
    try {
      this.process.stdin.write(input + '\n');
      console.log(`[ClaudeSession] Input sent to stdin`);
      return true;
    } catch (err) {
      console.error(`[ClaudeSession] Failed to write to stdin: ${err.message}`);
      this.onOutput({
        type: 'error',
        data: `Failed to send input: ${err.message}`
      });
      return false;
    }
  }

  getStatus() {
    return this.isRunning ? 'running' : 'stopped';
  }
}
