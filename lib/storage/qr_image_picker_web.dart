import 'qr_image_picker.dart';

Future<PickedQrImage?> pickQrImage({required int maxBytes}) async {
  throw const QrImagePickerException(
    'UNSUPPORTED',
    'QR photo decoding is supported on Android devices. Use Camera Scan or manual input on web.',
  );
}

Future<void> cleanupTempQrImage(String filePath) async {}
