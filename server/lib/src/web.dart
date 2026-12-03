import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:airpatch_server/src/security.dart';
import 'package:airpatch_server/src/store.dart';
import 'package:shelf/shelf.dart';

/// An expected failure, shown to the caller with [status].
class Refused implements Exception {
  const Refused(this.status, this.message);
  final int status;
  final String message;
}

String esc(Object value) => const HtmlEscape().convert('$value');

Response page(String title, String body, {int status = 200}) => Response(
  status,
  headers: {'content-type': 'text/html; charset=utf-8'},
  body:
      '''
<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${esc(title)}</title>
<style>
:root{color-scheme:light dark;font-family:system-ui,sans-serif;line-height:1.5}
body{max-width:52rem;margin:0 auto;padding:1rem}
section{margin:2rem 0}
.cards{display:flex;flex-wrap:wrap;gap:1rem}
.card{border:1px solid #8886;border-radius:8px;padding:1rem;min-width:11rem}
input,button{font:inherit;padding:.4rem .6rem;margin:.2rem 0}
table{border-collapse:collapse;width:100%}
td,th{border-bottom:1px solid #8884;padding:.4rem;text-align:left}
code{background:#8882;padding:.1rem .3rem;word-break:break-all}
.scroll{overflow-x:auto}
</style></head><body><h1>${esc(title)}</h1>$body</body></html>''',
);

Response redirect(String to, {String? cookie}) =>
    Response(303, headers: {'location': to, 'set-cookie': ?cookie});

String form(String action, String content, {String? csrf, String? button}) =>
    '<form method="post" action="$action">'
    '${csrf == null ? '' : '<input type="hidden" name="csrf" value="$csrf">'}'
    '$content${button == null ? '' : '<button>${esc(button)}</button>'}</form>';

String field(String name, String label, {String type = 'text'}) =>
    '<label>${esc(label)} <input name="$name" type="$type" required></label> ';

String hidden(String name, Object value) =>
    '<input type="hidden" name="$name" value="${esc(value)}">';

Future<Uint8List> readBody(Request request, int limit) async {
  final body = BytesBuilder(copy: false);
  await for (final chunk in request.read()) {
    body.add(chunk);
    if (body.length > limit) throw const Refused(413, 'Request too large');
  }
  return body.takeBytes();
}

/// Used only for rate limiting.
String clientAddress(Request request) {
  final info = request.context['shelf.io.connection_info'];
  if (info is! HttpConnectionInfo) return 'local';
  // Trust the header only from a proxy on this machine, and only the entry
  // that proxy appended.
  final forwarded = request.headers['x-forwarded-for'];
  return info.remoteAddress.isLoopback && forwarded != null
      ? forwarded.split(',').last.trim()
      : info.remoteAddress.address;
}

String? sessionToken(Request request) =>
    RegExp(r'(?:^|;\s*)ap_session=([A-Za-z0-9_-]+)')
        .firstMatch(request.headers['cookie'] ?? '')
        ?.group(1);

String sessionCookie(String token, {required bool secure}) =>
    'ap_session=$token; Path=/; HttpOnly; SameSite=Strict; '
    'Max-Age=${token.isEmpty ? 0 : 604800}${secure ? '; Secure' : ''}';

/// Reads a form POST, refusing other origins.
Future<Map<String, String>> readForm(Request request) async {
  final origin = request.headers['origin'];
  if (origin != null &&
      Uri.tryParse(origin)?.authority != request.headers['host']) {
    throw const Refused(403, 'Cross-site request refused');
  }
  return Uri.splitQueryString(utf8.decode(await readBody(request, 16384)));
}

void checkCsrf(Session session, Map<String, String> data) {
  if (!sameText(data['csrf'] ?? '', session.csrf)) {
    throw const Refused(403, 'Form expired. Go back and reload.');
  }
}
