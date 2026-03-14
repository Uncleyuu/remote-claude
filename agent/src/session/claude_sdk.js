import { query } from '@anthropic-ai/claude-agent-sdk';
import process from 'process';
import fs from 'fs';

// 用于追踪消息发送延迟
let messageCounter = 0;

// Debug log to file
function writeDebugLog(message) {
  try {
    const timestamp = new Date().toISOString();
    const text = `[${timestamp}] ${message}\n`;
    fs.appendFileSync('C:\\agent-sdk-debug.log', text);
  } catch (e) {
    // Ignore
  }
}

export class ClaudeSession {
  constructor(onOutput, onExit, onToolUse) {
    this.onOutput = onOutput;
    this.onExit = onExit;
    this.onToolUse = onToolUse;
    this.projectPath = null;
    this.originalCwd = null;
    this.isRunning = false;
    this.isProcessing = false;
    this.requestId = 0;
    this.currentQuery = null;
    this.messageCount = 0;  // 追踪消息数量，用于判断是否使用 continue
    this.apiKey = null;
  }

  setApiKey(key) {
    this.apiKey = key;
  }

  getBaseUrl() {
    // If using official Anthropic key (sk-...), use official endpoint
    if (this.apiKey && this.apiKey.startsWith('sk-')) {
      return undefined;  // Use default
    }
    // For Z.ai
    return process.env.ANTHROPIC_BASE_URL || 'https://open.bigmodel.cn/api/anthropic';
  }

  async start(projectPath = null, silent = false) {
    const newPath = projectPath || process.cwd();
    let isSwitching = false;

    // 如果已经在运行且路径相同，直接返回
    if (this.isRunning) {
      if (this.projectPath === newPath) {
        console.log(`[ClaudeSession] Already running in: ${this.projectPath}`);
        return;
      }
      // 路径不同，需要重启（静默模式，不发送状态消息）
      console.log(`[ClaudeSession] Switching workspace from ${this.projectPath} to ${newPath}`);
      isSwitching = true;
      this.stop(true);  // 静默停止
      // 等待停止完成，确保 SDK 内部状态清理
      await new Promise(resolve => setTimeout(resolve, 500));
      console.log(`[ClaudeSession] Stop completed, starting new session`);
    }

    try {
      this.projectPath = newPath;
      console.log(`[ClaudeSession] Starting in directory: ${this.projectPath}`);

      this.originalCwd = process.cwd();
      process.chdir(this.projectPath);
      console.log(`[ClaudeSession] Changed cwd to: ${process.cwd()}`);

      this.isRunning = true;
      this.messageCount = 0;

      // 切换工作区时也不发送 started 消息
      if (!silent && !isSwitching) {
        this.onOutput({
          type: 'status',
          data: 'Claude session started'
        });
      }

      console.log('[ClaudeSession] Ready for queries');

    } catch (err) {
      this.isRunning = false;
      console.error(`[ClaudeSession] Failed to start: ${err.message}`);
      this.onOutput({
        type: 'error',
        data: `Failed to start: ${err.message}`
      });
    }
  }

