import 'dart:io';

import '../../../data/onboardingStatus.dart';
import '../../../data/response_login.dart';
import '../../profile/domain/profile_models.dart';

enum DriverOnboardingStepType {
  profilePhoto,
  email,
  phone,
  cnh,
  criminalRecord,
  vehicle,
  vehiclePhotos,
}

enum DriverOnboardingStepStatus { pending, completed, reviewing }

class DriverOnboardingSession {
  const DriverOnboardingSession({required this.responseLogin});

  final ResponseLogin responseLogin;

  String get userId => responseLogin.user?.id ?? '';
  String get email => responseLogin.user?.email ?? '';
  String get phone => responseLogin.user?.phone ?? '';
  String get driverName => responseLogin.user?.name ?? 'Motorista';

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DriverOnboardingSession &&
            runtimeType == other.runtimeType &&
            userId == other.userId;
  }

  @override
  int get hashCode => userId.hashCode;
}

class DriverOnboardingChecklistItem {
  const DriverOnboardingChecklistItem({
    required this.type,
    required this.title,
    required this.description,
    required this.status,
  });

  final DriverOnboardingStepType type;
  final String title;
  final String description;
  final DriverOnboardingStepStatus status;

  bool get isCompleted => status == DriverOnboardingStepStatus.completed;
  bool get isReviewing => status == DriverOnboardingStepStatus.reviewing;
  bool get isPending => status == DriverOnboardingStepStatus.pending;
}

enum DriverReviewDocumentKind {
  cnhFront('Frente da CNH'),
  cnhBack('Verso da CNH'),
  selfie('Selfie com a CNH'),
  criminalRecord('Antecedentes criminais'),
  residenceProof('Comprovante de residência');

  const DriverReviewDocumentKind(this.label);
  final String label;
}

enum DriverReviewDocumentStatus { approved, reviewing, rejected, unknown }

class DriverReviewDocument {
  const DriverReviewDocument(this.kind, this.document);

  final DriverReviewDocumentKind kind;
  final DriverProfileDocumentItem document;

  DriverReviewDocumentStatus get status => switch (document.status
      .trim()
      .toUpperCase()) {
    'APPROVED' ||
    'APROVADO' ||
    'COMPLETED' => DriverReviewDocumentStatus.approved,
    'REJECTED' || 'REJEITADO' => DriverReviewDocumentStatus.rejected,
    'UNDER_REVIEW' ||
    'EM_ANALISE' ||
    'SUBMITTED' ||
    'ENVIADO' => DriverReviewDocumentStatus.reviewing,
    // The profile API also labels absent documents "pending". Only classify
    // them as submitted if the server supplied evidence of an existing file.
    'PENDING'
        when document.uploadedAt != null ||
            document.url?.trim().isNotEmpty == true =>
      DriverReviewDocumentStatus.reviewing,
    _ => DriverReviewDocumentStatus.unknown,
  };
}

class DriverOnboardingSnapshot {
  const DriverOnboardingSnapshot({
    required this.onboardingStatus,
    required this.documents,
  });

  final OnboardingStatus? onboardingStatus;
  final DriverProfileDocuments? documents;

