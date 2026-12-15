import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/brand_mark.dart';
import '../../../shared/widgets/figma_icon.dart';

import 'online_auth.dart';

class OnlineCredentialsScreen extends StatefulWidget {
  const OnlineCredentialsScreen({
    super.key,
    required this.auth,
    required this.recovering,
    required this.authNotice,
    required this.onRecovered,
  });

  final OnlineAuth auth;
  final bool recovering;
  final String? authNotice;
  final VoidCallback onRecovered;

  @override
  State<OnlineCredentialsScreen> createState() =>
      _OnlineCredentialsScreenState();
}

class _OnlineCredentialsScreenState extends State<OnlineCredentialsScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false;
  bool register = false;
  String? notice;

  @override
  void didUpdateWidget(covariant OnlineCredentialsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recovering != oldWidget.recovering) {
      password.clear();
      notice = null;
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => notice = onlineError(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _submit() {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    _run(() async {
      if (widget.recovering) {
        await widget.auth.updatePassword(password.text);
        if (mounted) widget.onRecovered();
      } else if (register) {
        final result = await widget.auth.signUp(
          email.text.trim(),
          password.text,
        );
        if (mounted && result.session == null) {
          password.clear();
          setState(() => notice = 'Mở email xác nhận để hoàn tất đăng ký.');
        }
      } else {
        await widget.auth.signIn(email.text.trim(), password.text);
      }
    });
  }

  void _resetPassword() {
    final address = email.text.trim();
    if (!address.contains('@')) {
      setState(() => notice = 'Nhập email để nhận liên kết đặt lại mật khẩu.');
      return;
    }
    FocusScope.of(context).unfocus();
    _run(() async {
      await widget.auth.reset(address);
      if (mounted) {
        setState(() {
          notice =
              'Nếu email đã đăng ký, hãy kiểm tra hộp thư để đặt lại mật khẩu.';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.hanyu;
    final recovery = widget.recovering;
    final newPassword = recovery || register;
    final title = recovery
        ? 'Đặt mật khẩu mới'
        : (register ? 'Đăng ký' : 'Đăng nhập');
    final subtitle = recovery
        ? 'Đặt mật khẩu mới để tiếp tục học.'
        : (register
              ? 'Lưu tiến độ và ôn từ theo lịch của bạn.'
              : 'Tiếp tục bài học và ôn từ đúng lịch.');
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: colors.control),
    );
    final outline = OutlinedButton.styleFrom(
      backgroundColor: colors.surface,
      foregroundColor: colors.ink,
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide(color: colors.control),
    );
    final link = TextButton.styleFrom(minimumSize: const Size(48, 48));
    return Scaffold(
      backgroundColor: colors.page,
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                child: Form(
                  key: form,
                  child: Theme(
                    data: theme.copyWith(
                      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                        filled: true,
                        fillColor: colors.surface,
                        border: inputBorder,
                        enabledBorder: inputBorder,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _AuthIntro(title: title, subtitle: subtitle),
                        const SizedBox(height: 8),
                        if (!recovery) ...[
                          _FieldLabel('Email'),
                          Semantics(
                            label: 'Email',
                            child: TextFormField(
                              controller: email,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                hintText: 'email@example.com',
                              ),
                              validator: (_) => email.text.trim().contains('@')
                                  ? null
                                  : 'Nhập email hợp lệ.',
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        _FieldLabel(recovery ? 'Mật khẩu mới' : 'Mật khẩu'),
                        Semantics(
                          label: recovery ? 'Mật khẩu mới' : 'Mật khẩu',
                          child: TextFormField(
                            controller: password,
                            obscureText: true,
                            textInputAction: TextInputAction.done,
                            autofillHints: [
                              newPassword
                                  ? AutofillHints.newPassword
                                  : AutofillHints.password,
                            ],
                            decoration: InputDecoration(
                              hintText: newPassword
                                  ? 'Ít nhất 8 ký tự'
                                  : 'Nhập mật khẩu của bạn',
                            ),
                            onFieldSubmitted: (_) => _submit(),
                            validator: (value) =>
                                (value?.length ?? 0) < (newPassword ? 8 : 1)
                                ? (newPassword
                                      ? 'Dùng ít nhất 8 ký tự.'
                                      : 'Nhập mật khẩu.')
                                : null,
                          ),
                        ),
                        if (!newPassword)
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              style: link,
                              onPressed: busy ? null : _resetPassword,
                              child: const Text('Quên mật khẩu?'),
                            ),
                          ),
                        const SizedBox(height: 8),
                        if (notice ?? widget.authNotice
                            case final String message)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(message),
                            ),
                          ),
                        FilledButton(
                          onPressed: busy ? null : _submit,
                          child: Text(busy ? 'Đang xử lý…' : title),
                        ),
                        if (!recovery) ...[
                          const SizedBox(height: 6),
                          Text(
                            'hoặc',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.muted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          OutlinedButton(
                            style: outline,
                            onPressed: busy
                                ? null
                                : () => _run(widget.auth.google),
                            child: const Row(
                              children: [
                                FigmaIcon(FigmaGlyph.google, size: 20),
                                Expanded(
                                  child: Text(
                                    'Tiếp tục với Google',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                SizedBox(width: 20),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          OutlinedButton(
                            style: outline,
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    register = !register;
                                    notice = null;
                                  }),
                            child: Text(
                              register
                                  ? 'Đã có tài khoản? Đăng nhập'
                                  : 'Tạo tài khoản',
                            ),
                          ),
                        ] else
                          TextButton(
                            style: link,
                            onPressed: busy
                                ? null
                                : () => _run(widget.auth.signOut),
                            child: const Text('Hủy và quay lại đăng nhập'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthIntro extends StatelessWidget {
  const _AuthIntro({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.hanyu;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: 38,
                    child: FittedBox(child: BrandMark()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Hanyu AI',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.ink,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: colors.heading,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.ink,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    ),
  );
}
