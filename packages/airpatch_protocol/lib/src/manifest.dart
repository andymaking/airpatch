import 'package:crypto/crypto.dart' as crypto;

const int schemaVersion = 1;
const int maxFileBytes = 25 * 1024 * 1024;
const int maxPatchBytes = 100 * 1024 * 1024;
const int maxFiles = 2000;

/// A patch that must not be used.
class PatchRejected implements Exception {
  const PatchRejected(this.reason);
  final String reason;

  @override
  String toString() => 'PatchRejected: $reason';
}

class PatchFile {
  const PatchFile({
    required this.path,
    required this.size,
    required this.sha256,
  });

  factory PatchFile.of(String path, List<int> bytes) => PatchFile(
    path: path,
    size: bytes.length,
    sha256: crypto.sha256.convert(bytes).toString(),
  );

  factory PatchFile.fromJson(Map<String, dynamic> json) => PatchFile(
    path: json['path'] as String,
    size: json['size'] as int,
    sha256: json['sha256'] as String,
  );

  final String path;
  final int size;
  final String sha256;

  bool matches(List<int> bytes) =>
      bytes.length == size && crypto.sha256.convert(bytes).toString() == sha256;

  Map<String, Object> toJson() => {
    'path': path,
    'size': size,
    'sha256': sha256,
  };
}

class Manifest {
  const Manifest({
    required this.appId,
    required this.releaseId,
    required this.channel,
    required this.patchNumber,
    required this.files,
  });

  factory Manifest.fromJson(Map<String, dynamic> json) {
    if (json['schemaVersion'] != schemaVersion) {
      throw const PatchRejected('unsupported schema version');
    }
    return Manifest(
      appId: json['appId'] as String,
      releaseId: json['releaseId'] as String,
      channel: json['channel'] as String,
      patchNumber: json['patchNumber'] as int,
      files: List.unmodifiable(
        (json['files'] as List).map(
          (f) => PatchFile.fromJson(f as Map<String, dynamic>),
        ),
      ),
    );
  }

  final String appId;
  final String releaseId;
  final String channel;
  final int patchNumber;
  final List<PatchFile> files;

  Map<String, Object> toJson() => {
    'schemaVersion': schemaVersion,
    'appId': appId,
    'releaseId': releaseId,
    'channel': channel,
    'patchNumber': patchNumber,
    'files': [for (final f in files) f.toJson()],
  };

  /// Throws [PatchRejected] for unsafe paths or excessive sizes.
  void validateFiles() {
    if (files.length > maxFiles) throw const PatchRejected('too many files');
    final seen = <String>{};
    var total = 0;
    for (final file in files) {
      if (!isSafePath(file.path)) {
        throw PatchRejected('unsafe path: ${file.path}');
      }
      if (!seen.add(file.path)) {
        throw PatchRejected('duplicate path: ${file.path}');
      }
      if (file.size < 0 || file.size > maxFileBytes) {
        throw PatchRejected('file too large: ${file.path}');
      }
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(file.sha256)) {
        throw PatchRejected('bad hash: ${file.path}');
      }
      total += file.size;
    }
    if (total > maxPatchBytes) throw const PatchRejected('patch too large');
  }
}

/// A relative, forward-slash path that cannot leave its directory.
bool isSafePath(String path) =>
    path.isNotEmpty &&
    !path.contains(r'\') &&
    !path.contains(':') &&
    !path.contains('\u0000') &&
    path.split('/').every((s) => s.isNotEmpty && s != '.' && s != '..');
