import 'dart:convert';

import 'package:airpatch_protocol/src/manifest.dart';
import 'package:cryptography/cryptography.dart';

/// Base64 Ed25519 keys. The private key is the 32-byte seed.
typedef KeyPairStrings = ({String publicKey, String privateKey});

final Ed25519 _ed25519 = Ed25519();

Future<KeyPairStrings> generateKeys() async {
  final pair = await _ed25519.newKeyPair();
  final publicKey = await pair.extractPublicKey();
  return (
    publicKey: base64Encode(publicKey.bytes),
    privateKey: base64Encode(await pair.extractPrivateKeyBytes()),
  );
}

/// Signs [manifest] and returns the JSON envelope to publish.
Future<String> sealManifest(Manifest manifest, String privateKey) async {
  final bytes = utf8.encode(jsonEncode(manifest.toJson()));
  final pair = await _ed25519.newKeyPairFromSeed(base64Decode(privateKey));
  final signature = await _ed25519.sign(bytes, keyPair: pair);
  return jsonEncode({
    'manifest': base64Encode(bytes),
    'signature': base64Encode(signature.bytes),
  });
}

/// Verifies an envelope and returns its manifest, or throws [PatchRejected].
///
/// The signature is checked over the raw bytes before they are parsed.
/// [newerThan] rejects replayed or older patches.
Future<Manifest> openEnvelope(
  String envelope, {
  required String publicKey,
  required String appId,
  required String releaseId,
  required String channel,
  required int newerThan,
}) async {
  final Manifest manifest;
  try {
    final json = jsonDecode(envelope) as Map<String, dynamic>;
    final bytes = base64Decode(json['manifest'] as String);
    final valid = await _ed25519.verify(
      bytes,
      signature: Signature(
        base64Decode(json['signature'] as String),
        publicKey: SimplePublicKey(
          base64Decode(publicKey),
          type: KeyPairType.ed25519,
        ),
      ),
    );
    if (!valid) throw const PatchRejected('bad signature');
    manifest = Manifest.fromJson(
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
    );
  } on PatchRejected {
    rethrow;
  } on Object catch (error) {
    // Untrusted input: any decoding or type failure means "do not use".
    throw PatchRejected('malformed envelope: ${error.runtimeType}');
  }
  if (manifest.appId != appId) throw const PatchRejected('wrong app');
  if (manifest.releaseId != releaseId) {
    throw const PatchRejected('wrong release');
  }
  if (manifest.channel != channel) throw const PatchRejected('wrong channel');
  if (manifest.patchNumber <= newerThan) {
    throw const PatchRejected('not newer than installed patch');
  }
  manifest.validateFiles();
  return manifest;
}
