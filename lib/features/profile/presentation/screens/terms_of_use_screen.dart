import 'package:flutter/material.dart';

import '../../../../config/app_env.dart';
import '../../data/published_legal_document_repository.dart';
import '../../data/published_legal_documents_api.dart';
import '../published_legal_document_screen.dart';

class TermsOfUseScreen extends StatelessWidget {
  const TermsOfUseScreen({
    super.key,
    this.usagePolicy = false,
    this.repositoryFactory,
  });

  final bool usagePolicy;
  final PublishedLegalDocumentRepository Function()? repositoryFactory;

  @override
  Widget build(BuildContext context) {
    final api = PublishedLegalDocumentsApi(
      baseUrl: AppEnv.apiBaseUrl,
      audience: LegalAudience.driver,
    );
    return PublishedLegalDocumentScreen(
      key: ValueKey(usagePolicy),
      title: usagePolicy ? 'Política de Uso' : 'Termos de uso',
      dark: true,
      load:
          () => (repositoryFactory?.call() ??
                  PublishedLegalDocumentRepository(
                    api: api,
                    environment: AppEnv.environment.name,
                  ))
              .load(
                usagePolicy
                    ? PublishedLegalKind.usagePolicy
                    : PublishedLegalKind.terms,
              ),
    );
  }
}
