import 'dart:convert';

import 'package:http/http.dart' as http;

enum PublishedLegalKind {
  terms('terms'),
  usagePolicy('usage-policy'),
  privacyPolicy('privacy-policy');

  const PublishedLegalKind(this.slug);
  final String slug;
}

enum LegalAudience { passenger, driver }

class PublishedLegalDocumentsApi {
  PublishedLegalDocumentsApi({
    required this.baseUrl,
    required this.audience,
    http.Client Function()? clientFactory,
    this.timeout = const Duration(seconds: 5),
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final String baseUrl;
  final LegalAudience audience;
  final http.Client Function() _clientFactory;
  final Duration timeout;
  static const _maxResponseBytes = 96 * 1024;

  Uri uriFor(PublishedLegalKind kind) {
    final base = Uri.parse(baseUrl);
    final prefix =
        base.pathSegments.where((segment) => segment.isNotEmpty).toList();
    if (prefix.isEmpty) prefix.add('api');
    if (prefix.last != 'v2') prefix.add('v2');
    final documentAudience =
        kind == PublishedLegalKind.privacyPolicy ? 'all' : audience.name;
    return Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      pathSegments: [...prefix, 'legal-documents', documentAudience, kind.slug],
    );
  }

  Future<PublishedLegalVersion?> fetch(PublishedLegalKind kind) async {
    final client = _clientFactory();
    try {
      return await _read(client, kind).timeout(timeout);
    } finally {
      client.close();
    }
  }

  Future<PublishedLegalVersion?> _read(
    http.Client client,
    PublishedLegalKind kind,
  ) async {
    final request =
        http.Request('GET', uriFor(kind))
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
    // Published documents are public so they can be read before signup.
    // Do not send a session token, cookies, or API credentials.
    final response = await client.send(request);
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw const FormatException('Documento indisponível');
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maxResponseBytes) {
        throw const FormatException('Documento muito extenso');
      }
      bytes.addAll(chunk);
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic> || !decoded.containsKey('document')) {
      throw const FormatException('Resposta inválida');
    }
    final document = decoded['document'];
    return document == null ? null : PublishedLegalVersion.fromJson(document);
  }
}

class PublishedLegalVersion {
  const PublishedLegalVersion({
    required this.version,
    required this.publishedAt,
    required this.blocks,
    this.isCached = false,
  });

  final int version;
  final DateTime publishedAt;
  final List<PublishedLegalBlock> blocks;
  final bool isCached;

  PublishedLegalVersion asCached() => PublishedLegalVersion(
    version: version,
    publishedAt: publishedAt,
    blocks: blocks,
    isCached: true,
  );

  Map<String, Object?> toJson() => {
    'version': version,
    'publishedAt': publishedAt.toUtc().toIso8601String(),
    'blocks': blocks.map((block) => block.toJson()).toList(),
  };

  factory PublishedLegalVersion.fromJson(Object? json) {
    if (json is! Map<String, dynamic> ||
        json['version'] is! int ||
        (json['version'] as int) < 1 ||
        json['publishedAt'] is! String) {
      throw const FormatException('Versão inválida');
    }
    final date = DateTime.tryParse(json['publishedAt'] as String);
    final blocks = json['blocks'];
    if (date == null ||
        blocks is! List ||
        blocks.isEmpty ||
        blocks.length > 500) {
      throw const FormatException('Documento inválido');
    }
    final parsed = blocks
        .map(PublishedLegalBlock.fromJson)
        .toList(growable: false);
    if (parsed.fold<int>(0, (total, block) => total + block.runs.length) >
        5000) {
      throw const FormatException('Documento muito extenso');
    }
    final visible = RegExp(
      r'[^\s\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFEFF]',
    );
    if (!parsed.any(
      (block) => block.runs.any((run) => visible.hasMatch(run.text)),
    )) {
      throw const FormatException('Documento vazio');
    }
    return PublishedLegalVersion(
      version: json['version'] as int,
      publishedAt: date,
      blocks: List.unmodifiable(parsed),
    );
  }
}

class PublishedLegalBlock {
  const PublishedLegalBlock({
    required this.kind,
    required this.align,
    required this.runs,
  });

  final String kind;
  final String? align;
  final List<PublishedLegalRun> runs;

  Map<String, Object?> toJson() => {
    'kind': kind,
    if (align != null) 'align': align,
    'runs': runs.map((run) => run.toJson()).toList(),
  };

  factory PublishedLegalBlock.fromJson(Object? json) {
    if (json is! Map<String, dynamic> ||
        !const {'p', 'h1', 'h2', 'ul', 'ol'}.contains(json['kind']) ||
        json['runs'] is! List ||
        (json['runs'] as List).length > 10000) {
      throw const FormatException('Parágrafo inválido');
    }
    final align = json['align'];
    return PublishedLegalBlock(
      kind: json['kind'] as String,
      align:
          const {'left', 'center', 'right', 'justify'}.contains(align)
              ? align as String
              : null,
      runs: List.unmodifiable(
        (json['runs'] as List).map(PublishedLegalRun.fromJson),
      ),
    );
  }
}

class PublishedLegalRun {
  const PublishedLegalRun({
    required this.text,
    required this.bold,
    required this.italic,
    required this.underline,
    this.font,
    this.size,
    this.href,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final String? font;
  final int? size;
  final Uri? href;

  Map<String, Object?> toJson() => {
    'text': text,
    if (bold) 'bold': true,
    if (italic) 'italic': true,
    if (underline) 'underline': true,
    if (font != null) 'font': font,
    if (size != null) 'size': size,
    if (href != null) 'href': href.toString(),
  };

  factory PublishedLegalRun.fromJson(Object? json) {
    if (json is! Map<String, dynamic> || json['text'] is! String) {
      throw const FormatException('Texto inválido');
    }
    final size = json['size'];
    final font = json['font'];
    return PublishedLegalRun(
      text: json['text'] as String,
      bold: json['bold'] == true,
      italic: json['italic'] == true,
      underline: json['underline'] == true,
      font:
          const {'sans', 'serif', 'mono'}.contains(font)
              ? font as String
              : null,
      size: size is int && size >= 8 && size <= 48 ? size : null,
      href: _safeHref(json['href']),
    );
  }

  static Uri? _safeHref(Object? value) {
    if (value is! String ||
        value.length > 2048 ||
        value.codeUnits.any(
          (code) => code <= 32 || code == 92 || code == 127,
        )) {
      return null;
    }
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        !RegExp(
          r'^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$',
          caseSensitive: false,
        ).hasMatch(uri.host)) {
      return null;
    }
    return uri;
  }
}
