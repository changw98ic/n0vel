import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_loading_state.dart';
import '../../../app/widgets/desktop_status_modal.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../data/account_auth_service.dart';
import '../data/account_session_store.dart';
import '../domain/account_models.dart';

Future<void> showAccountAuthDialog(
  BuildContext context, {
  required AccountSessionStore sessionStore,
  VoidCallback? onSwitchConnectionMode,
}) => showDialog<void>(
  context: context,
  builder: (context) => _AccountAuthSheet(
    sessionStore: sessionStore,
    onSwitchConnectionMode: onSwitchConnectionMode,
  ),
);

enum _AccountAction { sendCode, submit, logout, refreshQuota }

class _AccountAuthSheet extends StatefulWidget {
  const _AccountAuthSheet({
    required this.sessionStore,
    required this.onSwitchConnectionMode,
  });

  final AccountSessionStore sessionStore;
  final VoidCallback? onSwitchConnectionMode;

  @override
  State<_AccountAuthSheet> createState() => _AccountAuthSheetState();
}

class _AccountAuthSheetState extends State<_AccountAuthSheet> {
  static const _verificationCooldown = Duration(seconds: 60);

  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _register = false;
  Future<void>? _operation;
  _AccountAction? _activeAction;
  Timer? _countdown;
  int _secondsLeft = 0;

  @override
  void dispose() {
    _countdown?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  void _run(_AccountAction action, Future<void> Function() operation) {
    final future = operation();
    setState(() {
      _operation = future;
      _activeAction = action;
    });
  }

  Widget _busyLabel(_AccountAction action, String label, bool busy) {
    if (!busy || _activeAction != action) {
      return Text(label);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppLoadingIndicator(
          variant: AppLoadingVariant.inline,
          size: 14,
          strokeWidth: 2,
        ),
        const SizedBox(width: AppDesignTokens.space8),
        Text(label),
      ],
    );
  }

  String _planLabel(String value) {
    final normalized = value.trim();
    return switch (normalized.toLowerCase()) {
      'free' => '免费版',
      _ => normalized,
    };
  }