  async sendInput(input) {
    writeDebugLog(`sendInput: "${input}"`);
    console.log(`[ClaudeSession] sendInput: "${input}"`);

    if (!this.isRunning) {
      console.error(`[ClaudeSession] Claude session not running`);
      this.onOutput({
        type: 'error',
        data: 'Claude is not running'
      });
      return false;
    }

    if (this.isProcessing) {
      console.warn(`[ClaudeSession] Already processing, queuing message`);
      this.onOutput({
        type: 'error',
        data: 'Please wait for the previous response to complete'
      });
      return false;
    }

    this.isProcessing = true;
    this.requestId++;

    try {
      // 第一次调用不用 continue，后续调用使用 continue: true
      const isFirstMessage = this.messageCount === 0;

      console.log(`[ClaudeSession] Creating query (continue: ${!isFirstMessage})`);
      console.log(`[ClaudeSession] API Key set: ${!!this.apiKey}`);
      console.log(`[ClaudeSession] Project path: ${this.projectPath}`);

      // Calculate base URL before creating options
      const baseUrl = this.getBaseUrl();
      console.log(`[ClaudeSession] Base URL: ${baseUrl || 'default'}`);

      console.log(`[ClaudeSession] About to call query()...`);
      writeDebugLog(`About to call query(), isFirstMessage: ${isFirstMessage}, apiKey: ${!!this.apiKey}, baseUrl: ${baseUrl || 'default'}`);
      writeDebugLog(`Process cwd: ${process.cwd()}`);
      writeDebugLog(`Process execPath: ${process.execPath}`);

      const queryObj = await query({
        prompt: input,
        options: {
          cwd: this.projectPath,
          continue: !isFirstMessage,  // 继续上一次对话
          allowedTools: ['Bash', 'Read', 'Edit', 'Write', 'Glob', 'Grep', 'LS'],
          permissionMode: 'acceptEdits',
          env: {
            CLAUDE_AGENT_SDK_CLIENT_APP: 'remote-claude-agent/1.0.0',
            NODE_ENV: process.env.NODE_ENV || 'production',
            PATH: process.env.PATH,
            TEMP: process.env.TEMP,
            TMP: process.env.TMP,
            TMPDIR: process.env.TMPDIR,
            USERPROFILE: process.env.USERPROFILE,
            HOME: process.env.HOME,
            // IMPORTANT: API key must be in environment variable
            ANTHROPIC_API_KEY: this.apiKey || process.env.ANTHROPIC_API_KEY,
            ...process.env,
            // Handle Z.ai custom base URL
            // If API key starts with 'sk-', use official Anthropic
            // Otherwise, use Z.ai base URL
            ...(baseUrl ? { ANTHROPIC_BASE_URL: baseUrl } : {}),
          },
          canUseTool: async (toolName, inputs) => {
            console.log(`[ClaudeSession] Tool use: ${toolName}`, inputs);
            if (this.onToolUse) {
              this.onToolUse({
                type: 'tool_start',
                tool: toolName,
                inputs,
                requestId: this.requestId
              });
            }
            this.onOutput({
              type: 'tool_action',
              tool: toolName,
              status: 'start',
              details: _formatToolDetails(toolName, inputs),
              requestId: this.requestId
            });
            return true;
          },
          hooks: {
            PostToolUse: [
              {
                match: () => true,
                callback: async (toolInput, toolUseId) => {
                  console.log(`[ClaudeSession] Tool completed: ${toolInput.tool_name}`);
                  if (this.onToolUse) {
                    this.onToolUse({
                      type: 'tool_complete',
                      tool: toolInput.tool_name,
                      result: toolInput.tool_result,
                      requestId: this.requestId
                    });
                  }
                  this.onOutput({
                    type: 'tool_action',
                    tool: toolInput.tool_name,
                    status: 'complete',
                    details: _formatToolDetails(toolInput.tool_name, toolInput.tool_input),
                    result: _formatToolResult(toolInput.tool_result),
                    requestId: this.requestId
                  });
                }
              }
            ]
          }
        }
      });

      console.log(`[ClaudeSession] query() returned successfully`);
      writeDebugLog(`query() returned successfully, type: ${typeof queryObj}`);
      this.currentQuery = queryObj;
      this.messageCount++;

      console.log(`[ClaudeSession] Query created, processing response...`);

      await this._processQuery(queryObj, this.requestId);

      console.log(`[ClaudeSession] Response processing complete`);
      return true;

    } catch (err) {
      writeDebugLog(`ERROR in sendInput: ${err.message}`);
      writeDebugLog(`ERROR name: ${err.name}`);
      writeDebugLog(`ERROR stack: ${err.stack}`);
      console.error(`[ClaudeSession] Failed to send input: ${err.message}`);
      console.error(`[ClaudeSession] Error name: ${err.name}`);
      console.error(`[ClaudeSession] Error stack: ${err.stack}`);
      if (err.cause) {
        console.error(`[ClaudeSession] Error cause: ${err.cause}`);
        writeDebugLog(`ERROR cause: ${err.cause}`);
      }
      this.onOutput({
        type: 'error',
        data: `Failed to send input: ${err.message}`
      });
      return false;
    } finally {
      this.isProcessing = false;
      this.currentQuery = null;
    }
  }

