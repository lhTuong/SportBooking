import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../config/api_config.dart';
import 'api_client.dart';

class GoogleAuthPayload {
  final String tokenId;
  final String email;
  final String? displayName;
  final String? photoUrl;

  const GoogleAuthPayload({
    required this.tokenId,
    required this.email,
    this.displayName,
    this.photoUrl,
  });
}

class GoogleAuthService {
  static bool _initialized = false;

  static Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(
      clientId: kIsWeb ? ApiConfig.googleClientId : null,
      serverClientId: kIsWeb ? null : ApiConfig.googleClientId,
    );
    _initialized = true;
  }

  static Future<GoogleAuthPayload?> signIn() async {
    try {
      await _ensureInitialized();

      GoogleSignInAccount? account;
      if (GoogleSignIn.instance.supportsAuthenticate()) {
        account = await GoogleSignIn.instance.authenticate(
          scopeHint: const ['email', 'profile'],
        );
      } else {
        account = await GoogleSignIn.instance.attemptLightweightAuthentication();
        if (account == null) {
          throw const ApiException(
            'Trình duyệt hiện chưa hỗ trợ đăng nhập Google tự động. Vui lòng dùng nút Google trên bản Web (http://localhost:5173) hoặc chạy trên Android.',
          );
        }
      }

      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const ApiException(
          'Không lấy được Google ID Token. Kiểm tra cấu hình OAuth Client ID / SHA-1 trên Google Cloud Console.',
        );
      }

      return GoogleAuthPayload(
        tokenId: idToken,
        email: account.email,
        displayName: account.displayName,
        photoUrl: account.photoUrl,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null;
      }
      throw ApiException(
        'Đăng nhập Google thất bại (${e.code.name}): ${e.description ?? "Kiểm tra tài khoản Google trên máy ảo và cấu hình SHA-1 OAuth."}',
      );
    }
  }

  static Future<void> signOut() async {
    if (!_initialized) return;
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Ignore sign-out errors on cleanup
    }
  }
}
