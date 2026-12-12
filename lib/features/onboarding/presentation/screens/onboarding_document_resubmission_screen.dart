import 'dart:io';

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/onboarding_providers.dart';
import '../../domain/onboarding_models.dart';
import '../widgets/onboarding_ui.dart';
import 'onboarding_selfie_camera_screen.dart';

class OnboardingDocumentResubmissionScreen extends ConsumerStatefulWidget {
  const OnboardingDocumentResubmissionScreen({super.key, required this.item});

  final DriverReviewDocument item;

  @override
  ConsumerState<OnboardingDocumentResubmissionScreen> createState() =>
      _OnboardingDocumentResubmissionScreenState();
}

class _OnboardingDocumentResubmissionScreenState
    extends ConsumerState<OnboardingDocumentResubmissionScreen> {
  File? _replacement;
  bool _picking = false;
  bool _sending = false;
  String? _error;

  bool get _isSelfie => widget.item.kind == DriverReviewDocumentKind.selfie;

  Future<void> _choose(Future<File?> Function() picker) async {
    if (_picking || _sending) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await picker();
      if (!mounted || file == null) return;
      final length = await file.length();
      if (length <= 0 || length > 5 * 1024 * 1024) {
        if (mounted) {
          setState(() {
            _replacement = null;
            _error = 'Selecione um arquivo válido de até 5 MB.';
          });
        }
        return;
      }
      if (mounted) setState(() => _replacement = file);
    } catch (_) {
      if (mounted) setState(() => _error = 'Não conseguimos abrir o arquivo.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<File?> _pickFile() async {
    final selected = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
    );
    final path = selected?.files.single.path;
    return path == null ? null : File(path);
  }

  Future<File?> _takePhoto() => Navigator.of(context).push<File>(
    MaterialPageRoute(
      builder:
          (_) =>
              _isSelfie
                  ? const OnboardingSelfieCameraScreen()
                  : const OnboardingSelfieCameraScreen(
                    lensDirection: CameraLensDirection.back,
                    title: 'Fotografar documento',
                    instructions:
                        'Centralize o documento e confira se está legível.',
                    captureLabel: 'Capturar foto do documento',
                  ),
    ),
  );

  Future<void> _send() async {
    final file = _replacement;
    final id = widget.item.document.resubmissionId;
    if (file == null || id == null || _picking || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(driverOnboardingRepositoryProvider)
          .resubmitRejectedDocument(
            kind: widget.item.kind,
            documentId: id,
            file: file,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error =
              'Não foi possível confirmar o reenvio. Volte à análise para atualizar ou tente novamente.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _picking || _sending;
    return Scaffold(
      backgroundColor: onboardingBg,
      appBar: AppBar(
        backgroundColor: onboardingBg,
        foregroundColor: Colors.white,
        title: const Text('Reenviar documento'),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back),
          onPressed: _sending ? null : () => Navigator.of(context).pop(),
        ),
      ),
      body: PopScope(
        canPop: !_sending,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                widget.item.kind.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 24,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Somente este item será enviado para uma nova análise.',
                style: TextStyle(color: onboardingSubtitle),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: busy ? null : () => _choose(_takePhoto),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Tirar foto'),
              ),
              if (!_isSelfie)
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _choose(_pickFile),
                  icon: const Icon(Icons.folder_outlined),
                  label: const Text('Escolher arquivo'),
                ),
              if (_replacement != null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Arquivo selecionado',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              if (_error != null)
                OnboardingInlineFeedback(message: _error!, isError: true),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: busy || _replacement == null ? null : _send,
                child: Text(_sending ? 'Enviando…' : 'Enviar para análise'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
