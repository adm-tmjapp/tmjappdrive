import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../class/url_launcher.dart';
import '../../application/onboarding_providers.dart';
import '../../domain/onboarding_models.dart';
import '../../../ride_history/application/ride_history_providers.dart';
import '../widgets/onboarding_ui.dart';
import 'onboarding_document_resubmission_screen.dart';

class OnboardingPendingReviewScreen extends ConsumerStatefulWidget {
  const OnboardingPendingReviewScreen({
    super.key,
    required this.session,
    this.returnToChecklist = false,
  });

  final DriverOnboardingSession session;
  final bool returnToChecklist;

  @override
  ConsumerState<OnboardingPendingReviewScreen> createState() =>
      _OnboardingPendingReviewScreenState();
}

class _OnboardingPendingReviewScreenState
    extends ConsumerState<OnboardingPendingReviewScreen>
    with WidgetsBindingObserver {
  Timer? _statusTimer;
  bool _refreshInProgress = false;
  bool _resubmissionOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _statusTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _refreshStatus(),
    );
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    }
  }

  Future<void> _refreshStatus() async {
    if (!mounted || _refreshInProgress || _resubmissionOpen) return;
    _refreshInProgress = true;
    try {
      await ref
          .read(driverOnboardingControllerProvider(widget.session).notifier)
          .load();
    } finally {
      _refreshInProgress = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(driverOnboardingControllerProvider(widget.session));
    final snapshot = state.snapshot;
    final reviewItems =
        snapshot?.reviewDocuments
            .where((item) => item.status != DriverReviewDocumentStatus.unknown)
            .toList() ??
        const <DriverReviewDocument>[];
    final otherReviewSteps =
        snapshot?.checklistItems.where(
          (item) =>
              (item.type == DriverOnboardingStepType.vehicle ||
                  item.type == DriverOnboardingStepType.vehiclePhotos) &&
              !item.isPending,
        ) ??
        const <DriverOnboardingChecklistItem>[];

    return Scaffold(
      backgroundColor: const Color(0xFF000000), // Fundo preto do Figma
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          onPressed:
              widget.returnToChecklist
                  ? () => Navigator.of(context).pop()
                  : () => backToLogin(context),
          icon: const Icon(Icons.arrow_back, color: Colors.white, size: 24),
        ),
        title: Text(
          'Cadastro em Análise',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: onboardingPrimary,
          backgroundColor: const Color(0xFF1F1319),
          onRefresh: _refreshStatus,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              // Ícone superior
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: onboardingPrimary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Icon(
                    Icons.pending_actions_rounded,
                    size: 44,
                    color: onboardingPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Títulos
              Text(
                snapshot?.hasRejectedReviewDocuments == true
                    ? 'Você tem documentos para corrigir'
                    : 'Acompanhe seus documentos',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.15,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Confira o que já foi aprovado e o que ainda precisa de atenção.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: Color(0xFF94A3B8),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 32),

              if (reviewItems.isEmpty)
                OnboardingInlineFeedback(
                  message:
                      state.isLoading
                          ? 'Consultando a situação dos documentos…'
                          : 'Não conseguimos confirmar a situação dos documentos. Puxe para atualizar.',
                  isError: !state.isLoading,
                ),
              for (final item in reviewItems)
                _ReviewItemCard(
                  title: item.kind.label,
                  statusLabel: switch (item.status) {
                    DriverReviewDocumentStatus.approved => 'Aprovado',
                    DriverReviewDocumentStatus.reviewing => 'Em análise',
                    DriverReviewDocumentStatus.rejected => 'Requer ação',
                    DriverReviewDocumentStatus.unknown => 'Não confirmado',
                  },
                  reason:
                      item.status == DriverReviewDocumentStatus.rejected
                          ? _reasonFor(item)
                          : null,
                  onResubmit:
                      item.status == DriverReviewDocumentStatus.rejected &&
                              item.document.resubmissionId != null &&
                              !state.isLoading &&
                              state.error == null
                          ? () => _openResubmission(item)
                          : null,
                ),
              for (final step in otherReviewSteps)
                _ReviewItemCard(
                  title: step.title,
                  statusLabel: step.isCompleted ? 'Aprovado' : 'Em análise',
                ),
              const SizedBox(height: 28),

              // Sessão "ENQUANTO ISSO..."
              Text(
                'ENQUANTO ISSO...',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 16),

              // Lista de Ações
              _ActionTile(
                icon: Icons.security_outlined,
                title: 'Dicas de segurança',
                onTap:
                    () => _showInfoDialog(
                      context,
                      'Dicas de segurança',
                      'Nunca compartilhe sua senha, confirme os dados da corrida antes de iniciar e mantenha seus documentos atualizados.',
                    ),
              ),
              const SizedBox(height: 12),
              _ActionTile(
                icon: Icons.cleaning_services_outlined,
                title: 'Kit de higiene',
                onTap:
                    () => _showInfoDialog(
                      context,
                      'Kit de higiene',
                      'Mantenha o veículo limpo e disponibilize álcool em gel para oferecer uma experiência segura aos passageiros.',
                    ),
              ),
              const SizedBox(height: 12),
              _ActionTile(
                icon: Icons.play_circle_outline,
                title: 'Vídeo de treinamento',
                onTap:
                    () => _showInfoDialog(
                      context,
                      'Vídeo de treinamento',
                      'O conteúdo de treinamento será disponibilizado assim que sua análise for concluída.',
                    ),
              ),
              const SizedBox(height: 32),

              // Exibição de Erro da lógica original preservada
              if (state.error != null) ...[
                OnboardingInlineFeedback(message: state.error!, isError: true),
                const SizedBox(height: 24),
              ],

              // Botão de Suporte (Substitui os antigos seguindo o design visual)
              SizedBox(
                width: double.infinity,
                height: 56,
                child: OutlinedButton.icon(
                  onPressed: () => _openSupport(context, ref),
                  icon: const Icon(
                    Icons.support_agent_outlined,
                    color: onboardingPrimary,
                    size: 22,
                  ),
                  label: Text(
                    'Falar com Suporte',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: onboardingPrimary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: onboardingPrimary.withValues(alpha: 0.3),
                      width: 1.5,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _reasonFor(DriverReviewDocument item) {
    final reason = item.document.reason?.trim();
    final message =
        reason?.isNotEmpty == true ? reason! : 'O motivo não foi informado.';
    return item.document.resubmissionId == null
        ? '$message Atualize a análise ou fale com o suporte para corrigir este item.'
        : message;
  }

  Future<void> _openResubmission(DriverReviewDocument item) async {
    if (_resubmissionOpen) return;
    _resubmissionOpen = true;
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => OnboardingDocumentResubmissionScreen(item: item),
      ),
    );
    _resubmissionOpen = false;
    if (!mounted) return;
    if (sent == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Documento reenviado para análise.')),
      );
    }
    await _refreshStatus();
  }

  Future<void> _openSupport(BuildContext context, WidgetRef ref) async {
    try {
      final contact =
          await ref.read(rideHistoryRepositoryProvider).getSupportContact();
      final target =
          contact.chatUrl?.trim().isNotEmpty == true
              ? contact.chatUrl!
              : contact.whatsApp?.trim().isNotEmpty == true
              ? 'https://wa.me/${contact.whatsApp!.replaceAll(RegExp(r'\D'), '')}'
              : contact.phone?.trim().isNotEmpty == true
              ? 'tel:${contact.phone}'
              : null;
      if (target == null) throw Exception('Canal de suporte indisponível.');
      await UrlLauncher.url(target);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  void _showInfoDialog(BuildContext context, String title, String message) {
    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            backgroundColor: const Color(0xFF1F1319),
            title: Text(title, style: const TextStyle(color: Colors.white)),
            content: Text(
              message,
              style: const TextStyle(color: Colors.white70),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text(
                  'Entendi',
                  style: TextStyle(color: onboardingPrimary),
                ),
              ),
            ],
          ),
    );
  }
}

// ==========================================
// WIDGET REUTILIZÁVEL PARA OS ITENS DA LISTA
// ==========================================
class _ReviewItemCard extends StatelessWidget {
  const _ReviewItemCard({
    required this.title,
    required this.statusLabel,
    this.reason,
    this.onResubmit,
  });

  final String title;
  final String statusLabel;
  final String? reason;
  final VoidCallback? onResubmit;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF101217),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              statusLabel,
              style: const TextStyle(color: onboardingSubtitle),
            ),
            if (reason != null) ...[
              const SizedBox(height: 6),
              Text(reason!, style: const TextStyle(color: Colors.white)),
            ],
            if (onResubmit != null)
              TextButton(onPressed: onResubmit, child: Text('Reenviar $title')),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xFF101217),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF27272A), width: 1),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: onboardingPrimary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: onboardingPrimary, size: 20),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: Color(0xFF64748B),
              size: 22,
            ),
          ],
        ),
      ),
    );
  }
}
