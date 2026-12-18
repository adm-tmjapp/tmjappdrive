import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/published_legal_documents_api.dart';

class PublishedLegalDocumentScreen extends StatefulWidget {
  const PublishedLegalDocumentScreen({
    super.key,
    required this.title,
    required this.load,
    this.dark = false,
  });

  final String title;
  final Future<PublishedLegalVersion?> Function() load;
  final bool dark;

  @override
  State<PublishedLegalDocumentScreen> createState() =>
      _PublishedLegalDocumentScreenState();
}

class _PublishedLegalDocumentScreenState
    extends State<PublishedLegalDocumentScreen> {
  late Future<PublishedLegalVersion?> _current;

  @override
  void initState() {
    super.initState();
    _current = Future.sync(widget.load);
  }

  void _retry() {
    final next = Future.sync(widget.load);
    setState(() {
      _current = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = widget.dark ? Colors.white : colors.onSurface;
    final background = widget.dark ? Colors.black : colors.surface;
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        foregroundColor: foreground,
        title: Text(widget.title),
      ),
      body: SafeArea(
        child: FutureBuilder<PublishedLegalVersion?>(
          future: _current,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Carregando documento',
                ),
              );
            }
            final version = snapshot.data;
            if (version == null) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(
                    'Este documento não está disponível agora.',
                    style: TextStyle(color: foreground),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _retry,
                      style:
                          widget.dark
                              ? TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              )
                              : null,
                      child: const Text('Tentar novamente'),
                    ),
                  ),
                ],
              );
            }
            final date = MaterialLocalizations.of(
              context,
            ).formatShortDate(version.publishedAt.toLocal());
            final itemNumbers = <int>[];
            var number = 0;
            for (final block in version.blocks) {
              number = block.kind == 'ol' ? number + 1 : 0;
              itemNumbers.add(number);
            }
            return ListView.builder(
              padding: const EdgeInsets.all(24),
              itemCount: version.blocks.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Revisão técnica ${version.version} · Publicado em $date',
                          style: TextStyle(color: foreground),
                        ),
                        if (version.isCached) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Cópia salva no aparelho. Não foi possível confirmar a versão mais recente.',
                            style: TextStyle(color: foreground),
                          ),
                          TextButton(
                            onPressed: _retry,
                            style:
                                widget.dark
                                    ? TextButton.styleFrom(
                                      foregroundColor: Colors.white,
                                    )
                                    : null,
                            child: const Text('Tentar novamente'),
                          ),
                        ],
                      ],
                    ),
                  );
                }
                return _LegalParagraph(
                  key: ValueKey((version.version, index)),
                  block: version.blocks[index - 1],
                  number: itemNumbers[index - 1],
                  foreground: foreground,
                  linkColor:
                      widget.dark ? Colors.lightBlue.shade200 : colors.primary,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _LegalParagraph extends StatefulWidget {
  const _LegalParagraph({
    super.key,
    required this.block,
    required this.number,
    required this.foreground,
    required this.linkColor,
  });

  final PublishedLegalBlock block;
  final int number;
  final Color foreground;
  final Color linkColor;

  @override
  State<_LegalParagraph> createState() => _LegalParagraphState();
}

class _LegalParagraphState extends State<_LegalParagraph> {
  final _recognizers = <int, TapGestureRecognizer>{};

  @override
  void initState() {
    super.initState();
    _syncLinks();
  }

  @override
  void didUpdateWidget(covariant _LegalParagraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block != widget.block) _syncLinks();
  }

  void _syncLinks() {
    _clearLinks();
    for (var i = 0; i < widget.block.runs.length; i++) {
      final href = widget.block.runs[i].href;
      if (href != null) {
        _recognizers[i] = TapGestureRecognizer()..onTap = () => _open(href);
      }
    }
  }

  void _clearLinks() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _open(Uri href) async {
    try {
      if (await launchUrl(href, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Opening the optional link must not close the document.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Não foi possível abrir o link.')),
    );
  }

  @override
  void dispose() {
    _clearLinks();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final heading = block.kind == 'h1' || block.kind == 'h2';
    final prefix = switch (block.kind) {
      'ul' => '•  ',
      'ol' => '${widget.number}.  ',
      _ => '',
    };
    return Padding(
      padding: EdgeInsets.only(bottom: heading ? 14 : 10),
      child: Semantics(
        header: heading,
        child: SelectableText.rich(
          TextSpan(
            style: TextStyle(
              color: widget.foreground,
              fontSize: block.kind == 'h1' ? 24 : (heading ? 20 : 16),
              fontWeight: heading ? FontWeight.bold : FontWeight.normal,
              height: 1.5,
            ),
            children: [
              if (prefix.isNotEmpty) TextSpan(text: prefix),
              for (var i = 0; i < block.runs.length; i++)
                _span(block.runs[i], _recognizers[i]),
            ],
          ),
          textAlign: switch (block.align) {
            'center' => TextAlign.center,
            'right' => TextAlign.right,
            'justify' => TextAlign.justify,
            _ => TextAlign.left,
          },
        ),
      ),
    );
  }

  TextSpan _span(PublishedLegalRun run, TapGestureRecognizer? recognizer) {
    return TextSpan(
      text: run.text,
      recognizer: recognizer,
      style: TextStyle(
        color: recognizer == null ? null : widget.linkColor,
        fontWeight: run.bold ? FontWeight.bold : null,
        fontStyle: run.italic ? FontStyle.italic : null,
        decoration:
            run.underline || recognizer != null
                ? TextDecoration.underline
                : null,
        fontSize: run.size?.toDouble(),
        fontFamily: switch (run.font) {
          'sans' => 'sans-serif',
          'serif' => 'serif',
          'mono' => 'monospace',
          _ => null,
        },
      ),
    );
  }
}