  List<DriverOnboardingChecklistItem> get checklistItems {
    final steps = onboardingStatus?.steps;
    return <DriverOnboardingChecklistItem>[
      DriverOnboardingChecklistItem(
        type: DriverOnboardingStepType.profilePhoto,
        title: 'Foto de Perfil',
        description: 'Envie uma foto nítida do seu rosto.',
        status: _stepStatus(steps?.profilePhoto),
      ),
      DriverOnboardingChecklistItem(
        type: DriverOnboardingStepType.email,
        title: 'E-mail',
        description: 'Confirme o e-mail cadastrado.',
        status: _stepStatus(steps?.email),
      ),
      DriverOnboardingChecklistItem(
        type: DriverOnboardingStepType.phone,
        title: 'Celular',
        description: 'Confirme seu número de telefone.',
        status: _stepStatus(steps?.phone),
      ),
      DriverOnboardingChecklistItem(
        type: DriverOnboardingStepType.cnh,
        title: 'CNH',
        description: 'Envie frente, verso e selfie com documento.',
        status: _stepStatus(steps?.documents),
      ),
      DriverOnboardingChecklistItem(
        type: DriverOnboardingStepType.criminalRecord,
        title: 'Verificação de Segurança',
        description: 'Envie seus antecedentes criminais.',
        status:
            documents == null
                ? _stepStatus(steps?.criminalRecord)
                : switch (DriverReviewDocument(
                  DriverReviewDocumentKind.criminalRecord,
                  documents!.criminalRecord,
                ).status) {
                  DriverReviewDocumentStatus.approved =>
                    DriverOnboardingStepStatus.completed,
                  DriverReviewDocumentStatus.reviewing =>
                    DriverOnboardingStepStatus.reviewing,
                  _ => DriverOnboardingStepStatus.pending,
                },
      ),
      DriverOnboardingChecklistItem(
        type: DriverOnboardingStepType.vehicle,
        title: 'Veículo',
        description: 'Cadastre os dados do veículo.',
        status: _stepStatus(steps?.vehicle),
      ),
      DriverOnboardingChecklistItem(
        type: DriverOnboardingStepType.vehiclePhotos,
        title: 'Foto do Veículo',
        description: 'Envie frente, traseira e interior.',
        status: _stepStatus(steps?.vehiclePhotos),
      ),
    ];
  }

  bool get isUnderReview => onboardingStatus?.isUnderReview == true;
  bool get isCompleted => onboardingStatus?.isCompleted == true;
  bool get canDrive => onboardingStatus?.canDrive == true;

  bool get hasSubmittedAllSteps {
    final items = checklistItems;
    return items.isNotEmpty && items.every((item) => !item.isPending);
  }

  List<DriverReviewDocument> get reviewDocuments {
    final docs = documents;
    if (docs == null) return const [];
    return [
      DriverReviewDocument(DriverReviewDocumentKind.cnhFront, docs.cnhFront),
      DriverReviewDocument(DriverReviewDocumentKind.cnhBack, docs.cnhBack),
      DriverReviewDocument(DriverReviewDocumentKind.selfie, docs.selfie),
      DriverReviewDocument(
        DriverReviewDocumentKind.criminalRecord,
        docs.criminalRecord,
      ),
      DriverReviewDocument(
        DriverReviewDocumentKind.residenceProof,
        docs.residenceProof,
      ),
    ];
  }

  bool get hasRejectedReviewDocuments => reviewDocuments.any(
    (item) => item.status == DriverReviewDocumentStatus.rejected,
  );

  bool get shouldShowPendingReview =>
      !canDrive &&
      !isCompleted &&
      ((isUnderReview && hasSubmittedAllSteps) ||
          (hasRejectedReviewDocuments && _hasSubmittedRequiredReviewItems));

  bool get _hasSubmittedRequiredReviewItems =>
      checklistItems
          .where(
            (item) =>
                item.type != DriverOnboardingStepType.cnh &&
                item.type != DriverOnboardingStepType.criminalRecord,
          )
          .every((item) => !item.isPending) &&
      reviewDocuments
          .where((item) => item.kind != DriverReviewDocumentKind.residenceProof)
          .every((item) => item.status != DriverReviewDocumentStatus.unknown);

  double get progress {
    final items = checklistItems;
    if (items.isEmpty) return 0;
    final completed = items.where((item) => item.isCompleted).length;
    return completed / items.length;
  }

  static DriverOnboardingStepStatus _stepStatus(StepStatus? status) {
    if (status?.completed == true) {
      return DriverOnboardingStepStatus.completed;
    }
    if (status?.underReview == true) {
      return DriverOnboardingStepStatus.reviewing;
    }
    return DriverOnboardingStepStatus.pending;
  }
}

class DriverOnboardingVehicleInput {
  const DriverOnboardingVehicleInput({
    required this.brand,
    required this.model,
    required this.year,
    required this.color,
    required this.plate,
    required this.vehicleType,
    required this.usage,
    this.renavam,
  });

  final String brand;
  final String model;
  final String year;
  final String color;
  final String plate;
  final String vehicleType;
  final String usage;
  final String? renavam;
}

class DriverOnboardingVehiclePhotosInput {
  const DriverOnboardingVehiclePhotosInput({
    required this.front,
    required this.back,
    required this.interior,
  });

  final File front;
  final File back;
  final File interior;
}
