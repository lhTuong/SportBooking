import '../models/sport_models.dart';
import 'api_client.dart';

class LoginResult {
  final bool requires2FA;
  final String? email;
  final String? token;

  const LoginResult({
    this.requires2FA = false,
    this.email,
    this.token,
  });
}

class SportBookApi {
  final ApiClient client;

  SportBookApi(this.client);

  // ==================== AUTH ====================

  Future<LoginResult> login(String email, String password) async {
    final data = await client.post(
      '/Auth/login',
      body: {'email': email.trim(), 'password': password},
      retryAuth: false,
    );

    if (data is Map<String, dynamic>) {
      if (data['requires2FA'] == true) {
        return LoginResult(
          requires2FA: true,
          email: (data['email'] ?? email).toString(),
        );
      }
      final token = data['token']?.toString();
      if (token != null && token.isNotEmpty) {
        await client.saveSession(
          token: token,
          refreshToken: data['refreshToken']?.toString(),
          email: email.trim(),
        );
        return LoginResult(token: token, email: email.trim());
      }
    }
    throw const ApiException('Phản hồi đăng nhập không hợp lệ.');
  }

  Future<void> login2FA(String email, String code) async {
    final data = await client.post(
      '/Auth/login-2fa',
      body: {'email': email.trim(), 'code': code.trim()},
      retryAuth: false,
    );
    if (data is Map<String, dynamic> && data['token'] != null) {
      await client.saveSession(
        token: data['token'].toString(),
        refreshToken: data['refreshToken']?.toString(),
        email: email.trim(),
      );
      return;
    }
    throw const ApiException('Mã xác thực 2FA không hợp lệ.');
  }

  Future<String> register({
    required String fullName,
    required String email,
    required String password,
    String? phoneNumber,
  }) async {
    final data = await client.post(
      '/Auth/register',
      body: {
        'fullName': fullName.trim(),
        'email': email.trim(),
        'password': password,
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
          'phoneNumber': phoneNumber.trim(),
      },
      retryAuth: false,
    );
    if (data is Map<String, dynamic>) {
      if (data['success'] == false) {
        throw ApiException(
          (data['message'] ?? 'Đăng ký thất bại.').toString(),
        );
      }
      return (data['message'] ?? 'Đăng ký thành công!').toString();
    }
    return 'Đăng ký thành công!';
  }

  Future<void> forgotPassword(String email) async {
    await client.post(
      '/Auth/forgot-password',
      body: {'email': email.trim()},
      retryAuth: false,
    );
  }

  Future<LoginResult> googleLogin({
    required String tokenId,
    String? email,
    String? name,
    String? picture,
  }) async {
    final data = await client.post(
      '/Auth/google-login',
      body: {
        'TokenId': tokenId,
        if (email != null && email.isNotEmpty) 'email': email,
        if (name != null && name.isNotEmpty) 'name': name,
        if (picture != null && picture.isNotEmpty) 'picture': picture,
      },
      retryAuth: false,
    );
    if (data is Map<String, dynamic>) {
      if (data['requires2FA'] == true) {
        return LoginResult(
          requires2FA: true,
          email: (data['email'] ?? email ?? '').toString(),
        );
      }
      final token = data['token']?.toString();
      if (token != null && token.isNotEmpty) {
        await client.saveSession(
          token: token,
          refreshToken: data['refreshToken']?.toString(),
          email: (email ?? '').trim(),
        );
        return LoginResult(token: token, email: email);
      }
    }
    throw const ApiException('Phản hồi đăng nhập Google không hợp lệ.');
  }

  Future<TwoFASetupModel> enable2FA() async {
    final data = await client.post('/Auth/enable-2fa');
    if (data is Map<String, dynamic>) {
      return TwoFASetupModel.fromJson(data);
    }
    throw const ApiException('Không thể khởi tạo mã QR xác thực 2 lớp.');
  }

  Future<String> verify2FASetup(String code) async {
    final data = await client.post(
      '/Auth/verify-2fa-setup',
      body: {'code': code.trim()},
    );
    if (data is Map<String, dynamic>) {
      if (data['success'] == false) {
        throw ApiException(
          (data['message'] ?? 'Mã xác thực 2FA không hợp lệ.').toString(),
        );
      }
      return (data['message'] ?? 'Bật bảo mật 2 lớp (2FA) thành công!')
          .toString();
    }
    return 'Bật bảo mật 2 lớp (2FA) thành công!';
  }

  Future<String> disable2FA(String code) async {
    final data = await client.post(
      '/Auth/disable-2fa',
      body: {'code': code.trim()},
    );
    if (data is Map<String, dynamic>) {
      if (data['success'] == false) {
        throw ApiException(
          (data['message'] ?? 'Mã xác thực 2FA không hợp lệ.').toString(),
        );
      }
      return (data['message'] ?? 'Đã tắt bảo mật 2 lớp (2FA).').toString();
    }
    return 'Đã tắt bảo mật 2 lớp (2FA).';
  }

  Future<void> logout() => client.clearSession();

  // ==================== FIELDS & CATEGORIES ====================

