import 'package:flutter/material.dart';

import '../../../../config/app_env.dart';
import '../../data/published_legal_document_repository.dart';
import '../../data/published_legal_documents_api.dart';
import '../published_legal_document_screen.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key, this.repositoryFactory});

  final PublishedLegalDocumentRepository Function()? repositoryFactory;

  @override
  Widget build(BuildContext context) {
    return PublishedLegalDocumentScreen(
      title: 'Política de Privacidade',
      dark: true,
      load:
          () => (repositoryFactory?.call() ??
                  PublishedLegalDocumentRepository(
                    api: PublishedLegalDocumentsApi(
                      baseUrl: AppEnv.apiBaseUrl,
                      audience: LegalAudience.driver,
                    ),
                    environment: AppEnv.environment.name,
                  ))
              .load(PublishedLegalKind.privacyPolicy),
    );
  }
}
