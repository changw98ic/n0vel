enum AcpAgent {
  agy('AGY', 'agy', ['acp', '--stdio', '--sandbox', '--disable-telemetry']),
  workBuddy('WorkBuddy', 'codebuddy', ['--acp']),
  deepSeekHarness('DeepSeek Harness', 'deepseek-harness', ['acp']),
  qoder('Qoder', 'qoder', ['--acp']),
  codex('Codex', 'codex-acp', []),
  claudeCode('Claude Code', 'claude-agent-acp', []),
  openCode('OpenCode', 'opencode', ['acp']),
  cursor('Cursor', 'cursor-agent', ['acp']);

  const AcpAgent(this.label, this.executable, this.arguments);

  final String label;
  final String executable;
  final List<String> arguments;

  String get loginGuidance => switch (this) {
    agy => '请先在终端运行 agy acp --login 完成登录',
    openCode => '请在终端运行 opencode auth login 完成登录',
    _ => '请先在 $label 中完成登录',
  };

  String get installGuidance {
    final tool = switch (this) {
      claudeCode =>
        'Claude Code 的 ACP 适配器 @agentclientprotocol/claude-agent-acp',
      codex => 'Codex 的 ACP 适配器 @agentclientprotocol/codex-acp',
      _ => '$executable（$label 的命令行工具）',
    };
    return '找不到 $executable。请安装 $tool，将 $executable 加入 PATH，或填写可执行文件的完整路径。';
  }
}