  async _processQuery(queryObj, requestId) {
    try {
      // 1. 发送思考开始状态
      this.onOutput({
        type: 'thinking_start',
        requestId: requestId
      });

      let accumulatedText = '';

      // queryObj 本身是 AsyncGenerator，可以直接遍历
      for await (const message of queryObj) {
        const subtype = message.subtype ?? 'no-subtype';

        // 只在关键点记录日志，减少IO阻塞
        if (message.type !== 'assistant' && message.type !== 'user') {
          console.log(`[ClaudeSession] Received: ${message.type}/${subtype}`);
        }

        switch (message.type) {
          case 'system':
            if (message.subtype === 'init') {
              console.log('[ClaudeSession] Session initialized:', message.session_id);
            } else if (message.subtype === 'task_started') {
              if (this.onToolUse) {
                this.onToolUse({
                  type: 'tool_start',
                  tool: message.task_type || 'Task',
                  inputs: { task_id: message.task_id },
                  requestId: requestId
                });
              }
              this.onOutput({
                type: 'tool_action',
                tool: message.task_type || 'Task',
                status: 'start',
                details: message.task_id ? `Task: ${message.task_id}` : undefined,
                requestId: requestId
              });
            } else if (message.subtype === 'task_notification') {
              if (message.status === 'completed') {
                if (this.onToolUse) {
                  this.onToolUse({
                    type: 'tool_complete',
                    tool: message.task_type || 'Task',
                    result: message,
                    requestId: requestId
                  });
                }
                this.onOutput({
                  type: 'tool_action',
                  tool: message.task_type || 'Task',
                  status: 'complete',
                  details: message.task_id ? `Task: ${message.task_id}` : undefined,
                  requestId: requestId
                });
              } else if (message.status === 'failed') {
                this.onOutput({
                  type: 'tool_action',
                  tool: message.task_type || 'Task',
                  status: 'error',
                  details: message.task_id ? `Task: ${message.task_id}` : undefined,
                  requestId: requestId
                });
              }
            }
            break;

          case 'stream_event':
            if (message.event?.type === 'text_delta' && message.event.delta?.text) {
              const text = message.event.delta.text;
              accumulatedText += text;
              this.onOutput({
                type: 'thinking_delta',
                data: text,
                requestId: requestId
              });
            } else if (message.event?.type === 'content_block_delta' && message.event.delta?.text) {
              const text = message.event.delta.text;
              accumulatedText += text;
              this.onOutput({
                type: 'thinking_delta',
                data: text,
                requestId: requestId
              });
            } else if (message.event?.type === 'tool_use') {
              console.log('[ClaudeSession] Tool use:', message.event.name);
              this.onOutput({
                type: 'tool_action',
                tool: message.event.name,
                status: 'start',
                details: _formatToolDetails(message.event.name, message.event.input),
                requestId: requestId
              });
            }
            break;

          case 'assistant':
            // 检查消息结构并提取文本
            const msg = message.message;

            if (msg?.content) {
              // 标准格式：content是一个数组
              if (Array.isArray(msg.content)) {
                for (const block of msg.content) {
                  if (block.type === 'text' && block.text) {
                    accumulatedText += block.text;
                    messageCounter++;
                    const now = Date.now();
                    console.log(`[ClaudeSession] 📤 Calling onOutput #${messageCounter} at ${new Date(now).toISOString().split('T')[1].substring(0, 12)}`);
                    this.onOutput({
                      type: 'thinking_delta',
                      data: block.text,
                      requestId: requestId
                    });
                  }
                }
              } else if (typeof msg.content === 'string') {
                // content是字符串
                accumulatedText += msg.content;
                messageCounter++;
                const now = Date.now();
                console.log(`[ClaudeSession] 📤 Calling onOutput #${messageCounter} at ${new Date(now).toISOString().split('T')[1].substring(0, 12)}`);
                this.onOutput({
                  type: 'thinking_delta',
                  data: msg.content,
                  requestId: requestId
                });
              }
            } else if (msg?.text) {
              // 消息直接包含text字段
              accumulatedText += msg.text;
              messageCounter++;
              const now = Date.now();
              console.log(`[ClaudeSession] 📤 Calling onOutput #${messageCounter} at ${new Date(now).toISOString().split('T')[1].substring(0, 12)}`);
              this.onOutput({
                type: 'thinking_delta',
                data: msg.text,
                requestId: requestId
              });
            } else if (message.text) {
              // 顶层text字段
              accumulatedText += message.text;
              this.onOutput({
                type: 'thinking_delta',
                data: message.text,
                requestId: requestId
              });
            } else if (message.delta?.text) {
              // delta字段
              accumulatedText += message.delta.text;
              this.onOutput({
                type: 'thinking_delta',
                data: message.delta.text,
                requestId: requestId
              });
            } else {
              // 无法识别的格式
              console.log(`[ClaudeSession] Assistant message without recognized text field:`, JSON.stringify(message).substring(0, 400));
            }
            break;

          case 'result':
            if (message.subtype === 'success') {
              const finalText = message.result || accumulatedText;
              this.onOutput({
                type: 'thinking_end',
                data: finalText,
                requestId: requestId
              });
              this.onOutput({
                type: 'final',
                data: finalText,
                requestId: requestId
              });
            } else if (message.subtype === 'error') {
              this.onOutput({
                type: 'thinking_end',
                requestId: requestId
              });
              this.onOutput({
                type: 'error',
                data: message.error?.message || 'Unknown error'
              });
            }
            return;
        }
      }

    } catch (err) {
      writeDebugLog(`ERROR in _processQuery: ${err.message}`);
      writeDebugLog(`ERROR stack: ${err.stack}`);
      console.error(`[ClaudeSession] Query error: ${err.message}`);
      console.error(`[ClaudeSession] Error name: ${err.name}`);
      console.error(`[ClaudeSession] Error stack: ${err.stack}`);
      console.error(`[ClaudeSession] Error cause: ${err.cause}`);
      this.onOutput({
        type: 'thinking_end',
        requestId: requestId
      });
      this.onOutput({
        type: 'error',
        data: `Query error: ${err.message}`
      });
    }
    console.log(`[ClaudeSession] _processQuery completed`);
  }