  Future<void> _sendCode() async {
    await widget.sessionStore.sendCode(
      email: _email.text.trim(),
      purpose: _register ? 'register' : 'login',
    );
    if (!mounted) return;
    _countdown?.cancel();
    setState(() => _secondsLeft = _verificationCooldown.inSeconds);
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _secondsLeft = (_verificationCooldown.inSeconds - timer.tick).clamp(
          0,
          _verificationCooldown.inSeconds,
        );
      });
      if (_secondsLeft == 0) timer.cancel();
    });
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final store = widget.sessionStore;
    final email = _email.text.trim();
    final code = _code.text.trim();
    if (_register) {
      await store.register(email: email, code: code);
    } else {
      await store.login(email: email, codeOrPassword: code);
    }
    if (mounted) _code.clear();
    await store.refreshQuota();
  }

  Future<void> _logout() async {
    try {
      await widget.sessionStore.logout();
    } finally {
      if (mounted && !widget.sessionStore.isSignedIn) {
        _countdown?.cancel();
        setState(() {
          _secondsLeft = 0;
          _register = false;
          _email.clear();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.sessionStore;
    return ListenableBuilder(
      listenable: store,
      builder: (context, child) => FutureBuilder<void>(
        future: _operation ?? store.ready,
        builder: (context, operation) {
          final busy = operation.connectionState != ConnectionState.done;
          final state = store.snapshot;
          final error = operation.error;
          final message = error is AccountAuthException
              ? error.message
              : error != null
              ? '账号操作失败，请稍后重试。\n详情：$error'
              : state.lastError;
          final theme = Theme.of(context);
          final palette = desktopPalette(context);
          return DesktopModalDialog(
            title: 'n0vel 账号',
            width: DesktopLayoutTokens.settingsFormWidth,
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (store.isSignedIn)
                    _quota(context, state, busy)
                  else
                    _credentials(context, busy),
                  if (message != null && !busy) ...[
                    const SizedBox(height: AppDesignTokens.space12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.danger,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _credentials(BuildContext context, bool busy) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    return DefaultTabController(
      length: 2,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IgnorePointer(
              ignoring: busy,
              child: TabBar(
                labelColor: palette.foregroundPrimary,
                unselectedLabelColor: palette.foregroundMuted,
                indicatorColor: palette.accentPrimary,
                onTap: (index) {
                  if (_register == (index == 1)) return;
                  setState(() {
                    _register = index == 1;
                    _code.clear();
                    _operation = null;
                    _activeAction = null;
                  });
                },
                tabs: const [
                  Tab(text: '登录'),
                  Tab(text: '注册'),
                ],
              ),
            ),
            const SizedBox(height: AppDesignTokens.space20),
            TextFormField(
              controller: _email,
              enabled: !busy,
              decoration: const InputDecoration(labelText: '邮箱'),
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              onChanged: (_) => setState(() {}),
              validator: (value) => value!.trim().isEmpty ? '请输入邮箱。' : null,
            ),
            const SizedBox(height: AppDesignTokens.space12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _code,
                    enabled: !busy,
                    decoration: const InputDecoration(labelText: '验证码'),
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    onFieldSubmitted: (_) {
                      if (!busy) _run(_AccountAction.submit, _submit);
                    },
                    validator: (value) =>
                        value!.trim().isEmpty ? '请输入验证码。' : null,
                  ),
                ),
                const SizedBox(width: AppDesignTokens.space8),
                OutlinedButton(
                  onPressed:
                      busy || _secondsLeft > 0 || _email.text.trim().isEmpty
                      ? null
                      : () => _run(_AccountAction.sendCode, _sendCode),
                  child: _busyLabel(
                    _AccountAction.sendCode,
                    _secondsLeft > 0 ? '$_secondsLeft 秒后重发' : '发送验证码',
                    busy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppDesignTokens.space16),
            AppLoadingButton(
              onPressed: busy
                  ? null
                  : () => _run(_AccountAction.submit, _submit),
              isLoading: busy && _activeAction == _AccountAction.submit,
              child: Text(_register ? '注册账号' : '登录账号'),
            ),
            const SizedBox(height: AppDesignTokens.space12),
            Text(
              '项目正文仅存本地，账号仅用于领取免费 AI 额度',
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.foregroundMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quota(BuildContext context, AccountSessionSnapshot state, bool busy) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final user = state.user!;
    final quota = state.quota;
    final exhausted = state.status == AccountAuthStatus.quotaExhausted;
    final reset = state.quotaResetsAtIso ?? quota?.resetsAtIso;
    final switchMode = widget.onSwitchConnectionMode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: AppDesignTokens.space8,
          runSpacing: AppDesignTokens.space4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(user.email, style: theme.textTheme.titleSmall),
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.subtle,
                borderRadius: BorderRadius.circular(AppDesignTokens.radiusFull),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDesignTokens.space8,
                  vertical: AppDesignTokens.space4,
                ),
                child: Text(
                  _planLabel(quota?.plan ?? user.tier),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: palette.foregroundPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space16),
        if (exhausted) Text('免费 AI 额度已用完', style: theme.textTheme.titleSmall),
        if (quota != null) ...[
          Text('剩余次数 ${quota.remainingRequests} / ${quota.dailyLimit}'),
          const SizedBox(height: AppDesignTokens.space8),
          LinearProgressIndicator(
            value: quota.dailyLimit > 0
                ? (quota.remainingRequests / quota.dailyLimit).clamp(0, 1)
                : 0,
            semanticsLabel: '免费 AI 剩余次数',
            color: palette.accentPrimary,
            backgroundColor: palette.borderSubtle,
            borderRadius: BorderRadius.circular(AppDesignTokens.radiusFull),
          ),
        ] else if (!exhausted)
          Text(busy ? '正在读取额度…' : '额度暂不可用'),
        if (reset != null) ...[
          const SizedBox(height: AppDesignTokens.space8),
          Text(
            '重置时间 ${_formatReset(context, reset)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.foregroundMuted,
            ),
          ),
        ],
        const SizedBox(height: AppDesignTokens.space16),
        Wrap(
          spacing: AppDesignTokens.space8,
          runSpacing: AppDesignTokens.space8,
          children: [
            if (exhausted && switchMode != null)
              FilledButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  switchMode();
                },
                child: const Text('切换 AI 连接方式'),
              ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => _run(
                      _AccountAction.refreshQuota,
                      widget.sessionStore.refreshQuota,
                    ),
              child: _busyLabel(_AccountAction.refreshQuota, '刷新额度', busy),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => _run(_AccountAction.logout, _logout),
              child: _busyLabel(_AccountAction.logout, '退出登录', busy),
            ),
          ],
        ),
      ],
    );
  }

  String _formatReset(BuildContext context, String reset) {
    final date = DateTime.tryParse(reset)?.toLocal();
    if (date == null) return reset;
    final labels = MaterialLocalizations.of(context);
    final day = labels.formatCompactDate(date);
    final time = labels.formatTimeOfDay(TimeOfDay.fromDateTime(date));
    return '$day $time';
  }
}
