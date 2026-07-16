import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class UpdateService {
  static const String currentVersion = "1.0.2";
  static const String repoUrl = "https://github.com/yin8ruo/Tensity";

  static Future<void> checkForUpdates(BuildContext context, {bool silent = false}) async {
    try {
      final client = HttpClient();
      // Set user-agent header to avoid GitHub API block
      final request = await client.getUrl(Uri.parse("https://api.github.com/repos/yin8ruo/Tensity/releases/latest"));
      request.headers.set(HttpHeaders.userAgentHeader, "TensityApp");
      final response = await request.close();
      
      if (response.statusCode == 200) {
        final bodyString = await response.transform(utf8.decoder).join();
        final json = jsonDecode(bodyString);
        final String tagName = json['tag_name'] ?? "";
        final String body = json['body'] ?? "";
        final String htmlUrl = json['html_url'] ?? repoUrl;

        String latestVer = tagName.startsWith('v') ? tagName.substring(1) : tagName;
        if (latestVer.isNotEmpty && _isNewer(latestVer, currentVersion)) {
          if (context.mounted) {
            _showUpdateDialog(context, latestVer, body, htmlUrl);
          }
        } else if (!silent) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text("当前已是最新版本 (v1.0.2)")),
            );
          }
        }
      } else {
        if (!silent && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("检查更新失败: HTTP ${response.statusCode}")),
          );
        }
      }
    } on SocketException catch (_) {
      if (!silent && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("网络连接失败，请检查网络或是否开启了代理。")),
        );
      }
    } catch (e) {
      if (!silent && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("检查更新出错: $e")),
        );
      }
    }
  }

  static bool _isNewer(String latest, String current) {
    try {
      List<int> latestParts = latest.split('.').map(int.parse).toList();
      List<int> currentParts = current.split('.').map(int.parse).toList();
      for (int i = 0; i < latestParts.length && i < currentParts.length; i++) {
        if (latestParts[i] > currentParts[i]) return true;
        if (latestParts[i] < currentParts[i]) return false;
      }
      return latestParts.length > currentParts.length;
    } catch (_) {
      return latest != current;
    }
  }

  static void _showUpdateDialog(BuildContext context, String latestVersion, String changelog, String downloadUrl) {
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF14182E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFF00F2FE), width: 1.5),
          ),
          title: Row(
            children: [
              const Icon(Icons.system_update, color: Color(0xFF00F2FE)),
              const SizedBox(width: 10),
              Text(
                "检测到新版本 v$latestVersion",
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "更新日志:",
                style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 150),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    changelog.isNotEmpty ? changelog : "优化算法，提升测量稳定性。",
                    style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                "安装包将从 GitHub Release 下载，如无法直接打开，可复制链接至浏览器下载。",
                style: TextStyle(color: Colors.white30, fontSize: 10),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text("暂不更新", style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00F2FE),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: "$repoUrl/releases/latest"));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("GitHub 下载链接已复制到剪贴板！")),
                );
                Navigator.of(ctx).pop();
              },
              child: const Text("复制下载链接", style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }
}
