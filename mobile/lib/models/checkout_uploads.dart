import 'package:image_picker/image_picker.dart';

import '../screens/signature_screen.dart';
import '../services/device_capture.dart';

/// Lo que ya se subió en un intento de check-out. Si el cierre falla (por ejemplo, otro técnico gastó el stock) y el
/// técnico reintenta con la misma hoja abierta, se reutiliza en vez de subir las fotos otra vez.
class CheckoutUploads {
  XFile? afterFile;
  String? afterId;
  PositionFix? afterPosition;

  XFile? counterFile;
  String? counterId;

  SignatureResult? signature;
  String? signatureId;
}
