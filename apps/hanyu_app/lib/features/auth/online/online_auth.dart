import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/learner_api.dart';
import '../../extended_learning/online/online_reminder_notifications.dart';

const mobileAuthCallback = 'com.hanyuai.app://auth-callback/';

class OnlineConfiguration {
  const OnlineConfiguration({
    required this.api,
    required this.supabase,
    required this.publishableKey,
    required this.redirect,
  });

  final Uri api;
  final Uri supabase;
  final String publishableKey;
  final String redirect;

  static OnlineConfiguration? fromEnvironment() {
    const api = String.fromEnvironment('HANYU_API_ORIGIN');
    const supabase = String.fromEnvironment('SUPABASE_URL');
    const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    const webRedirect = String.fromEnvironment('HANYU_AUTH_REDIRECT');
    final apiUri = _origin(api, allowLocal: true);
    final supabaseUri = _origin(supabase);
    final redirect = kIsWeb
        ? (webRedirect.isEmpty ? '${Uri.base.origin}/' : webRedirect)
        : mobileAuthCallback;
    final redirectUri = Uri.tryParse(redirect);
    if (apiUri == null ||
        supabaseUri == null ||
        !key.startsWith('sb_publishable_') ||
        redirectUri == null ||
        (kIsWeb &&
            (!redirectUri.hasAuthority ||
                (!['http', 'https'].contains(redirectUri.scheme)) ||
                redirectUri.origin != Uri.base.origin))) {
      return null;
    }
    return OnlineConfiguration(
      api: apiUri,
      supabase: supabaseUri,
      publishableKey: key,
      redirect: redirect,
    );
  }

  static Uri? _origin(String value, {bool allowLocal = false}) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    if (uri.scheme == 'https' ||
        (allowLocal &&
            uri.scheme == 'http' &&
            const ['localhost', '127.0.0.1', '::1'].contains(uri.host))) {
      return uri;
    }
    return null;
  }
}

class OnlineAuth {
  OnlineAuth(this.auth, this.redirect);

  final GoTrueClient auth;
  final String redirect;
  Future<String?>? _refresh;

  Future<T> _run<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on AuthException catch (error) {
      final message = switch (error.code) {
        'invalid_credentials' => 'Email hoặc mật khẩu chưa đúng.',
        'email_not_confirmed' => 'Hãy xác nhận email trước khi đăng nhập.',
        'weak_password' => 'Mật khẩu chưa đáp ứng yêu cầu.',
        _ => 'Không hoàn tất được xác thực. Kiểm tra email hoặc thử lại.',
      };
      throw LearnerApiError(error.code ?? 'AUTH_ERROR', message);
    }
  }

  Future<AuthResponse> signIn(String email, String password) =>
      _run(() => auth.signInWithPassword(email: email, password: password));

  Future<AuthResponse> signUp(String email, String password) => _run(
    () => auth.signUp(
      email: email,
      password: password,
      emailRedirectTo: redirect,
    ),
  );

  Future<void> google() => _run(() async {
    final opened = await auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirect,
      authScreenLaunchMode: kIsWeb
          ? LaunchMode.platformDefault
          : LaunchMode.externalApplication,
    );
    if (!opened) {
      throw const LearnerApiError(
        'OAUTH_UNAVAILABLE',
        'Không mở được cửa sổ Google.',
      );
    }
  });

  Future<void> reset(String email) =>
      _run(() => auth.resetPasswordForEmail(email, redirectTo: redirect));

  Future<UserResponse> updatePassword(String password) =>
      _run(() => auth.updateUser(UserAttributes(password: password)));

  Future<void> signOut() async {
    await _run(() => auth.signOut(scope: SignOutScope.local));
    try {
      await LearnerReminderNotifications.clear();
    } catch (_) {
      // A device notification failure must not undo the server sign-out.
    }
  }

  String? tokenFor(String userId) {
    final session = auth.currentSession;
    return session?.user.id == userId ? session?.accessToken : null;
  }

  Future<String?> refreshFor(String userId, String rejected) async {
    final current = tokenFor(userId);
    if (current == null || current != rejected) return current;
    final pending = _refresh ??= _run(
      () async => (await auth.refreshSession()).session?.accessToken,
    );
    try {
      final refreshed = await pending;
      return tokenFor(userId) == refreshed ? refreshed : null;
    } on LearnerApiError {
      return null;
    } finally {
      if (identical(_refresh, pending)) _refresh = null;
    }
  }
}
