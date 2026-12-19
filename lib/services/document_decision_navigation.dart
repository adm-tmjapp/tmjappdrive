import 'dart:async';

import 'package:flutter/material.dart';

import '../features/dashboard/domain/document_decision.dart';
import '../features/profile/presentation/screens/profile_documents_screen.dart';

class DocumentDecisionNavigation {
  final navigatorKey = GlobalKey<NavigatorState>();
  bool _open = false;

  static String? remoteDocumentId(Map<String, dynamic> data) {
    final id = data['id'];
    return data['type'] == 'DRIVER_DOCUMENT_STATUS' &&
            id is String &&
            id.isNotEmpty
        ? id
        : null;
  }

  Future<bool> open(
    String id,
    Future<List<DocumentDecision>> Function() load,
  ) async {
    if (id.isEmpty || _open) return false;
    List<DocumentDecision> decisions;
    try {
      decisions = await load();
    } catch (_) {
      return false;
    }
    final navigator = navigatorKey.currentState;
    if (_open || navigator == null || !navigator.mounted) return false;
    final matching = decisions.where((decision) => decision.id == id);
    if (matching.isEmpty) return false;
    final target = switch (matching.first.documentType) {
      'CNH' || 'CNH_FRONT' || 'CNH_BACK' || 'SELFIE' => 'cnh',
      'RESIDENCE_PROOF' => 'residence',
      'CRIMINAL_RECORD' => 'criminal',
      _ => null,
    };
    _open = true;
    unawaited(
      navigator
          .push<void>(
            MaterialPageRoute(
              settings: const RouteSettings(name: 'document-notification'),
              builder:
                  (_) => ProfileDocumentsScreen(
                    focusDocument: target,
                    forceFresh: true,
                  ),
            ),
          )
          .whenComplete(() {
            _open = false;
          }),
    );
    return true;
  }
}

final documentDecisionNavigation = DocumentDecisionNavigation();