  // 中止当前响应（使用原生 interrupt）
  async abortCurrent() {
    console.log(`[ClaudeSession] abortCurrent called, isProcessing: ${this.isProcessing}, currentQuery: ${!!this.currentQuery}`);
    if (this.isProcessing && this.currentQuery) {
      console.log(`[ClaudeSession] Calling interrupt() on query`);
      try {
        await this.currentQuery.interrupt();
        console.log(`[ClaudeSession] interrupt() completed`);
        this.onOutput({
          type: 'thinking_aborted',
          requestId: this.requestId
        });
      } catch (err) {
        console.error(`[ClaudeSession] Interrupt failed: ${err.message}`);
      }
      this.isProcessing = false;
      this.currentQuery = null;
      console.log(`[ClaudeSession] Abort complete, isRunning: ${this.isRunning}`);
    } else {
      console.log(`[ClaudeSession] Cannot abort - isProcessing: ${this.isProcessing}, hasQuery: ${!!this.currentQuery}`);
    }
  }

  // 完全停止并关闭会话
  stop(silent = false) {
    console.log(`[ClaudeSession] stop() called ${silent ? '(silent)' : ''}`);
    if (this.currentQuery) {
      this.currentQuery.close();
      this.currentQuery = null;
    }
    if (this.originalCwd) {
      try {
        process.chdir(this.originalCwd);
        console.log(`[ClaudeSession] Restored cwd to: ${process.cwd()}`);
      } catch (err) {
        console.error(`[ClaudeSession] Failed to restore cwd: ${err.message}`);
      }
      this.originalCwd = null;
    }
    this.isRunning = false;
    this.isProcessing = false;
    this.messageCount = 0;
    if (!silent) {
      this.onOutput({
        type: 'status',
        data: 'Claude session stopped'
      });
    }
  }