  Future<List<CategoryModel>> getCategories() async {
    final data = await client.get('/Categories');
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(CategoryModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<List<SportFieldModel>> getFields() async {
    final data = await client.get('/Fields');
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(SportFieldModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<SportFieldModel> getFieldDetail(int fieldId) async {
    final data = await client.get('/Fields/$fieldId');
    if (data is Map<String, dynamic>) {
      return SportFieldModel.fromJson(data);
    }
    throw const ApiException('Không tìm thấy thông tin sân.');
  }

  // ==================== BOOKINGS & PAYMENTS ====================

  Future<List<BookedSlotModel>> getAvailableSlots({
    required int fieldId,
    required String dateIso, // YYYY-MM-DD
  }) async {
    final data = await client.get(
      '/Bookings/available-slots',
      queryParams: {
        'fieldId': fieldId.toString(),
        'date': dateIso,
      },
    );
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(BookedSlotModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<BookingRecord> createBooking({
    required int subCourtId,
    required String bookingDateIso,
    required String startTime, // HH:mm:ss
    required String endTime, // HH:mm:ss
    required String paymentMethod, // "MoMo" or "AtField"
    List<SportFieldModel> knownFields = const [],
  }) async {
    final data = await client.post(
      '/Bookings',
      body: {
        'subCourtId': subCourtId,
        'bookingDate': bookingDateIso,
        'startTime': startTime,
        'endTime': endTime,
        'paymentMethod': paymentMethod,
      },
    );
    if (data is Map<String, dynamic>) {
      return BookingRecord.fromJson(data, knownFields: knownFields);
    }
    throw const ApiException('Không thể tạo lịch đặt sân.');
  }

  Future<String?> createMomoPaymentUrl(int bookingId) async {
    final data = await client.post('/Payments/create-url/$bookingId');
    if (data is Map<String, dynamic>) {
      return data['payUrl']?.toString();
    }
    return null;
  }

  Future<List<BookingRecord>> getMyBookings({
    List<SportFieldModel> knownFields = const [],
  }) async {
    final data = await client.get('/Bookings/my-bookings');
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map((e) => BookingRecord.fromJson(e, knownFields: knownFields))
          .toList();
    }
    return const [];
  }

  Future<void> cancelBooking(int bookingId) async {
    await client.put('/Bookings/$bookingId/cancel');
  }

  // ==================== REVIEWS ====================

  Future<List<ReviewModel>> getFieldReviews(int fieldId) async {
    final data = await client.get('/Reviews/field/$fieldId');
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(ReviewModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<ReviewModel> createReview({
    required int fieldId,
    required int rating,
    required String comment,
  }) async {
    final data = await client.post(
      '/Reviews',
      body: {
        'fieldId': fieldId,
        'rating': rating,
        'comment': comment.trim(),
      },
    );
    if (data is Map<String, dynamic>) {
      return ReviewModel.fromJson(data);
    }
    throw const ApiException('Không thể gửi đánh giá.');
  }

  // ==================== AI CONSULTANT ====================

  Future<String> chatWithAi(String message) async {
    final data = await client.post(
      '/AI/chat',
      body: {'message': message.trim()},
      timeout: const Duration(seconds: 75),
    );
    if (data is Map<String, dynamic>) {
      return (data['reply'] ?? data['response'] ?? 'Không có phản hồi từ AI.')
          .toString();
    }
    return 'Không có phản hồi từ AI.';
  }

  Future<String> getWeatherAdvice(
    String location, {
    String? sportType,
    String? dateIso,
    String? startTime,
    String? availableSlots,
  }) async {
    final params = <String, String>{
      'location': location,
      if (sportType != null && sportType.trim().isNotEmpty)
        'sportType': sportType.trim(),
      if (dateIso != null && dateIso.trim().isNotEmpty)
        'date': dateIso.trim(),
      if (startTime != null && startTime.trim().isNotEmpty)
        'startTime': startTime.trim(),
      if (availableSlots != null && availableSlots.trim().isNotEmpty)
        'availableSlots': availableSlots.trim(),
    };
    final data = await client.get(
      '/AI/advice',
      queryParams: params,
    );
    if (data is Map<String, dynamic>) {
      return (data['advice'] ?? '').toString();
    }
    return '';
  }

  // ==================== USER PROFILE ====================

  Future<UserProfileModel> getProfile() async {
    final data = await client.get('/Users/profile');
    if (data is Map<String, dynamic>) {
      return UserProfileModel.fromJson(data);
    }
    throw const ApiException('Không thể tải thông tin hồ sơ.');
  }

  Future<void> updateProfile({
    required String fullName,
    String? phoneNumber,
    String? address,
  }) async {
    await client.sendMultipart(
      'PUT',
      '/Users/profile',
      fields: {
        'fullName': fullName.trim(),
        if (phoneNumber != null) 'phoneNumber': phoneNumber.trim(),
        if (address != null) 'address': address.trim(),
      },
    );
  }

  // ==================== NOTIFICATIONS ====================

  Future<List<NotificationModel>> getNotifications() async {
    final data = await client.get('/Notifications');
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(NotificationModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<void> markNotificationRead(int id) async {
    await client.put('/Notifications/$id/read');
  }

  // ==================== INCIDENTS ====================

  Future<List<IncidentModel>> getMyIncidents() async {
    final data = await client.get('/Incidents/my-incidents');
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(IncidentModel.fromJson)
          .toList();
    }
    return const [];
  }

  Future<void> createIncident({
    required String title,
    required String description,
  }) async {
    await client.sendMultipart(
      'POST',
      '/Incidents',
      fields: {
        'title': title.trim(),
        'description': description.trim(),
      },
    );
  }
}
