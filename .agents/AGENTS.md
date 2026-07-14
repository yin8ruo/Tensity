# Tensity Project Agent Rules

## 工作流与文档规范 (Workflow and Documentation Guidelines)
从 2026 年 7 月起，对于本项目的任何更新与迭代，必须严格遵守以下工作流：
1. **任务后文档整理 (Post-task Documentation)**：
   每次完成一个功能开发或 Bug 修复后，必须主动整理/更新项目交接文档（通常位于项目根目录的 `docs/` 或使用 Artifact）。
   文档必须包含：
   - 本次工作的内容摘要。
   - 注意事项（踩过的坑、兼容性问题等）。
   - 未来交接时必须知道的代码逻辑变动。
2. **定期自我审查 (Periodic Self-Audit)**：
   每隔一段时间（或在执行重大重构前后），主动对核心代码（特别是 Rust FFT 解析算法、FFI 接口定义以及 Flutter UI/状态管理）进行自我审查（Self-Audit）。
   - 检查是否有内存泄漏风险（比如 FFmpeg 临时文件清理是否彻底）。
   - 检查 Flutter 状态更新是否有遗漏（如 `setState` 调用位置）。
   - 检查 Rust 层的异常捕获与容错处理。
   审查结果需同步记录在交接文档中。