  // 格式化工具输入详情
  _formatToolDetails(toolName, inputs) {
    if (!inputs) return undefined;

    switch (toolName) {
      case 'Read':
        return `Reading: ${inputs.file_path || inputs.path || 'unknown'}`;
      case 'Edit':
        return `Editing: ${inputs.file_path || inputs.path || 'unknown'}`;
      case 'Write':
        return `Writing: ${inputs.file_path || inputs.path || 'unknown'}`;
      case 'Bash':
        const cmd = inputs.command || inputs.cmd || '';
        return cmd.length > 50 ? `Running: ${cmd.substring(0, 50)}...` : `Running: ${cmd}`;
      case 'Glob':
        return `Searching: ${inputs.pattern || inputs.path || 'unknown'}`;
      case 'Grep':
        return `Searching in: ${inputs.path || '.'} for: ${inputs.pattern || ''}`;
      case 'LS':
        return `Listing: ${inputs.path || '.'}`;
      default:
        return JSON.stringify(inputs).substring(0, 100);
    }
  }

  // 格式化工具执行结果
  _formatToolResult(result) {
    if (!result) return undefined;

    if (typeof result === 'string') {
      return result.length > 200 ? result.substring(0, 200) + '...' : result;
    }

    if (typeof result === 'object') {
      if (result.output) return _formatToolResult(result.output);
      if (result.error) return `Error: ${result.error}`;
      if (result.result) return _formatToolResult(result.result);
      return JSON.stringify(result).substring(0, 200);
    }

    return String(result).substring(0, 200);
  }

  getStatus() {
    return this.isRunning ? 'running' : 'stopped';
  }
}

// Helper functions (outside class since they're called from callbacks)
function _formatToolDetails(toolName, inputs) {
  if (!inputs) return undefined;

  switch (toolName) {
    case 'Read':
      return `Reading: ${inputs.file_path || inputs.path || 'unknown'}`;
    case 'Edit':
      return `Editing: ${inputs.file_path || inputs.path || 'unknown'}`;
    case 'Write':
      return `Writing: ${inputs.file_path || inputs.path || 'unknown'}`;
    case 'Bash':
      const cmd = inputs.command || inputs.cmd || '';
      return cmd.length > 50 ? `Running: ${cmd.substring(0, 50)}...` : `Running: ${cmd}`;
    case 'Glob':
      return `Searching: ${inputs.pattern || inputs.path || 'unknown'}`;
    case 'Grep':
      return `Searching in: ${inputs.path || '.'} for: ${inputs.pattern || ''}`;
    case 'LS':
      return `Listing: ${inputs.path || '.'}`;
    default:
      return JSON.stringify(inputs).substring(0, 100);
  }
}

function _formatToolResult(result) {
  if (!result) return undefined;

  if (typeof result === 'string') {
    return result.length > 200 ? result.substring(0, 200) + '...' : result;
  }

  if (typeof result === 'object') {
    if (result.output) return _formatToolResult(result.output);
    if (result.error) return `Error: ${result.error}`;
    if (result.result) return _formatToolResult(result.result);
    return JSON.stringify(result).substring(0, 200);
  }

  return String(result).substring(0, 200);
}
