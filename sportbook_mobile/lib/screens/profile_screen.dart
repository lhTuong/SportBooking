import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../models/sport_models.dart';
import '../services/api_client.dart';
import '../services/sportbook_api.dart';
import '../theme/app_theme.dart';

class ProfileScreen extends StatelessWidget {
  final SportBookApi api;
  final UserProfileModel? profile;
  final bool isLoggedIn;
  final int totalBookings;
  final Future<void> Function() onRefreshAll;
  final VoidCallback onLogout;
  final VoidCallback onRequireLogin;

  const ProfileScreen({
    super.key,
    required this.api,
    required this.profile,
    required this.isLoggedIn,
    required this.totalBookings,
    required this.onRefreshAll,
    required this.onLogout,
    required this.onRequireLogin,
  });

  Future<void> _showEditProfileDialog(BuildContext context) async {
    final nameCtrl = TextEditingController(text: profile?.fullName ?? '');
    final phoneCtrl = TextEditingController(text: profile?.phoneNumber ?? '');
    final addressCtrl = TextEditingController(text: profile?.address ?? '');
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Chỉnh sửa thông tin cá nhân'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Họ và tên'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Số điện thoại'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'Địa chỉ'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await api.updateProfile(
                          fullName: nameCtrl.text,
                          phoneNumber: phoneCtrl.text,
                          address: addressCtrl.text,
                        );
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        await onRefreshAll();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Cập nhật hồ sơ thành công!')),
                        );
                      } on ApiException catch (e) {
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(e.message)),
                        );
                      }
                    },
              child: Text(saving ? 'Đang lưu...' : 'Lưu thay đổi'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    phoneCtrl.dispose();
    addressCtrl.dispose();
  }

  Uint8List? _decodeDataUri(String dataUri) {
    final trimmed = dataUri.trim();
    if (trimmed.isEmpty) return null;
    final commaIdx = trimmed.indexOf(',');
    final rawBase64 = commaIdx >= 0 ? trimmed.substring(commaIdx + 1) : trimmed;
    try {
      return base64Decode(rawBase64);
    } catch (_) {
      return null;
    }
  }

  Future<void> _show2FASetupDialog(BuildContext context) async {
    final codeCtrl = TextEditingController();
    TwoFASetupModel? setup;
    String? dialogError;
    bool loading = true;
    bool startedFetch = false;
    bool verifying = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (!startedFetch) {
            startedFetch = true;
            api.enable2FA().then((res) {
              if (!ctx.mounted) return;
              setDialogState(() {
                setup = res;
                loading = false;
              });
            }).catchError((Object e) {
              if (!ctx.mounted) return;
              setDialogState(() {
                loading = false;
                dialogError = e is ApiException
                    ? e.message
                    : 'Không thể khởi tạo mã QR 2FA.';
              });
            });
          }

          final qrBytes = setup != null
              ? _decodeDataUri(setup!.qrCodeSetupImageUrl)
              : null;

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.verified_user_rounded, color: AppColors.primaryDark),
                SizedBox(width: 8),
                Expanded(child: Text('Thiết lập Xác thực 2 lớp')),
              ],
            ),
            content: SingleChildScrollView(
              child: loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: AppColors.primary),
                          SizedBox(height: 12),
                          Text('Đang tạo mã QR bảo mật...'),
                        ],
                      ),
                    )
                  : setup == null
                      ? Text(
                          dialogError ?? 'Không thể tải cấu hình 2FA.',
                          style: const TextStyle(color: AppColors.error),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              '1. Mở ứng dụng Google Authenticator hoặc Authy trên điện thoại.',
                              style: TextStyle(fontSize: 13),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              '2. Quét mã QR bên dưới hoặc nhập khóa thủ công:',
                              style: TextStyle(fontSize: 13),
                            ),
                            const SizedBox(height: 12),
                            if (qrBytes != null)
                              Center(
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Image.memory(
                                    qrBytes,
                                    width: 190,
                                    height: 190,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.background,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: SelectableText(
                                      setup!.manualEntryKey,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.2,
                                        color: AppColors.secondary,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Sao chép khóa',
                                    icon: const Icon(
                                      Icons.copy_rounded,
                                      size: 18,
                                      color: AppColors.primaryDark,
                                    ),
                                    onPressed: () async {
                                      await Clipboard.setData(
                                        ClipboardData(
                                          text: setup!.manualEntryKey,
                                        ),
                                      );
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Đã sao chép khóa bí mật 2FA.',
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              '3. Nhập mã OTP 6 số để kích hoạt:',
                              style: TextStyle(fontSize: 13),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: codeCtrl,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              textAlign: TextAlign.center,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 6,
                              ),
                              decoration: InputDecoration(
                                hintText: '123456',
                                errorText: dialogError,
                              ),
                            ),
                          ],
                        ),
            ),
            actions: [
              TextButton(
                onPressed: verifying ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Hủy'),
              ),
              if (setup != null)
                ElevatedButton(
                  onPressed: verifying
                      ? null
                      : () async {
                          final code = codeCtrl.text.trim();
                          if (code.length != 6) {
                            setDialogState(
                              () => dialogError =
                                  'Vui lòng nhập đủ 6 chữ số OTP.',
                            );
                            return;
                          }
                          setDialogState(() {
                            verifying = true;
                            dialogError = null;
                          });
                          try {
                            await api.verify2FASetup(code);
                            if (!ctx.mounted) return;
                            Navigator.of(ctx).pop();
                            await onRefreshAll();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Bật bảo mật 2 lớp (2FA) thành công!',
                                ),
                              ),
                            );
                          } on ApiException catch (e) {
                            setDialogState(() {
                              verifying = false;
                              dialogError = e.message;
                            });
                          }
                        },
                  child: Text(verifying ? 'Đang xác nhận...' : 'Xác nhận bật 2FA'),
                ),
            ],
          );
        },
      ),
    );

    codeCtrl.dispose();
  }

  Future<void> _showDisable2FADialog(BuildContext context) async {
    final codeCtrl = TextEditingController();
    String? dialogError;
    bool submitting = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.shield_outlined, color: AppColors.error),
              SizedBox(width: 8),
              Expanded(child: Text('Tắt Xác thực 2 lớp (2FA)')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Nhập mã OTP 6 số từ Google Authenticator để xác nhận tắt bảo mật 2 lớp:',
                style: TextStyle(fontSize: 13.5),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 6,
                ),
                decoration: InputDecoration(
                  hintText: '123456',
                  errorText: dialogError,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
              ),
              onPressed: submitting
                  ? null
                  : () async {
                      final code = codeCtrl.text.trim();
                      if (code.length != 6) {
                        setDialogState(
                          () => dialogError = 'Vui lòng nhập đủ 6 chữ số OTP.',
                        );
                        return;
                      }
                      setDialogState(() {
                        submitting = true;
                        dialogError = null;
                      });
                      try {
                        await api.disable2FA(code);
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        await onRefreshAll();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Đã tắt bảo mật 2 lớp (2FA).'),
                          ),
                        );
                      } on ApiException catch (e) {
                        setDialogState(() {
                          submitting = false;
                          dialogError = e.message;
                        });
                      }
                    },
              child: Text(submitting ? 'Đang xử lý...' : 'Xác nhận tắt'),
            ),
          ],
        ),
      ),
    );

    codeCtrl.dispose();
  }

  Future<void> _showIncidentsSheet(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    List<IncidentModel> incidents = [];
    bool loading = true;
    bool submitting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          if (loading) {
            loading = false;
            api.getMyIncidents().then((list) {
              if (ctx.mounted) {
                setSheetState(() => incidents = list);
              }
            }).catchError((_) {});
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Báo cáo sự cố & Hỗ trợ',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tiêu đề sự cố',
                      hintText: 'VD: Lỗi thanh toán / Sân bị ngập nước',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Mô tả chi tiết',
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: submitting
                        ? null
                        : () async {
                            if (titleCtrl.text.trim().isEmpty) return;
                            setSheetState(() => submitting = true);
                            try {
                              await api.createIncident(
                                title: titleCtrl.text,
                                description: descCtrl.text,
                              );
                              titleCtrl.clear();
                              descCtrl.clear();
                              final updated = await api.getMyIncidents();
                              if (ctx.mounted) {
                                setSheetState(() {
                                  incidents = updated;
                                  submitting = false;
                                });
                              }
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content:
                                        Text('Đã gửi báo cáo sự cố thành công!'),
                                  ),
                                );
                              }
                            } on ApiException catch (e) {
                              if (ctx.mounted) {
                                setSheetState(() => submitting = false);
                              }
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.message)),
                                );
                              }
                            }
                          },
                    child: Text(submitting ? 'Đang gửi...' : 'Gửi báo cáo'),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Lịch sử báo cáo (${incidents.length})',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (incidents.isEmpty)
                    const Text(
                      'Bạn chưa gửi báo cáo sự cố nào.',
                      style: TextStyle(color: AppColors.textMuted),
                    )
                  else
                    ...incidents.take(5).map(
                          (inc) => Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        inc.title,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      inc.status,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.primaryDark,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                                if (inc.description.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    inc.description,
                                    style: const TextStyle(
                                        fontSize: 12.5, color: AppColors.text),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                ],
              ),
            ),
          );
        },
      ),
    );

    titleCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _showServerConfigDialog(BuildContext context) async {
    final ctrl = TextEditingController(text: ApiConfig.serverOrigin);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cấu hình địa chỉ Backend'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '• Emulator Android: http://10.0.2.2:8080\n• Chrome Web: http://localhost:8080\n• Điện thoại thật: http://<IP-LAN-máy-tính>:8080',
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(labelText: 'Server URL'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await ApiConfig.resetServerOrigin();
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              await onRefreshAll();
            },
            child: const Text('Mặc định'),
          ),
          ElevatedButton(
            onPressed: () async {
              await ApiConfig.setServerOrigin(ctrl.text);
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              await onRefreshAll();
            },
            child: const Text('Lưu & Kết nối lại'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fullName = profile?.fullName ?? (isLoggedIn ? 'Thành viên SportBook' : 'Khách');
    final email = profile?.email ?? api.client.userEmail ?? 'Chưa đăng nhập';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hồ sơ cá nhân'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            // User Header Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.primaryDark, AppColors.primary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 30,
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.person_rounded,
                        size: 34, color: Colors.white),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fullName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          email,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13),
                        ),
                        if (profile?.phoneNumber != null &&
                            profile!.phoneNumber!.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            profile!.phoneNumber!,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12.5),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Stats Row
            Row(
              children: [
                Expanded(
                  child: _StatBox(
                    value: '$totalBookings',
                    label: 'Lượt đặt sân',
                    icon: Icons.calendar_month_rounded,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatBox(
                    value: isLoggedIn ? 'Đã kết nối' : 'Khách',
                    label: 'Trạng thái',
                    icon: Icons.cloud_done_rounded,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Menu Section
            Material(
              color: AppColors.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.border),
              ),
              child: Column(
                children: [
                  if (isLoggedIn) ...[
                    _MenuTile(
                      icon: Icons.person_outline_rounded,
                      title: 'Chỉnh sửa thông tin cá nhân',
                      onTap: () => _showEditProfileDialog(context),
                    ),
                    const Divider(height: 1, indent: 56),
                    _MenuTile(
                      icon: Icons.verified_user_outlined,
                      title: 'Xác thực 2 lớp (2FA)',
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (profile?.twoFactorEnabled == true)
                              ? AppColors.primarySoft
                              : AppColors.background,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: (profile?.twoFactorEnabled == true)
                                ? AppColors.primary.withValues(alpha: 0.4)
                                : AppColors.border,
                          ),
                        ),
                        child: Text(
                          (profile?.twoFactorEnabled == true)
                              ? 'Đã bật'
                              : 'Chưa bật',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: (profile?.twoFactorEnabled == true)
                                ? AppColors.primaryDark
                                : AppColors.textMuted,
                          ),
                        ),
                      ),
                      onTap: () => (profile?.twoFactorEnabled == true)
                          ? _showDisable2FADialog(context)
                          : _show2FASetupDialog(context),
                    ),
                    const Divider(height: 1, indent: 56),
                    _MenuTile(
                      icon: Icons.report_problem_outlined,
                      title: 'Báo cáo sự cố & Hỗ trợ',
                      onTap: () => _showIncidentsSheet(context),
                    ),
                    const Divider(height: 1, indent: 56),
                  ],
                  _MenuTile(
                    icon: Icons.dns_outlined,
                    title: 'Máy chủ Backend (${ApiConfig.serverOrigin})',
                    onTap: () => _showServerConfigDialog(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: isLoggedIn
                  ? OutlinedButton.icon(
                      onPressed: onLogout,
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Đăng xuất'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: const BorderSide(color: AppColors.error),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    )
                  : ElevatedButton.icon(
                      onPressed: onRequireLogin,
                      icon: const Icon(Icons.login_rounded),
                      label: const Text('Đăng nhập tài khoản SportBook'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;

  const _StatBox({
    required this.value,
    required this.label,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primaryDark, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.secondary,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final Widget? trailing;

  const _MenuTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: AppColors.primaryDark),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.secondary,
        ),
      ),
      trailing: trailing ??
          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
      onTap: onTap,
    );
  }
}
