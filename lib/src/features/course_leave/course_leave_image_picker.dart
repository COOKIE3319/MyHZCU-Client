import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'course_leave_models.dart';

enum LeaveImageSource { gallery, camera }

/// Abstraction over image picking so tests can inject a fake voucher image.
abstract interface class LeaveImagePicker {
  Future<LeaveVoucherFile?> pickImage(LeaveImageSource source);
}

/// Lightweight native platform-channel image picker (Android Photo Picker /
/// Camera and iOS PHPickerViewController / UIImagePickerController) with
/// built-in JPEG compression and zero third-party plugin bloat.
class PlatformLeaveImagePicker implements LeaveImagePicker {
  const PlatformLeaveImagePicker();

  static const _channel = MethodChannel('app.myhzcu.my_hzcu/image_picker');

  bool get _isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<LeaveVoucherFile?> pickImage(LeaveImageSource source) async {
    if (!_isSupported) {
      throw UnsupportedError('当前平台暂不支持选择图片，请在手机端操作');
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'pickImage',
        {'source': source == LeaveImageSource.camera ? 'camera' : 'gallery'},
      );
      if (raw == null) {
        return null;
      }
      final bytes = raw['bytes'];
      if (bytes is! Uint8List || bytes.isEmpty) {
        return null;
      }
      final filename = (raw['filename'] as String?)?.trim();
      final mimeType = (raw['mimeType'] as String?)?.trim();
      return LeaveVoucherFile(
        filename: (filename != null && filename.isNotEmpty)
            ? filename
            : 'voucher.jpg',
        bytes: bytes,
        mimeType: (mimeType != null && mimeType.isNotEmpty)
            ? mimeType
            : 'image/jpeg',
      );
    } on PlatformException catch (exc) {
      throw Exception(exc.message ?? '无法读取图片');
    } on MissingPluginException {
      throw UnsupportedError('当前平台暂不支持选择图片');
    }
  }
}

final leaveImagePickerProvider = Provider<LeaveImagePicker>(
  (ref) => const PlatformLeaveImagePicker(),
);
