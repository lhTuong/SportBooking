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
      debugPrint(
        'GoogleSignInException: code=${e.code.name}, '
        'description=${e.description}, details=${e.details}',
      );

      final desc = (e.description ?? '').trim();
      final lowerDesc = desc.toLowerCase();
      final isConfigOrReauthError = lowerDesc.contains('28444') ||
          lowerDesc.contains('[16]') ||
          lowerDesc.contains('reauth') ||
          lowerDesc.contains('developer') ||
          lowerDesc.contains('authorized') ||
          lowerDesc.contains('config') ||
          lowerDesc.contains('sha') ||
          lowerDesc.contains('credential') ||
          lowerDesc.contains('token');
      final isExplicitUserCancel = desc.isEmpty ||
          ((lowerDesc.contains('cancel') || lowerDesc.contains('dismiss')) &&
              !isConfigOrReauthError);

      if (e.code == GoogleSignInExceptionCode.canceled && isExplicitUserCancel) {
        return null;
      }

      if (isConfigOrReauthError) {
        throw ApiException(
          'Google OAuth trên Android chưa được cấp quyền ($desc). '
          'Cần thêm Android OAuth Client ID cho package "com.sportbook.sportbook_mobile" '
          'cùng mã SHA-1 debug của máy vào Google Cloud Console.',
        );
      }

      throw ApiException(
        'Đăng nhập Google thất bại (${e.code.name})${desc.isNotEmpty ? ": $desc" : ""}. '
        'Hãy kiểm tra tài khoản Google trên máy ảo và cấu hình SHA-1 OAuth.',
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
