class DocumentDecision {
  const DocumentDecision({
    required this.id,
    required this.documentId,
    required this.status,
    required this.reviewedAt,
    required this.title,
    required this.body,
    this.documentType,
  });

  final String id;
  final String documentId;
  final String status;
  final DateTime reviewedAt;
  final String title;
  final String body;
  final String? documentType;

  static DocumentDecision? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = raw['id'];
    final documentId = raw['documentId'];
    final status = raw['status'];
    final time = raw['reviewedAt'];
    final title = raw['title'];
    final body = raw['body'];
    if (id is! String ||
        id.isEmpty ||
        documentId is! String ||
        documentId.isEmpty ||
        (status != 'APPROVED' && status != 'REJECTED') ||
        time is! String ||
        title is! String ||
        body is! String) {
      return null;
    }
    final reviewedAt = DateTime.tryParse(time);
    if (reviewedAt == null) return null;
    return DocumentDecision(
      id: id,
      documentId: documentId,
      status: status as String,
      reviewedAt: reviewedAt,
      title: title,
      body: body,
      documentType: raw['documentType'] is String
          ? raw['documentType'] as String
          : null,
    );
  }
}
