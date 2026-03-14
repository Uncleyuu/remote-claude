import fs from 'fs-extra';
import path from 'path';
import mime from 'mime-types';
import sharp from 'sharp';

export class FileReader {
  constructor() {
    // Define allowed base paths for security
    this.allowedPaths = new Set();
  }

  addAllowedPath(absolutePath) {
    this.allowedPaths.add(path.resolve(absolutePath));
  }

  async getFileTree(dirPath = '.') {
    try {
      const resolvedPath = path.resolve(dirPath);

      if (!this.isPathAllowed(resolvedPath)) {
        console.error(`[FileReader] Path not allowed: ${resolvedPath}`);
        console.error(`[FileReader] Allowed paths:`, Array.from(this.allowedPaths));
        throw new Error('Path not allowed');
      }

      const stat = await fs.stat(resolvedPath);

      if (!stat.isDirectory()) {
        return {
          name: path.basename(resolvedPath),
          path: resolvedPath,
          type: 'file'
        };
      }

      const entries = await fs.readdir(resolvedPath);

      // Filter out hidden files and node_modules first
      const filteredEntries = entries.filter(entry =>
        !entry.startsWith('.') && entry !== 'node_modules'
      );

      // Parallel stat all entries
      const results = await Promise.allSettled(
        filteredEntries.map(async (entry) => {
          const entryPath = path.join(resolvedPath, entry);
          try {
            const entryStat = await fs.stat(entryPath);
            return {
              name: entry,
              path: entryPath,
              type: entryStat.isDirectory() ? 'directory' : 'file',
              mimeType: entryStat.isDirectory() ? null : (mime.lookup(entry) || 'text/plain')
            };
          } catch (err) {
            return null; // Skip files we can't read
          }
        })
      );

      const tree = results
        .map(r => r.value)
        .filter(Boolean);

      // Sort: directories first, then files
      tree.sort((a, b) => {
        if (a.type === b.type) return a.name.localeCompare(b.name);
        return a.type === 'directory' ? -1 : 1;
      });

      return {
        name: path.basename(resolvedPath) || 'root',
        path: resolvedPath,
        type: 'directory',
        children: tree
      };

    } catch (err) {
      throw new Error(`Failed to read file tree: ${err.message}`);
    }
  }

  async getFileContent(filePath) {
    try {
      const resolvedPath = path.resolve(filePath);

      if (!this.isPathAllowed(resolvedPath)) {
        throw new Error('Path not allowed');
      }

      const stat = await fs.stat(resolvedPath);

      if (stat.isDirectory()) {
        throw new Error('Path is a directory');
      }

      const mimeType = mime.lookup(resolvedPath) || 'text/plain';
      const isImage = mimeType.startsWith('image/');

      // 图片文件：检查大小并压缩
      if (isImage) {
        const imageSizeLimit = 5 * 1024 * 1024; // 5MB

        if (stat.size > imageSizeLimit) {
          console.log(`[FileReader] Compressing image: ${(stat.size / 1024 / 1024).toFixed(1)}MB -> ...`);
          try {
            const compressed = await sharp(resolvedPath)
              .resize(1920, 1080, { fit: 'inside', withoutEnlargement: true })
              .jpeg({ quality: 80 })
              .toBuffer();

            const base64 = compressed.toString('base64');
            console.log(`[FileReader] Compressed to: ${(compressed.length / 1024 / 1024).toFixed(1)}MB`);

            return {
              path: resolvedPath,
              content: base64,
              mimeType: mimeType,
              size: stat.size,
              isBase64: true,
              compressed: true,
              originalSize: stat.size
            };
          } catch (compressErr) {
            console.error(`[FileReader] Compression failed: ${compressErr.message}`);
            // 压缩失败，尝试直接返回
          }
        } else {
          // 小图片直接返回 base64
          const buffer = await fs.readFile(resolvedPath);
          const base64 = buffer.toString('base64');
          return {
            path: resolvedPath,
            content: base64,
            mimeType: mimeType,
            size: stat.size,
            isBase64: true
          };
        }
      }

      // 文本文件：限制 50MB
      const maxSize = 50 * 1024 * 1024;
      if (stat.size > maxSize) {
        throw new Error(`File too large (${(stat.size / 1024 / 1024).toFixed(1)}MB, max 50MB)`);
      }

      const content = await fs.readFile(resolvedPath, 'utf-8');

      return {
        path: resolvedPath,
        content: content,
        mimeType: mimeType,
        size: stat.size
      };

    } catch (err) {
      throw new Error(`Failed to read file: ${err.message}`);
    }
  }

  isPathAllowed(targetPath) {
    const resolved = path.resolve(targetPath);

    // If no paths specified, allow current working directory
    if (this.allowedPaths.size === 0) {
      this.addAllowedPath(process.cwd());
    }

    for (const allowedPath of this.allowedPaths) {
      // Normalize paths for comparison (handle Windows drive letter casing)
      const normalizedResolved = resolved.toLowerCase();
      const normalizedAllowed = allowedPath.toLowerCase();

      // Check if resolved path starts with allowed path
      // Also ensure path boundary (e.g., E:\ shouldn't match E:\foo)
      if (normalizedResolved === normalizedAllowed ||
          normalizedResolved.startsWith(normalizedAllowed + path.sep)) {
        return true;
      }

      // Special case for drive root on Windows (e.g., E:\)
      if (normalizedAllowed.endsWith(':\\') &&
          normalizedResolved.startsWith(normalizedAllowed.replace(/:\\$/, ':'))) {
        return true;
      }
    }

    return false;
  }
}
